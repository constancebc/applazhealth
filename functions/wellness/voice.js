"use strict";
const admin = require("firebase-admin");
const crypto = require("node:crypto");
const {MEDIA_LIMIT, audioInfo} = require("./voice-policy");
const storagePolicy = require("./policy");
const hash = value => crypto.createHash("sha256").update(value).digest("hex");
const valid = value => typeof value === "string" && /^[A-Za-z0-9_:-]{1,200}$/.test(value);
module.exports = ({call, publicCall = call, db, userRef, assertReady, verify, balance, appleClient, voiceBucket}) => {
  const bucket = voiceBucket || (() => admin.storage().bucket("applaz-32772.appspot.com"));
  async function snapshot(ref, meta, tx) {
    if (!meta.snapshotChunks) return meta.document || {notebooks: [], meals: []};
    const refs = Array.from({length: meta.snapshotChunks}, (_, i) => ref.collection("snapshot").doc(String(i)));
    const chunks = tx ? await tx.getAll(...refs) : await db().getAll(...refs);
    return JSON.parse(chunks.map(d => d.data().text).join(""));
  }
  async function access(data, uid, edit = false) {
    const owner = data.owner || uid;
    if (!valid(owner) || !valid(data.scope)) throw new Error("Invalid voice note.");
    if (owner === uid) return owner;
    const health = data.scope.match(/^health:([^:]+):([^:]+)$/);
    let kind, sourceID, isPublic = false;
    if (health) {
      kind = "health"; sourceID = health[1];
      const ref = userRef(owner); const document = await snapshot(ref, (await ref.get()).data() || {});
      const book = document.notebooks.find(n => n.id === sourceID && !n.isDeleted);
      if (!book) throw new Error("This note is unavailable.");
      isPublic = book.isPrivate === false && book.notes?.some(n => n.id === health[2]);
    } else {
      kind = "legacy"; sourceID = data.category;
      if (!valid(sourceID) || !valid(data.noteID)) throw new Error("This note is unavailable.");
      const book = (await admin.database().ref("Users/" + owner + "/Notes/" + sourceID).get()).val();
      const note = book?.[data.noteID];
      if (!book) throw new Error("This note is unavailable.");
      const linked = note && String(note["Note name"] || "").includes("data-applaz-voice-scope=\"" + data.scope + "\"");
      isPublic = linked && (book.isPrivateNote === false || book.isPrivateNote === "false");
    }
    if (isPublic && !edit) return owner;
    if (!uid) throw new Error("Sign in to open this private note.");
    const shared = db().collection("collaborativeNotebooks").doc(hash(owner + ":" + kind + ":" + sourceID));
    const [book, member] = await Promise.all([shared.get(), shared.collection("members").doc(uid).get()]);
    if (!book.exists || book.data().deleted || !member.exists) throw new Error("This note is private.");
    return owner;
  }
  async function refreshLegacyMediaUsage(owner) {
    const [notes, profile] = await Promise.all([admin.database().ref("Users/" + owner + "/Notes").get(), admin.database().ref("Users/" + owner + "/photo").get()]);
    const paths = new Set();
    const text = JSON.stringify(notes.val()) + JSON.stringify(profile.val());
    for (const match of text.matchAll(/https:\/\/firebasestorage\.googleapis\.com\/v0\/b\/applaz-32772\.appspot\.com\/o\/([^?"<>\\\s]+)/g)) {
      try { const path = decodeURIComponent(match[1]); if (!path.startsWith("media-photos/") && !path.startsWith("private-voice/")) paths.add(path); } catch (_) { /* Not a storage path. */ }
    }
    let total = 0; const values = [...paths];
    for (let i = 0; i < values.length; i += 10) {
      const sizes = await Promise.all(values.slice(i, i + 10).map(async path => {
        try { const [meta] = await bucket().file(path).getMetadata(); return Number(meta.size) || 0; }
        catch (error) { if (error.code === 404) return 0; throw error; }
      }));
      total += sizes.reduce((a, b) => a + b, 0);
    }
    await userRef(owner).set({legacyPhotoBytes: total, legacyMediaIndexed: true}, {merge: true});
  }
  async function ensureLegacyMediaUsage(owner) { if (!(await userRef(owner).get()).data()?.legacyMediaIndexed) await refreshLegacyMediaUsage(owner); }
  async function cleanupStaleMedia(owner) {
    const account = userRef(owner);
    for (const [collection, counter] of [["voiceNotes", "voiceBytes"], ["uploadedPhotos", "uploadedPhotoBytes"]]) {
      for (const status of ["uploading", "deleting"]) {
        const docs = await account.collection(collection).where("status", "==", status).get();
        for (const doc of docs.docs) {
          const value = doc.data(); if (Date.now() - (value.deleteStartedAt || value.createdAt) < 900000) continue;
          await bucket().file(value.path).delete({ignoreNotFound: true});
          await db().runTransaction(async tx => {
            const [a, r] = await Promise.all([tx.get(account), tx.get(doc.ref)]);
            if (r.exists && r.data().status === status) { tx.delete(doc.ref); tx.set(account, {[counter]: Math.max(0, (a.data()?.[counter] || 0) - value.bytes)}, {merge: true}); }
          });
        }
      }
    }
  }
  const metaOut = d => { const value = {...d}; for (const key of ["path", "digest", "encryptionKey", "iv", "tag"]) delete value[key]; return value; };
  const voiceList = publicCall(async (data, uid) => {
    const owner = await access(data, uid);
    if (owner === uid) { await cleanupStaleMedia(owner); await ensureLegacyMediaUsage(owner); }
    const docs = await userRef(owner).collection("voiceNotes").where("scope", "==", data.scope).get();
    const account = (await userRef(owner).get()).data() || {};
    const owned = owner === uid ? await userRef(owner).collection("voiceNotes").where("status", "==", "ready").select().get() : null;
    return {ownedIDs: owned ? owned.docs.map(d => d.id) : null, recordings: docs.docs.filter(d => d.data().status === "ready").map(d => metaOut(d.data())), mediaBytes: owner === uid ? (account.photoBytes || 0) + (account.uploadedPhotoBytes || 0) + (account.legacyPhotoBytes || 0) + (account.voiceBytes || 0) : null, otherPhotoBytes: owner === uid ? (account.uploadedPhotoBytes || 0) + (account.legacyPhotoBytes || 0) : null, voiceBytes: owner === uid ? account.voiceBytes || 0 : null, mediaLimit: MEDIA_LIMIT};
  });
  const voiceUpload = call(async (data, uid) => {
    const owner = await access(data, uid, true);
    await ensureLegacyMediaUsage(owner);
    if (!/^[A-Za-z0-9-]{16,64}$/.test(data.id || "")) throw new Error("Invalid recording identity.");
    const {bytes, duration} = audioInfo(data.audio); const digest = hash(bytes);
    const encryptionKey = crypto.randomBytes(32); const iv = crypto.randomBytes(12);
    const cipher = crypto.createCipheriv("aes-256-gcm", encryptionKey, iv);
    let encrypted = Buffer.concat([cipher.update(bytes), cipher.final()]); const tag = cipher.getAuthTag();
    const ref = userRef(owner); const record = ref.collection("voiceNotes").doc(data.id); const path = "private-voice/" + owner + "/" + data.id + ".m4a";
    const cached = await db().runTransaction(async tx => {
      const [a, r] = await Promise.all([tx.get(ref), tx.get(record)]); const account = a.data() || {};
      if (r.exists) {
        if (r.data().digest !== digest || r.data().scope !== data.scope) throw new Error("Recording identity already used.");
        if (r.data().status !== "ready" && (r.data().status !== "uploading" || Date.now() - r.data().createdAt < 120000)) throw new Error("This recording is still saving. Try again shortly.");
        return r.data();
      }
      const document = await snapshot(ref, account, tx);
      const photoBytes = storagePolicy.photoCapacity(document, document, MEDIA_LIMIT).photoBytes;
      if (photoBytes + (account.uploadedPhotoBytes || 0) + (account.legacyPhotoBytes || 0) + (account.voiceBytes || 0) + bytes.length > MEDIA_LIMIT) throw new Error("Media storage is full. Delete photos or voice notes to make room.");
      tx.set(record, {id: data.id, createdBy: uid, scope: data.scope, bytes: bytes.length, duration, digest, path, encryptionKey: encryptionKey.toString("base64"), iv: iv.toString("base64"), tag: tag.toString("base64"), status: "uploading", createdAt: Date.now()});
      tx.set(ref, {photoBytes, voiceBytes: (account.voiceBytes || 0) + bytes.length}, {merge: true});
      return null;
    });
    if (cached?.status === "ready") return {recording: metaOut(cached)};
    if (cached) { const retry = crypto.createCipheriv("aes-256-gcm", Buffer.from(cached.encryptionKey, "base64"), Buffer.from(cached.iv, "base64")); encrypted = Buffer.concat([retry.update(bytes), retry.final()]); }
    try {
      await bucket().file(path).save(encrypted, {resumable: false, metadata: {contentType: "application/octet-stream", cacheControl: "private, no-store"}});
      await record.update({status: "ready"});
      return {recording: metaOut((await record.get()).data())};
    } catch (error) {
      const rolledBack = await db().runTransaction(async tx => {
        const [a, r] = await Promise.all([tx.get(ref), tx.get(record)]);
        if (r.exists && r.data().status === "uploading") { tx.delete(record); tx.set(ref, {voiceBytes: Math.max(0, (a.data()?.voiceBytes || 0) - bytes.length)}, {merge: true}); return true; }
        return false;
      });
      if (rolledBack) await bucket().file(path).delete({ignoreNotFound: true}).catch(() => {});
      throw error;
    }
  });
  async function recording(data, uid, edit = false) {
    const owner = await access(data, uid, edit);
    if (!valid(data.id)) throw new Error("Invalid recording.");
    const ref = userRef(owner).collection("voiceNotes").doc(data.id); const value = (await ref.get()).data();
    if (!value || value.scope !== data.scope || value.status !== "ready") throw new Error("This recording is unavailable.");
    return {owner, ref, value};
  }
  async function audioBytes(value) {
    const [encrypted] = await bucket().file(value.path).download();
    const decipher = crypto.createDecipheriv("aes-256-gcm", Buffer.from(value.encryptionKey, "base64"), Buffer.from(value.iv, "base64"));
    decipher.setAuthTag(Buffer.from(value.tag, "base64"));
    const bytes = Buffer.concat([decipher.update(encrypted), decipher.final()]);
    if (hash(bytes) !== value.digest) throw new Error("This recording couldn’t be read.");
    return bytes;
  }
  const voiceDownload = publicCall(async (data, uid) => {
    const {value} = await recording(data, uid); const bytes = await audioBytes(value);
    return {audio: bytes.toString("base64")};
  });
  const voiceDelete = call(async (data, uid) => {
    const owner = await access(data, uid, true);
    if (!valid(data.id)) throw new Error("Invalid recording.");
    const ref = userRef(owner).collection("voiceNotes").doc(data.id); const value = (await ref.get()).data();
    if (!value) return {deleted: true};
    if (value.scope !== data.scope || value.status !== "ready") throw new Error("This recording is still saving. Try again shortly.");
    await ref.update({status: "deleting", deleteStartedAt: Date.now()});
    try { await bucket().file(value.path).delete({ignoreNotFound: true}); }
    catch (error) { await ref.update({status: "ready"}); throw error; }
    await db().runTransaction(async tx => {
      const account = userRef(owner); const [a, r] = await Promise.all([tx.get(account), tx.get(ref)]);
      if (r.exists) { tx.delete(ref); tx.set(account, {voiceBytes: Math.max(0, (a.data()?.voiceBytes || 0) - value.bytes)}, {merge: true}); }
    });
    return {deleted: true};
  });
  const voiceTranscribe = call(async (data, uid) => {
    assertReady(); const {owner, value} = await recording(data, uid);
    if ((value.createdBy || owner) !== uid) throw new Error("Only the creator can transcribe this voice note.");
    if (!/^[A-Za-z0-9-]{16,64}$/.test(data.requestID || "")) throw new Error("Invalid transcription request.");
    const account = (await userRef(uid).get()).data();
    if (!account?.consent || !account.voiceConsent || !account.purchase) throw new Error("Allow AI and restore your Plus subscription first.");
    const purchase = db().collection("purchases").doc(account.purchase); const prior = (await purchase.get()).data();
    if (!prior || prior.uid !== uid) throw new Error("Restore your subscription first.");
    const info = await appleClient(prior.environment).getTransactionInfo(prior.transactionID); await verify(info.signedTransactionInfo, uid);
    const bytes = await audioBytes(value); const audio = audioInfo(bytes.toString("base64"));
    const request = userRef(uid).collection("requests").doc(data.requestID); const identity = hash(value.path + ":" + value.digest);
    let cached;
    await db().runTransaction(async tx => {
      const [w, r, a] = await Promise.all([tx.get(purchase), tx.get(request), tx.get(userRef(uid))]);
      if (!a.data()?.consent || !a.data()?.voiceConsent || w.data()?.uid !== uid) throw new Error("AI permission or subscription changed.");
      if (r.exists) { if (r.data().digest !== identity) throw new Error("Request identity already used."); if (r.data().result) { cached = r.data().result; return; } throw new Error("This transcription is already processing."); }
      tx.set(purchase, storagePolicy.reserve(w.data(), audio.cost));
      tx.set(request, {digest: identity, cost: audio.cost, status: "reserved", createdAt: Date.now()});
    });
    if (cached) return {...cached, balance: balance((await purchase.get()).data(), true, true)};
    try {
      const form = new FormData(); form.append("model", "gpt-transcribe"); form.append("file", new Blob([bytes], {type: "audio/mp4"}), "voice-note.m4a");
      const response = await fetch("https://api.openai.com/v1/audio/transcriptions", {method: "POST", headers: {Authorization: "Bearer " + process.env.OPENAI_API_KEY}, body: form, signal: AbortSignal.timeout(45000)});
      if (!response.ok) throw new Error("Transcription couldn’t finish. Your recording is still saved.");
      const result = await response.json();
      if (typeof result.text !== "string") throw new Error("No transcript was returned.");
      const answer = {text: result.text};
      await request.set({status: "complete", result: answer, expiresAt: admin.firestore.Timestamp.fromMillis(Date.now() + 86400000)}, {merge: true});
      return {...answer, balance: balance((await purchase.get()).data(), true, true)};
    } catch (error) { await request.set({status: "failed"}, {merge: true}); throw error; }
  }, true);
  const mediaPhotoUpload = call(async (data, uid) => {
    await cleanupStaleMedia(uid); await ensureLegacyMediaUsage(uid);
    const bytes = Buffer.from(typeof data.image === "string" ? data.image : "", "base64");
    if (!bytes.length || bytes.length > 20000 || bytes[0] !== 255 || bytes[1] !== 216) throw new Error("Photos must be JPEG and at most 20 KB.");
    const id = data.profile === true ? "profile" : data.id;
    if (id !== "profile" && !/^[A-Za-z0-9-]{16,64}$/.test(id || "")) throw new Error("Invalid photo identity.");
    const account = userRef(uid); const ref = account.collection("uploadedPhotos").doc(id);
    const path = "media-photos/" + uid + "/" + (id === "profile" ? crypto.randomUUID() : id) + ".jpg"; const token = crypto.randomUUID();
    const url = "https://firebasestorage.googleapis.com/v0/b/" + bucket().name + "/o/" + encodeURIComponent(path) + "?alt=media&token=" + token;
    let previous;
    await db().runTransaction(async tx => {
      const [a, r] = await Promise.all([tx.get(account), tx.get(ref)]); const state = a.data() || {}; previous = r.data();
      if (previous?.status === "uploading" && Date.now() - previous.createdAt < 120000) throw new Error("This photo is still saving.");
      const document = await snapshot(account, state, tx); const photoBytes = storagePolicy.photoCapacity(document, document, MEDIA_LIMIT).photoBytes;
      const updated = (state.uploadedPhotoBytes || 0) - (previous?.bytes || 0) + bytes.length;
      if (photoBytes + updated + (state.legacyPhotoBytes || 0) + (state.voiceBytes || 0) > MEDIA_LIMIT) throw new Error("Media storage is full. Delete photos or voice notes to make room.");
      tx.set(ref, {id, path, url, bytes: bytes.length, status: "uploading", createdAt: Date.now()});
      tx.set(account, {photoBytes, uploadedPhotoBytes: updated}, {merge: true});
    });
    try {
      await bucket().file(path).save(bytes, {resumable: false, metadata: {contentType: "image/jpeg", cacheControl: "no-cache", metadata: {firebaseStorageDownloadTokens: token}}});
      await ref.update({status: "ready"}); return {url};
    } catch (error) {
      await db().runTransaction(async tx => {
        const a = (await tx.get(account)).data() || {};
        if (previous) tx.set(ref, previous); else tx.delete(ref);
        tx.set(account, {uploadedPhotoBytes: Math.max(0, (a.uploadedPhotoBytes || 0) - bytes.length + (previous?.bytes || 0))}, {merge: true});
      }); throw error;
    }
  });
  async function releaseManagedPhotos(owner, paths) {
    if (!valid(owner)) return;
    const [notes, profile] = await Promise.all([admin.database().ref("Users/" + owner + "/Notes").get(), admin.database().ref("Users/" + owner + "/photo").get()]);
    const stillUsed = managedPaths(JSON.stringify(notes.val()) + JSON.stringify(profile.val()), owner);
    for (const path of paths) {
      if (!path.startsWith("media-photos/" + owner + "/") || stillUsed.has(path)) continue;
      await bucket().file(path).delete({ignoreNotFound: true});
      const refs = await userRef(owner).collection("uploadedPhotos").where("path", "==", path).get();
      await db().runTransaction(async tx => {
        const account = userRef(owner); const a = (await tx.get(account)).data() || {};
        const docs = refs.empty ? [] : await tx.getAll(...refs.docs.map(d => d.ref));
        let removed = 0;
        for (const doc of docs) if (doc.exists && doc.data().path === path) { removed += doc.data().bytes; tx.delete(doc.ref); }
        if (removed) tx.set(account, {uploadedPhotoBytes: Math.max(0, (a.uploadedPhotoBytes || 0) - removed)}, {merge: true});
      });
    }
  }
  const mediaPhotoRelease = call(async (data, uid) => { await releaseManagedPhotos(uid, managedPaths(String(data.url || ""), uid)); return {released: true}; });
  async function deleteScopedVoices(owner, scopes) {
    for (const scope of scopes) {
      const collection = userRef(owner).collection("voiceNotes");
      const query = scope.endsWith(":") ? collection.where("scope", ">=", scope).where("scope", "<", scope + "\uf8ff") : collection.where("scope", "==", scope);
      const docs = await query.get();
      for (const doc of docs.docs) if (doc.data().status === "ready") await voiceDelete.run({owner, scope: doc.data().scope, id: doc.id}, {auth: {uid: owner}});
    }
  }
  return {voiceList, voiceUpload, voiceDownload, voiceDelete, voiceTranscribe, mediaPhotoUpload, mediaPhotoRelease, releaseManagedPhotos, deleteScopedVoices, ensureLegacyMediaUsage, refreshLegacyMediaUsage};
};
function managedPaths(text, owner) {
  const paths = new Set();
  for (const match of String(text).matchAll(/https:\/\/firebasestorage\.googleapis\.com\/v0\/b\/applaz-32772\.appspot\.com\/o\/([^?"<>\\\s]+)/g)) {
    try { const path = decodeURIComponent(match[1]); if (path.startsWith("media-photos/" + owner + "/") && /^media-photos\/[A-Za-z0-9_:-]+\/[A-Za-z0-9-]+\.jpg$/.test(path)) paths.add(path); } catch (_) { /* Not one of our files. */ }
  }
  return paths;
}
module.exports.managedPaths = managedPaths;
