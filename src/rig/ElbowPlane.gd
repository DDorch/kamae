class_name ElbowPlane
extends RefCounted
## The fold plane of a hinge, as a rule the solve chain consumes (ADR 0003).
##
## The joint catalogue says the elbow is a hinge (Joints), but the solver is Godot's
## TwoBoneIK3D: it swings the root bone toward a pole point and never twists it, so the azimuth
## of the fold around the humeral axis — the plane — was never a coordinate. Six callers
## re-derived a pole point every frame and the plane drifted: measured +267° of free twist
## during the rise of shomen_uchi, elbow 35-67° above horizontal between t=0.6 and t=0.8.
##
## This module owns the plane. The rule is general and inherited: the domain default is that the
## elbow's fold bows downward for every arm limb of every mouvement, and a technique replaces the
## rule with the `elbow toward` verb, which writes the rule, not a point. Pose keys carry no
## plane data at all; the pole point is an internal detail of the adapter below.
##
## Interface, three faces:
## - authoring: `set_rule` / `rule_for` — a direction in the figure's frame per limb key;
## - runtime: `pole_point` (pure, scene-free) and `place` (the node-side adapter that puts the
##   pole before the solve runs), `corrected_fore_dir` for the near-straight window;
## - measurement: `fold_dir` / `plane_error_deg`, read by the build predicate.
##
## The near-straight degeneracy rule lives here too, with a single owner: when the chain is near
## straight the realised bend is ill-defined, and the rule still imposes the plane —
## `corrected_fore_dir` rebuilds the forearm at MIN_FLEX_DEG on the rule plane, so the hinge
## never flips side through a dip.

const POLE_OUT := 0.3
const MIN_FLEX_DEG := 12.0
## The cone floor of the domain default: the fold bows downward, i.e. its elevation stays at or
## below this many degrees. Measured on the validated endpoints the elbow bows down-and-out
## (50-85° of azimuth off straight down at garde), so "down" is an elevation cone, not an
## azimuth alignment: the cone pins the rise symptom (elbow 35-67° above horizontal) without
## moving the validated silhouette. The azimuth follows the authored pole, continuously.
const FLOOR_ELEV_DEG := -20.0
## The pole aims deeper than the cone floor: the solve lags its pole (engine-notes: the realised
## elbow angles lag up to ~40°), so a pole at the floor leaves the fold above it. Aiming at
## -45° rests the solved fold inside the cone, the way the validated film rested at garde.
const POLE_FLOOR_ELEV_DEG := -45.0


## Face d'authoring: the technique replaces the general rule for one limb.
static func set_rule(rig: CharacterRig, limb_key: String, dir_figure: Vector3) -> void:
	rig.plane_rules[limb_key] = dir_figure.normalized()


static func rule_for(rig: CharacterRig, limb_key: String) -> Vector3:
	## The rule direction in the figure's frame; the domain default bows the fold down.
	if rig.plane_rules.has(limb_key):
		return (rig.plane_rules[limb_key] as Vector3).normalized()
	return Vector3.DOWN


## The fold never bows above the cone floor: keep the azimuth, push the elevation down to it.
static func clamp_floor(n: Vector3, floor_deg: float = FLOOR_ELEV_DEG) -> Vector3:
	if n.length_squared() < 1e-10:
		return Vector3.ZERO
	var out := n.normalized()
	var floor_y := sin(deg_to_rad(floor_deg))
	if out.y > floor_y:
		out.y = floor_y
	return out.normalized()


## Face runtime pure: where the pole goes for this shoulder, wrist and rule. No scene, no rig:
## testable outside Godot's scene tree. `follow_azimuth` keeps the authored pole's azimuth and
## pins only the cone floor (the domain default); an explicit rule direction is taken as-is.
static func pole_point(shoulder: Vector3, wrist: Vector3, rule_dir: Vector3, bend_hint: Vector3,
		follow_azimuth: bool = false) -> Vector3:
	var chord := wrist - shoulder
	var span := chord.length()
	if span < 1e-4:
		return shoulder
	var c := chord / span
	var n := rule_dir - c * rule_dir.dot(c)
	if follow_azimuth:
		n = bend_hint - c * bend_hint.dot(c)
	if n.length_squared() < 1e-6:
		# The rule runs along the chord: the plane it names is undefined. Keep continuity with
		# where the bend is now, else pick any perpendicular, so the pole never jumps.
		n = bend_hint - c * bend_hint.dot(c)
		if n.length_squared() < 1e-6:
			n = c.cross(Vector3.RIGHT)
			if n.length_squared() < 1e-6:
				n = c.cross(Vector3.FORWARD)
	if follow_azimuth:
		# The domain default: the authored pole's azimuth, aimed below the cone floor so the
		# solved fold rests inside it despite the solve's lag.
		n = clamp_floor(n, POLE_FLOOR_ELEV_DEG)
	return shoulder + c * (span * 0.5) + n.normalized() * POLE_OUT


## Face runtime adapter: puts the pole on the rule plane, before the solve runs. `perturb` is a
## world-space direction another caller (MotionClearance) tilts the rule by, bounded; the rule
## stays the single source of the plane.
static func place(rig: CharacterRig, limb: Limb, perturb: Vector3 = Vector3.ZERO) -> void:
	var shoulder: Vector3 = rig.bone_world_transform(limb.root_bone).origin
	var wrist: Vector3 = limb.target.global_position
	# A chain authored straight has no fold to point: an off-chord pole would bend it into a
	# solve artifact (the offered arm at garde measured a 21° bend with the pole off the chord).
	# Put the pole on the chord and the solve keeps the authored straightness; the cone pole
	# takes over the frame the motion bends past the gate.
	var elbow_now: Vector3 = rig.bone_world_transform(limb.middle_bone).origin
	var chord_now := wrist - shoulder
	if chord_now.length() > 1e-4:
		var cn := chord_now.normalized()
		var u_now := (elbow_now - shoulder).normalized()
		var f_now := (wrist - elbow_now).normalized()
		if rad_to_deg(u_now.angle_to(f_now)) < 8.0:
			limb.pole.global_position = shoulder + chord_now * 0.5
			return
	var follow: bool = not rig.plane_rules.has(limb.key)
	var rule_world: Vector3 = rig.global_transform.basis * rule_for(rig, limb.key)
	if perturb.length_squared() > 1e-8:
		rule_world = (rule_world + perturb).normalized()
	# The azimuth comes from the rig's memory in figure space: a pose jump (a seek) would make
	# a pole node's world position meaningless as a hint; the memory does not care. Frame zero
	# starts from the figure's down, so nothing reads a pole left by another pose.
	var hint_world: Vector3 = rig.global_transform.basis * (
		rig.plane_azimuths.get(limb.key, Vector3.DOWN))
	var mid: Vector3 = (shoulder + wrist) * 0.5
	var pole: Vector3 = pole_point(shoulder, wrist, rule_world, hint_world, follow)
	rig.plane_azimuths[limb.key] = rig.global_transform.basis.inverse() * (pole - mid).normalized()
	limb.pole.global_position = pole


## The near-straight rule: the forearm direction at MIN_FLEX_DEG on the plane whose normal is
## `n` (perpendicular to the upper-arm direction `u`). The caller rotates the solved basis onto
## it; the hinge keeps one side through the dip.
static func corrected_fore_dir(u: Vector3, fore: Vector3, n: Vector3) -> Vector3:
	var np := n - u * n.dot(u)
	if np.length_squared() < 1e-8:
		return fore
	return (u * cos(deg_to_rad(MIN_FLEX_DEG)) \
		+ np.normalized() * sin(deg_to_rad(MIN_FLEX_DEG))).normalized()


static func wrap_pi(x: float) -> float:
	return x - TAU * round(x / TAU)


## The signed rotation about the chord `c` that brings the fold's elevation to the cone floor,
## taking the nearer of the two solutions per turn so the key's azimuth survives. Zero when the
## fold already obeys the cone, when the chain is straight, or when the chord is vertical and
## the elevation is frozen.
static func roll_delta(c: Vector3, fold: Vector3) -> float:
	var a := Vector3.UP.cross(c)
	if a.length_squared() < 1e-8:
		a = Vector3.RIGHT.cross(c)
	a = a.normalized()
	var b := c.cross(a)
	var amp := sqrt(a.y * a.y + b.y * b.y)
	if amp < 1e-8:
		return 0.0
	var phi := atan2(a.y, b.y)
	var cur := atan2(fold.dot(b), fold.dot(a))
	var sn := sin(deg_to_rad(FLOOR_ELEV_DEG)) / amp
	if sn > 1.0 or sn < -1.0:
		# The chord is too steep for the floor to be reachable: the plane's lowest fold is
		# what the cone can do on this frame, and that is still far below the horizontal the
		# maintainer sees as "elbow up". Roll to it instead of giving up.
		return wrap_pi(atan2(-b.y, -a.y) - cur)
	var t := asin(sn)
	var d1 := wrap_pi(t - phi - cur)
	var d2 := wrap_pi(PI - t - phi - cur)
	return d1 if absf(d1) <= absf(d2) else d2


## Face authoring, at key-apply time: a saved key's arm quaternions carry the roll the old solve
## happened to land on — plane data the design says keys must not carry (ADR 0003). Re-roll the
## chain around the shoulder-wrist chord until the fold obeys the cone: shoulder and wrist sit on
## the axis and do not move, the hand's local pose to the forearm is untouched, so the carry and
## the validated hand positions survive the roll. Nearest rotation wins, so the fold keeps the
## azimuth the key authored whenever that azimuth is already legal.
static func re_roll_key(rig: CharacterRig, limb: Limb) -> void:
	var sk: Skeleton3D = rig.skeleton
	var shoulder: Vector3 = rig.fk_bone_transform(limb.root_bone).origin
	var wrist: Vector3 = rig.fk_bone_transform(limb.end_bone).origin
	var elbow: Vector3 = rig.fk_bone_transform(limb.middle_bone).origin
	var chord := wrist - shoulder
	var span := chord.length()
	if span < 1e-4:
		return
	var c := chord / span
	var fold := fold_dir(shoulder, elbow, wrist)
	if fold.is_zero_approx():
		return
	var elev := asin(maxf(-1.0, minf(1.0, fold.y)))
	var floor_rad := deg_to_rad(FLOOR_ELEV_DEG)
	if elev <= floor_rad:
		return
	# Parameterise the fold by its angle in the plane perpendicular to the chord: fold =
	# a cos(theta) + b sin(theta), its elevation R sin(theta + phi). The cone floor is met at
	# two angles per turn; the nearer one keeps the key's azimuth.
	var delta := roll_delta(c, fold)
	if absf(delta) < 1e-6:
		return
	var fore_i: int = sk.find_bone(limb.middle_bone)
	var root_i: int = sk.find_bone(limb.root_bone)
	if fore_i < 0 or root_i < 0:
		return
	# The elbow sits on the upper arm's chain: rolling the forearm's own quaternion cannot move
	# it. Rotate the upper arm about the chord (the wrist lies on the axis and stays put), then
	# re-derive the forearm's local; the hand keeps its local pose, so the carry lives.
	var par_i: int = sk.get_bone_parent(root_i)
	var par_w: Transform3D = rig.fk_bone_transform(sk.get_bone_name(par_i)) if par_i >= 0 \
		else rig.global_transform
	var root_w: Transform3D = rig.fk_bone_transform(limb.root_bone)
	var fore_w: Transform3D = rig.fk_bone_transform(sk.get_bone_name(fore_i))
	var rot_w := Transform3D(Basis(c, delta), shoulder - Basis(c, delta) * shoulder)
	var root_w2: Transform3D = rot_w * root_w
	sk.set_bone_pose(root_i, par_w.affine_inverse() * root_w2)
	sk.set_bone_pose(fore_i, root_w2.affine_inverse() * (rot_w * fore_w))


## Face de mesure: the realised fold direction, perpendicular to the shoulder-wrist chord.
static func fold_dir(shoulder: Vector3, elbow: Vector3, wrist: Vector3) -> Vector3:
	var chord := wrist - shoulder
	var span := chord.length()
	if span < 1e-4:
		return Vector3.ZERO
	var cn := chord / span
	var f := elbow - (shoulder + cn * (elbow - shoulder).dot(cn))
	if f.length_squared() < 1e-10:
		return Vector3.ZERO
	return f.normalized()


## Angle, in degrees, between the realised fold and the rule (both perpendicular to the chord).
## The build predicate reads this: over 15° on an IK-resolved frame the motion fails the build.
static func plane_error_deg(fold: Vector3, rule_perp: Vector3) -> float:
	if fold.is_zero_approx() or rule_perp.is_zero_approx():
		return 0.0
	return rad_to_deg(fold.angle_to(rule_perp))