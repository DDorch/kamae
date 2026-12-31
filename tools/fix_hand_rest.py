#!/usr/bin/env python3
"""One-shot: bake the hand-rest continuation fixup into assets/characters/mannequin.glb.

ADR 0001 (docs/adr/0001-hand-rest-continuation.md): at rest the MakeHuman hand rest basis sits
~6.035 deg off the forearm axis, so "the hand continues the forearm" was never the rig's zero
state and every neutral assertion paid for the offset. This patch rotates the RightHand/LeftHand
node rest quaternions by the measured minimal arc (finger direction onto the forearm axis, per
side), leaving the BIN chunk (inverse bind matrices) untouched: the hand mesh shifts ~6 deg at
rest, which is the accepted one-time cost of making continuation the free default.

The quaternions below were measured headless on the committed rig (Godot 4.6, rest pose,
2026-12-31): the minimal rotation mapping the finger direction onto the forearm axis,
expressed as the new rest-local rotation. generate_mannequin.py computes the same fixup from
its own rig for future regenerations (coordinate-free, no hardcoded quaternion).

Usage: python3 tools/fix_hand_rest.py [path/to/mannequin.glb]
"""
import json
import struct
import sys

# Measured rest-local rotations (glTF quaternion order x, y, z, w).
FIXUPS = {
    "RightHand": (-0.016551, 0.142592, 0.072191, 0.987007),
    "LeftHand": (-0.032925, -0.030368, -0.070957, 0.996473),
}


def patch(path: str) -> None:
    data = open(path, "rb").read()
    magic, version, length = struct.unpack_from("<III", data, 0)
    if magic != 0x46546C67 or version != 2:
        raise SystemExit(f"{path}: not a glTF 2.0 binary")
    if length != len(data):
        raise SystemExit(f"{path}: length mismatch")
    off = 12
    chunks = []
    json_bytes = None
    while off < len(data):
        clen, ctype = struct.unpack_from("<I4s", data, off)
        chunks.append((ctype, data[off + 8:off + 8 + clen]))
        if ctype == b"JSON":
            json_bytes = data[off + 8:off + 8 + clen]
        off += 8 + clen
    if json_bytes is None:
        raise SystemExit(f"{path}: no JSON chunk")
    doc = json.loads(json_bytes.decode("utf-8"))
    patched = 0
    for node in doc.get("nodes", []):
        name = node.get("name")
        if name in FIXUPS:
            node["rotation"] = list(FIXUPS[name])
            patched += 1
    if patched != len(FIXUPS):
        raise SystemExit(f"{path}: found {patched}/{len(FIXUPS)} hand nodes")
    out_json = json.dumps(doc, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    out_json += b" " * ((4 - len(out_json) % 4) % 4)  # glTF: JSON padded with spaces
    out = struct.pack("<III", 0x46546C67, 2, 0)
    out += struct.pack("<I4s", len(out_json), b"JSON") + out_json
    for ctype, cdata in chunks:
        if ctype == b"JSON":
            continue
        out += struct.pack("<I4s", len(cdata), ctype) + cdata
    open(path, "wb").write(out)
    print(f"patched {patched} hand rest rotations in {path}")


if __name__ == "__main__":
    patch(sys.argv[1] if len(sys.argv) > 1 else "assets/characters/mannequin.glb")