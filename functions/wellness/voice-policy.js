"use strict";
const MEDIA_LIMIT = 1000000;
// Read AAC sample tables so a forged client duration cannot undercharge credits.
function audioInfo(encoded) {
  if (typeof encoded !== "string" || encoded.length > 1333336 || !/^[A-Za-z0-9+/]*={0,2}$/.test(encoded)) throw new Error("Invalid voice recording.");
  const bytes = Buffer.from(encoded, "base64");
  if (!bytes.length || bytes.length > MEDIA_LIMIT || bytes.toString("ascii", 4, 8) !== "ftyp") throw new Error("Choose an M4A voice recording.");
  const tracks = []; let payloadBytes = 0;
  function atoms(start, end, track) {
    for (let pos = start; pos + 8 <= end;) {
      const size = bytes.readUInt32BE(pos); const type = bytes.toString("ascii", pos + 4, pos + 8);
      if (size < 8 || pos + size > end) throw new Error("This recording couldn’t be read.");
      if (type === "mdat") payloadBytes += size - 8;
      if (type === "trak") { const next = {}; tracks.push(next); atoms(pos + 8, pos + size, next); }
      else if (["moov", "mdia", "minf", "stbl"].includes(type)) atoms(pos + 8, pos + size, track);
      if (track && type === "hdlr" && size >= 20) track.handler = bytes.toString("ascii", pos + 16, pos + 20);
      if (track && type === "stsd" && size >= 52) {
        track.codec = bytes.toString("ascii", pos + 20, pos + 24);
        track.rate = bytes.readUInt32BE(pos + 48) >>> 16;
      }
      if (track && type === "stsz") {
        if (size < 20) throw new Error("Invalid audio sample table.");
        const constant = bytes.readUInt32BE(pos + 12); const count = bytes.readUInt32BE(pos + 16);
        if (!count || count > 1000000 || (!constant && 20 + count * 4 !== size)) throw new Error("Invalid audio samples.");
        let total = constant * count;
        if (!constant) for (let i = 0; i < count; i++) total += bytes.readUInt32BE(pos + 20 + i * 4);
        track.count = count; track.bytes = total;
      }
      pos += size;
    }
  }
  atoms(0, bytes.length);
  if (tracks.length !== 1 || tracks[0].handler !== "soun" || tracks[0].codec !== "mp4a" || tracks[0].rate !== 16000 || !tracks[0].count || tracks[0].bytes !== payloadBytes) throw new Error("This voice recording couldn’t be read. Please record it again in Applaz.");
  const duration = tracks[0].count * 1024 / 16000;
  return {bytes, duration, cost: 2 * Math.ceil(duration / 60)};
}
module.exports = {MEDIA_LIMIT, audioInfo};
