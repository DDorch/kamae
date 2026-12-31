---
name: kamae-technique
description: Tight loop for tuning kamae technique scripts (IK rig) — encoded contact/orientation probes (`expect`), named `METRIC` lines, two-pass `point`, 3D-only review on a temporary HTTP server. Use when tuning, fixing or creating a technique JSON, or when a hand/wrist alignment or contact probe is at stake.
whenToUse: Activate on requests to tune or fix a kamae technique, on alignment/contact complaints about an animation, or before any parameter iteration on techniques/*.json.
---

# Kamae technique loop

The maintainer's acceptance criteria live in the technique's `expect` block, not in chat
history. The loop closes when every `EXPECT` passes **and** the maintainer has validated the
modelling in the 3D viewer.

## Steps

1. Read `techniques/<slug>.json`: the `expect` entries of the phase under work are the
   contract (`contact` = from/to/offset/max, `align_wrist` = max degrees). A criterion the
   user states that has no `expect` entry gets encoded before iterating.
2. After any GDScript edit, run `--check-only` on the edited script: a parse error costs a
   full failed build otherwise.
3. Headless build, no renders:
   `XDG_DATA_HOME=/tmp/godotdata MOTION=0 FLOOR=0 SMOOTH=0 $GODOT --headless -s tools/build_technique.gd -- techniques/<slug>.json`
   Read the `METRIC` and `EXPECT` lines; a non-zero exit means the contract is broken.
4. Iterate on the move parameters. Measurements live as named `METRIC` lines in
   `src/posing/TechniqueScript.gd`; a missing measurement gets added there.
5. `point` goes stale after any geometry change (the forearm axis moves with elev/out/elbow).
   Two-pass: build, read the forearm axis the solver ended with, set `point` to it, rebuild.
6. When every `EXPECT` passes (or the maintainer has accepted a named excess), serve the
   3D-only review page and wait for the validation:
   - `GALLERY_ONLY=<slug> GALLERY_NO_VIDEO=1 GALLERY_OUT=<tmp-dir> python3 tools/gallery.py`
     (slim_glb needs PIL on PYTHONPATH);
   - `python3 -m http.server <port> --directory <tmp-dir>` in the background;
   - send the maintainer `http://127.0.0.1:<port>/` — orbit, phase buttons, playback speeds.
   Video is abandoned in this project: the review page carries the 3D animation only.
   The loop closes when the maintainer validates the viewer; commit after that.

## Reference (consult on demand)

- Knob effects on the wrist: `elev`/`out`/`elbow` place the wrist by FK; `out` (abduction)
  couples into wrist alignment — a straight arm (`out` 0) aligns, a large `out` bends the
  wrist against its ranges. `wrist_neutral` is an assertion (dominant cost term); whatever
  the ranges still refuse shows up as `neutral_excess` on the METRIC line. Keeping an
  approach's parameters **and** a neutral wrist is a rig-level question (wrist ranges or the
  forearm roll budget), not a parameter one — that is #40 territory.
- Full script format: `docs/technique-scripts.md`. Ranges and cost terms: `docs/joints.md`.
- Setup, tests, conventions: `CLAUDE.md`.
- Catalog runs: `tools/export_site_media.py` (preflights GDScript, exits non-zero on any
  failed technique).