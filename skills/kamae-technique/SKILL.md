---
name: kamae-technique
description: Tight loop for tuning kamae technique scripts (IK rig) — encoded contact/orientation probes (`expect`), named `METRIC` lines, two-pass `point`, 3D-only review on a temporary HTTP server. Use when tuning, fixing or creating a technique JSON, or when a hand/wrist alignment or contact probe is at stake.
whenToUse: Activate on requests to tune or fix a kamae technique, on alignment/contact complaints about an animation, or before any parameter iteration on techniques/*.json.
---

# Kamae technique loop

The maintainer's acceptance criteria live in the technique's `expect` block, not in chat
history. The loop closes when every `EXPECT` passes **and** the maintainer has validated the
modelling in the 3D viewer.

## Scope: build only what was asked

Default scope is **the technique being worked on** (`tools/technique.sh techniques/<slug>.json`, or
`build_technique.gd` on a single JSON). Never run whole-catalog generation
(`export_site_media.py` without `--only`, loops over every technique) without an **explicit**
maintainer request: a full run takes hours and most decisions touch one technique. When a rig
change genuinely needs a catalog re-bake, agree the scope and the duration with the maintainer
first, and prefer `--only` / `--resume` over a blind full run.

## Steps

1. Read `techniques/<slug>.json`: the `expect` entries of the phase under work are the
   contract (`contact` = from/to/offset/max, `align_wrist` = max degrees). A criterion the
   user states that has no `expect` entry gets encoded before iterating.
2. After any GDScript edit, run `--check-only` on the edited script: a parse error costs a
   full failed build otherwise.
3. Headless build, no renders, via the self-resolving entry point (no GODOT/PYTHONPATH/XDG to
   remember; `tools/technique.sh doctor` prints what resolves if anything is missing):
   `MOTION=0 FLOOR=0 SMOOTH=0 VIEWER=0 tools/technique.sh techniques/<slug>.json --no-video`
   Read the `METRIC` and `EXPECT` lines; a non-zero exit means the contract is broken.
4. Iterate on the move parameters. Measurements live as named `METRIC` lines in
   `src/posing/TechniqueScript.gd`; a missing measurement gets added there.
5. `point` goes stale after any geometry change (the forearm axis moves with elev/out/elbow).
   Two-pass: build, read `METRIC forearm_axis` (the forearm axis in the script's frame, X
   flipped like `_where`), set `point` to it, rebuild. When the technique wants continuation,
   `point` **is** that axis and `align_wrist` then reads ~0.
6. When every `EXPECT` passes (or the maintainer has accepted a named excess), serve the
   3D-only review page and wait for the validation:
   - `GALLERY_ONLY=<slug> GALLERY_NO_VIDEO=1 GALLERY_OUT=<tmp-dir> python3 tools/gallery.py`
     (slim_glb needs PIL on PYTHONPATH);
   - `python3 -m http.server <port> --directory <tmp-dir>` in the background;
   - send the maintainer `http://127.0.0.1:<port>/` — orbit, phase buttons, playback speeds.
   Video is abandoned in this project: the review page carries the 3D animation only.
   The loop closes when the maintainer validates the viewer; commit after that.

## Reference (consult on demand)

- The rig's zero is continuation: the hand rest continues the forearm (ADR 0001), so there is no
  neutrality knob and no cost term — `point` set to `METRIC forearm_axis` gives `align_wrist` ~0.
  `out` (abduction) still couples into what the wrist has to do when a request asks for swing;
  whatever the ranges refuse is named on `METRIC align_wrist`, never clamped silently.
- Full script format: `docs/technique-scripts.md`. Ranges, continuation and the solver:
  `docs/joints.md`. Decisions recorded: `docs/adr/`.
- Setup, tests, conventions: `AGENTS.md` (binding rules) and `CLAUDE.md` (setup detail).
- Catalog runs: `tools/export_site_media.py` (preflights GDScript, exits non-zero on any
  failed technique).