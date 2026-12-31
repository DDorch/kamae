# Arm posing: what the engine can do today, and what a shomen cut needs

Research for DDorch/aikidoagro#15 (wayfinder map #14). Read against the code at `e66aba6`:
`src/posing/TechniqueScript.gd`, `src/rig/{Limb,Joints,JointLimits,HandOrient,TwistFollow,LimbTurn,Anatomy,CharacterRig}.gd`,
`src/posing/{Staging,Attacks,PoseController}.gd`, `tools/generate_mannequin.py`, `assets/characters/mannequin.glb`,
`docs/technique-scripts.md`. Nothing here is implemented; this is what the code does and a recommended form for the
next verb.

## 1. Does `bend` accept UpperArm / LowerArm?

**Mechanically yes, semantically no — and not while the arm is in IK.**

- `_bend` (`TechniqueScript.gd:342-362`) looks the bone up with `find_bone` and writes a pose rotation. Nothing in
  it restricts the bone name; the doc (`docs/technique-scripts.md:114`) only *mentions* spine, neck, head, thigh,
  shin, and no script in `techniques/` bends an arm bone (all 139× `"bend": "…Spine"`, 96× `Chest`, plus
  `LowerLeg`/`Neck`).
- What it does on any bone: builds a rotation from the figure's **current** basis — `turn` about up, `side` about
  forward, `forward` about the figure's left (`TechniqueScript.gd:349-351`, sign-flipped for `UpperLeg`), converts
  it into the bone's **parent rest frame** (`frame = sk.global_transform.basis * get_bone_global_rest(parent).basis`,
  `:357-360`), and writes `set_bone_pose_rotation((frame⁻¹ · turn · frame) · rest)` (`:362`). Setting, not adding.
- On `UpperArm` that is a figure-frame Euler swing of the arm (forward = sagittal, side = lateral, turn = about the
  vertical). It would be **overwritten every frame** if the arm is in `Limb.Mode.IK`, because `TwoBoneIK3D` drives
  `UpperArm`/`LowerArm` (`Limb.gd:54-63`) and `TwistFollow`/`HandOrient` rewrite them again after the solve
  (`Limb.build`, `Limb.gd:64-82`). It only survives in FK. `JointLimits` then clamps it inside the shoulder range
  (flex −60…180, abd −45…180, twist ±90 — `Joints.gd:84-87`).
- On `LowerArm` it is worse: the rotation axes are the figure's, not the elbow's hinge. The catalogue gives the
  elbow a real fold axis — the rest elbow's fold direction, `Anatomy.rest_bend_local` (`Joints.gd:91-94`,
  `Anatomy.gd:136-149`) — and `_bend` does not use it. With the upper arm hanging, figure-frame "forward" happens
  to fold the elbow; raise the upper arm 45° and the same numbers fold it along the wrong plane. The elbow hinge
  range is −5…155° (`Joints.gd:95`).

So: `bend` is not a usable arm-angle control. An arm pose needs the joint catalogue's own angles
(`Joints.rotation(spec, flex, abd, twist)`, `Joints.gd:279-286`) or an IK target computed from them.

## 2. How `hand` places the hand, and why point/palm break the wrist

**The solver.** Each arm is one `Limb` (`CharacterRig.gd:67-72`): root `UpperArm`, middle `LowerArm`, end `Hand`,
solved by Godot's `TwoBoneIK3D` toward a target node with a pole node (`Limb.build`, `Limb.gd:47-63`). The solver
is active only in `Mode.IK`; `_hand` switches the arm to IK first (`TechniqueScript.gd:372-373`). **TwoBoneIK3D
does not stretch**: past the reach the hand stops short — `Limb.reach_shortfall` (`Limb.gd:157-162`) and the red
target handle (`CharacterRig.gd:104-109`). It also never touches the end bone's rotation
(`PoseController.gd:166-169`).

**The elbow's pole.** Default `reset_pole` (`Limb.gd:106-112`) puts the pole at the midpoint of shoulder→target
plus `ARM_POLE_OFFSET = (0.12, −0.45, −0.10)` (`Limb.gd:11`), mirrored in x for the right arm: the elbow hangs
**down, a little out and back**. The `elbow` verb steers it (`TechniqueScript.gd:199-204`, pole = shoulder +
figure-frame `toward`, default `[0, −0.3, −0.2]`). Note the ordering trap: `_hand` calls `limb.reset_pole()` on
**every** invocation (`TechniqueScript.gd:393`), so an `elbow` move before a `hand` move is wiped — the elbow
control only works if it comes after. This is most of the "coude ouvert vers l'extérieur": with the hand up at
head height, the default pole sits below the shoulder→hand line and the elbow swings out and back.

**point/palm.** `_hand` computes a world hand basis from the rest pose (`_hand_basis`, `TechniqueScript.gd:434-457`:
fingers from wrist→middle knuckle, palm normal from the index/little knuckles, oriented in the figure's frame),
sets the **target's** full transform, and turns on `orient_to_target` (`:388-390`). That enables the `HandOrient`
modifier (`HandOrient.gd`), which runs after the IK solve and distributes the requested hand orientation through
the joints that can give it (`HandOrient.gd:89-153`):

1. turn the whole limb about the shoulder→wrist line (`LimbTurn.search`; the shoulder's out-of-range costs
   `ROOT_WEIGHT = 4.0` per degree, `HandOrient.gd:32,139-140`),
2. roll the forearm (pronation/supination) as far as its range allows (`HandOrient.gd:149-153`),
3. the wrist takes what is left; `JointLimits` (last in the stack, `CharacterRig.gd:162-165`) holds it inside
   flex −70…80, abd −20…30, twist ±45 (`Joints.gd:104-108`), and a closed fist shrinks those ranges further
   (`Joints.gd:298-305`, read from the knuckles in `JointLimits.gd:39-41`).

**Why the wrist breaks.** Two ways to ask for the impossible:

- **Target out of reach.** TwoBoneIK3D stops short, so the forearm arrives along a different line than the
  orientation assumes; `HandOrient` still forces the requested basis, the wrist saturates at its range edge, and
  the hand visibly misses the ask. `JointLimits.refused` records it and the build report says
  `wrist …°, past …°` (`JointLimits.gd:50-59`, `Joints.describe`, `Joints.gd:346-357`).
- **Orientation the arm cannot roll into** at that elbow position (palm facing a direction the shoulder turn plus
  forearm roll cannot produce): same saturation, same clamped-edge look. `Limb.gd:27-31` says why orientation is
  off by default: "forcing an absolute orientation that the arm's natural roll cannot reach twists the wrist far
  enough to shear the skinned mesh." Grips and point/palm opt in because they capture or compute an orientation
  close to what the arm can do.

**Keeping the blade edge down through the descent.** The mechanism already exists and is per-phase: set the hand's
orientation explicitly at every phase of the cut — `hand` with `palm`/`point` writes the target's basis
(`TechniqueScript.gd:388-390`), `HandOrient` holds it every frame, and `PoseBlend` interpolates the two poses'
targets between phases. Pair it with `elbow toward` (after the `hand` move, per the pole-reset trap above) to keep
the elbow low. Writing the hand bone's rotation directly would be redirected to the IK target anyway
(`PoseController.set_bone_rotation` → `target_driven_limb`, `PoseController.gd:170-201`). What is missing is not a
new orientation mechanism but **direct angle control** so the author does not compute wrist positions by hand and
hit the reach wall silently.

## 3. The rig's real arm length

From `assets/characters/mannequin.glb` node translations (bone-local, along +y; the mannequin is built by
`tools/generate_mannequin.py` at `scale=0.1`, metres), cross-checked against `Limb.chain_length`
(`Limb.gd:150-154`), which sums exactly these two at runtime:

| Segment | Length (m) |
|---|---|
| `UpperArm` — shoulder joint → elbow | **0.2420** |
| `LowerArm` — elbow → wrist | **0.2385** |
| shoulder joint → wrist, fully extended (`chain_length`, the IK reach) | **0.4805** |
| clavicle (`Shoulder` root → shoulder joint) | 0.1276 |
| `Hand` — wrist → middle knuckle | 0.1021 |

Rest-pose landmarks (right side, character at origin facing +z): shoulder joint (−0.170, 1.320, 0.019), wrist
(−0.453, 1.016, 0.183) — a 0.447 m straight line in the slightly-bent A-pose; head origin (0.002, 1.464, 0.021),
0.224 m from the shoulder joint of the same figure.

Consequences for the cut: the wrist target of any `hand`/`arm` move must stay within **0.4805 m of the shoulder
joint** (keep a few cm of margin — JointLimits refusals and the red handle both flag going past); an
`elev 45 / elbow 60` pose puts the wrist 0.416 m from the shoulder (law of cosines, interior angle 120°), inside
the reach. Tori's shoulder→Uke's-crâne distance at the attack's ma-ai (0.9 m, `data/attacks.json` shomenuchi) is
the number to check with `{"where": …}` before writing the final `hand to` offset.

## 4. Is there already a way to set a bone's rotation directly?

At the **API level, yes**; as a **script verb, no** (only `bend`/`straighten`, `TechniqueScript.gd:187-196`).

- `PoseController.set_bone_rotation(rig, bone, q)` (`PoseController.gd:191-201`): any local quaternion, held
  inside the joint's range by `within_range` → `Joints.clamp_rotation` (`:207-210`); for a hand whose IK target
  drives it, the rotation is redirected to the target's basis instead (`:170-175,215-220`).
- `PoseController.set_joint_angles(rig, bone, flex, abd, twist)` (`PoseController.gd:300-303`): the anatomical
  angles of the catalogue, clamped (`Joints.clamp_angles`, `Joints.gd:320-327`) then `Joints.rotation`
  (`:279-286`). Used by the side panel (`SidePanel.gd:754`) and tested (`tests/test_joints.gd:69-108`); not
  reachable from a technique script.
- `Limb.capture_solved_rotations` / `apply_rotations` (`Limb.gd:167-176`): bake an IK solve back to plain FK.
- `Ukemi.turn_bone` / `Ukemi.bend_about` (`Ukemi.gd:240-251, 381-392`): rotate a bone about a world axis, from
  its current pose or from rest — the fall code's own direct-rotation tools.
- Saved poses write quaternions per bone with clamping (`PoseImport.gd:275-276`, `PoseFile.gd:217`).

## 5. Recommended mechanism for the vertical shomen cut

**A new `arm` verb, IK-based, that places the wrist by forward kinematics from anatomical angles.** FK writing
would bypass `TwistFollow` (humerus twist that keeps the elbow crease facing the fold, `TwistFollow.gd:1-17`),
`HandOrient` (roll distribution) and the grip machinery, and any later `hand` move flips the arm back to IK; the
IK route reuses all of it and reports refusals the way every other move already does.

Proposed form (same conventions as the rest of `docs/technique-scripts.md`: `[right, up, forward]` in the
figure's frame, degrees):

```json
{"arm": "tori.Right", "elev": 45, "out": 10, "elbow": 60, "palm": [-1, 0, 0], "point": [1, 0, 0.2]}
```

| Key | Meaning |
|---|---|
| `elev` | upper-arm elevation **above the horizontal**, degrees (0 horizontal, 90 straight up, negative below; positive in the figure's sagittal plane, i.e. forward-up) |
| `out` | optional: how far the upper arm leaves the body's frontal plane (abduction), degrees; default 0–10 |
| `elbow` | elbow flexion, degrees (0 straight … 155 folded; hinge range −5…155, `Joints.gd:95`); default keeps the current bend |
| `palm` / `point` | as in `hand`: `[right, up, forward]`, either may be left out; sets the target's basis and `orient_to_target` (`TechniqueScript.gd:388-390,434-457`) |

Behaviour:

1. switch the arm to IK (as `_hand` does, `:372-373`);
2. forward kinematics from the angles: upper-arm direction from `elev`/`out`, elbow = shoulder + 0.2420 m along
   it, forearm = upper-arm direction rotated about the chosen fold axis by `elbow`, wrist = elbow + 0.2385 m —
   the same lengths `Limb.chain_length` reads (`Limb.gd:150-154`); set `limb.target` there;
3. place the **pole** in the fold plane (default down-and-back like `ARM_POLE_OFFSET`, or an optional `toward`
   key with the `elbow` verb's semantics) so `TwoBoneIK3D` reproduces the intended elbow instead of the default
   hanging one;
4. `palm`/`point` exactly as `_hand` does them;
5. report as today: out-of-reach (red handle, `reach_shortfall`) and `JointLimits` refusals land in
   `report.json` and the build print.

The cut then reads, phase by phase (each phase re-poses, `PoseBlend` interpolates):

```json
{"do": [ {"arm": "tori.Right", "elev": 45, "elbow": 60, "palm": [-1, 0, 0]} ]}          // raised, blade edge down
{"do": [ {"arm": "tori.Right", "elev": 10, "elbow": 15, "palm": [-1, 0, 0],
          "point": [0.2, -0.9, 0.3]} ]}                                                   // descending, elbow opening
{"do": [ {"hand": "tori.Right", "to": "uke1.Head", "offset": [0, 0.10, 0],
          "palm": [-1, 0, 0]} ]}                                                           // contact: tranchant bas
```

(`palm: [-1, 0, 0]` = palm facing the figure's left, i.e. inward for the right hand — paume intérieure; the
little-finger edge then faces down, tranchant bas. The final `hand to` keeps the contact exact and the target's
orientation explicit through the last frames.)

**Périmé depuis l'ADR 0002** : le bloc ci-dessus montre l'ancien chemin. Depuis, le contact se
*vérifie* par repères (`"from": "uke1.RightHand.tranchant_center"`, `"to": "tori.Head.forehead_top"`),
jamais par un `hand to` épinglé sur une tête (`docs/technique-scripts.md:221-223`) ; le ciblage par
repère arrivera avec le solveur de contact.

**Cheaper interim without code changes:** the same cut is reachable today with `hand at/to` computed by hand
(shoulder + trig, budget 0.4805 m), `elbow toward` **after** every `hand` move (the pole reset, §2), and
`point`/`palm` per phase — but that is exactly the trig-and-guesswork the `arm` verb exists to remove, and the
out-of-reach/wrist-saturation failure modes remain silent until the report is read.

## Sources

- `src/posing/TechniqueScript.gd` — verbs (`:31-33`), `_bend` (`:342-362`), `_hand` (`:369-396`), `_hand_basis`
  (`:434-457`), `elbow` (`:199-204`).
- `src/rig/Limb.gd` — TwoBoneIK3D build (`:47-63`), pole (`:106-112`), `chain_length`/`reach_shortfall`
  (`:150-162`), orient-to-target rationale (`:27-31`).
- `src/rig/Joints.gd` — shoulder/elbow/wrist specs (`:84-108`), `rotation`/`angles`/`clamp_angles` (`:265-327`).
- `src/rig/JointLimits.gd`, `HandOrient.gd`, `TwistFollow.gd`, `LimbTurn.gd`, `Anatomy.gd` — the solve chain.
- `src/posing/{PoseController,Staging,Attacks}.gd` — `set_bone_rotation`/`set_joint_angles`
  (`PoseController.gd:191-201,300-303`), `hand_at`/`hang_arm` (`Staging.gd:33-41,439-442`), attack hand placement
  (`Attacks.gd:95-107`).
- `assets/characters/mannequin.glb` — bone translations (lengths above); `tools/generate_mannequin.py`.
- `data/attacks.json` — shomenuchi entry (Uke's raised hand `[-0.04, 0.44, 0.12]` from the shoulder, plain IK,
  no orientation).