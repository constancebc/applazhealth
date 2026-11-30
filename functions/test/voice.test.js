"use strict";
const test = require("node:test"); const assert = require("node:assert/strict");
const {audioInfo, MEDIA_LIMIT} = require("../wellness/voice-policy");
const {managedPaths} = require("../wellness/voice");
const p = require("../wellness/policy");
function atom(type, body) { const header = Buffer.alloc(8); header.writeUInt32BE(body.length + 8); header.write(type, 4); return Buffer.concat([header, body]); }
function audio(samples = 16, payloadSize = samples * 10) {
  const handler = Buffer.alloc(12); handler.write("soun", 8);
  const entry = Buffer.alloc(44); entry.write("mp4a", 4); entry.writeUInt32BE(16000 * 65536, 32);
  const description = Buffer.concat([Buffer.alloc(8), entry]);
  const sizes = Buffer.alloc(12); sizes.writeUInt32BE(payloadSize / samples, 4); sizes.writeUInt32BE(samples, 8);
  return Buffer.concat([atom("ftyp", Buffer.from("M4A \0\0\0\0")), atom("moov", atom("trak", atom("mdia", Buffer.concat([atom("hdlr", handler), atom("minf", atom("stbl", Buffer.concat([atom("stsd", description), atom("stsz", sizes)])))])))), atom("mdat", Buffer.alloc(payloadSize))]);
}
test("voice duration and credits come from AAC frames, never client fields", () => {
  const a = audioInfo(audio().toString("base64")); assert.equal(a.duration, 1.024); assert.equal(a.cost, 2);
  assert.equal(audioInfo(audio(1000).toString("base64")).cost, 4);
});
test("malformed, oversized, non-AAC or mixed-container recordings fail", () => {
  for (const value of ["bad", Buffer.alloc(MEDIA_LIMIT + 1).toString("base64"), Buffer.from("not audio").toString("base64")]) assert.throws(() => audioInfo(value));
  const bad = audio(); const i = bad.indexOf(Buffer.from("mp4a")); bad.write("avc1", i); assert.throws(() => audioInfo(bad.toString("base64")));
  const corrupt = audio(); corrupt.writeUInt32BE(999999, 0); assert.throws(() => audioInfo(corrupt.toString("base64")));
});
test("photo allowance shares remaining capacity with voice without blocking text", () => {
  const photo = Buffer.from([255, 216, 1, 2]).toString("base64");
  const document = {notebooks: [{id: "book", notes: [{id: "note", body: "Keep this writing", attachments: [photo]}]}], meals: []};
  const result = p.photoCapacity(document, {}, 0);
  assert.equal(result.photoStorageFull, true); assert.equal(result.document.notebooks[0].notes[0].body, "Keep this writing");
  assert.equal(p.photoCapacity(document, {}, 4).photoStorageFull, false);
});
test("cleanup touches only this owner's managed photos", () => {
  const path = "media-photos/alice/1234-5678.jpg";
  const url = "https://firebasestorage.googleapis.com/v0/b/applaz-32772.appspot.com/o/" + encodeURIComponent(path) + "?alt=media&token=x";
  assert.deepEqual([...managedPaths(JSON.stringify({body: "<img src=\"" + url + "\">"}), "alice")], [path]);
  assert.equal(managedPaths(url, "bob").size, 0);
  assert.equal(managedPaths("https://elsewhere.test/o/" + encodeURIComponent(path), "alice").size, 0);
});
module.exports = {audio};

test("Apple-generated AAC works and forged movie duration cannot lower its credit cost", () => {
  const bytes = require("node:fs").readFileSync(__dirname + "/fixtures/synthetic-tone.m4a");
  const original = audioInfo(bytes.toString("base64")); assert.equal(original.cost, 2); assert.ok(original.duration >= 1 && original.duration < 1.2);
  const forged = Buffer.from(bytes); const movie = forged.indexOf(Buffer.from("mvhd")); assert.ok(movie > 0);
  forged.writeUInt32BE(1, movie + 20); assert.equal(audioInfo(forged.toString("base64")).duration, original.duration);
});
