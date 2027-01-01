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
## Guards on the roll (ADR 0003, amended after the armement review): rotation about the chord
## moves the fold's azimuth and spins the bones; a roll that breaks either is not a correction of
## the elbow, it is a re-choreography of the arm (measured: +/-80 deg rolls threw the elbow 90 deg
## outward and supinated the upper arm beyond human). The guarded roll scans the circle of
## rotations and takes the lowest fold that stays inside every guard.
const MAX_ROLL_DEG := 75.0
const AZIM_MAX_DEG := 50.0
const TWIST_MAX_DEG := 90.0
## On a steep chord the fold plane is nearly horizontal and an elevation floor degenerates: the
## maintainer's choice is the side cone — the fold's horizontal direction stays in the figure's
## rear-outward quadrant (elbow never front, never inward). How far it sits outside, in degrees.
const SIDE_CONE_FAIL_DEG := 45.0
const STEEP_COS := 0.5


## Degrees the fold's horizontal direction sits outside the rear-outward quadrant of the figure.
static func side_cone_err_deg(fold: Vector3, fwd: Vector3, out: Vector3) -> float:
	var h := Vector3(fold.x, 0.0, fold.z)
	if h.length_squared() < 1e-12:
		return 0.0
	h = h.normalized()
	var phi := rad_to_deg(atan2(h.dot(out), h.dot(-fwd)))
	return maxf(0.0, maxf(-phi, phi - 90.0))


## Signed angle of n about x (n and n2 projected perpendicular to unit x).
static func _spin_about(n: Vector3, n2: Vector3, x: Vector3) -> float:
	var p0 := n - x * n.dot(x)
	var p1 := n2 - x * n2.dot(x)
	if p0.length_squared() < 1e-12 or p1.length_squared() < 1e-12:
		return 0.0
	return rad_to_deg(atan2(x.dot(p0.cross(p1)), p0.dot(p1)))


## Horizontal angle between two directions: how far the elbow swung sideways.
static func _azim_between(f0: Vector3, f1: Vector3) -> float:
	var h0 := Vector2(f0.x, f0.z)
	var h1 := Vector2(f1.x, f1.z)
	if h0.length_squared() < 1e-12 or h1.length_squared() < 1e-12:
		return 0.0
	return rad_to_deg(absf(h0.angle_to(h1)))


## Guarded roll about the chord: the lowest fold reachable without swinging the azimuth beyond
## AZIM_MAX_DEG or spinning upper arm / forearm beyond TWIST_MAX_DEG. Returns
## {delta, elev, azim, spin}. Delta 0 when every better fold breaks a guard: on such a frame the
## authored silhouette stands and the export predicate reports the excess instead of hiding it.
static func best_roll(c: Vector3, fold: Vector3, upper: Vector3, fore: Vector3,
		fwd: Vector3 = Vector3(0, 0, -1), out: Vector3 = Vector3(1, 0, 0)) -> Dictionary:
	var steep := absf(c.y) >= STEEP_COS
	var a := Vector3.UP.cross(c)
	if a.length_squared() < 1e-8:
		a = Vector3.RIGHT.cross(c)
	a = a.normalized()
	var b := c.cross(a)
	var f0 := fold.normalized()
	var best := {
		"delta": 0.0,
		"elev": rad_to_deg(asin(maxf(-1.0, minf(1.0, f0.y)))),
		"azim": 0.0,
		"spin": 0.0,
		"err": side_cone_err_deg(f0, fwd, out) if steep
			else rad_to_deg(asin(maxf(-1.0, minf(1.0, f0.y)))),
		"steep": steep,
	}
	var candidates: Array = [0.0]
	var amp := sqrt(a.y * a.y + b.y * b.y)
	if amp > 1e-8:
		var cur := atan2(f0.dot(b), f0.dot(a))
		if not steep:
			var phi := atan2(a.y, b.y)
			candidates.append(wrap_pi(atan2(-b.y, -a.y) - cur))
			var sn := sin(deg_to_rad(FLOOR_ELEV_DEG)) / amp
			if sn >= -1.0 and sn <= 1.0:
				var t := asin(sn)
				candidates.append(wrap_pi(t - phi - cur))
				candidates.append(wrap_pi(PI - t - phi - cur))
		var d := -deg_to_rad(MAX_ROLL_DEG)
		while d <= deg_to_rad(MAX_ROLL_DEG) + 1e-6:
			candidates.append(d)
			d += deg_to_rad(5.0)
	for d0 in candidates:
		var delta: float = wrap_pi(float(d0))
		if absf(rad_to_deg(delta)) > MAX_ROLL_DEG + 0.01:
			continue
		var r := Basis(c, delta)
		var f1 := r * f0
		var elev := rad_to_deg(asin(maxf(-1.0, minf(1.0, f1.y))))
		var err := side_cone_err_deg(f1, fwd, out) if steep else elev
		var azim := _azim_between(f0, f1)
		var u1 := (r * upper).normalized()
		var v1 := (r * fore).normalized()
		var m0 := f0 - upper * f0.dot(upper)
		if m0.length_squared() < 1e-8:
			m0 = c - upper * c.dot(upper)
		var g0 := f0 - fore * f0.dot(fore)
		if g0.length_squared() < 1e-8:
			g0 = c - fore * c.dot(fore)
		var spin := maxf(
			absf(_spin_about(m0, r * m0, u1)),
			absf(_spin_about(g0, r * g0, v1))
		)
		if spin > TWIST_MAX_DEG + 0.5:
			continue
		# The azimuth guard protects gentle chords, where a sideways swing is a lateral throw.
		# On a steep chord the sideways direction IS the elbow side the side cone names.
		if not steep and azim > AZIM_MAX_DEG + 0.5:
			continue
		if err < best.err - 1e-6 or (absf(err - best.err) < 1e-6 and absf(delta) < absf(best.delta)):
			best = {"delta": delta, "elev": elev, "azim": azim, "spin": spin, "err": err, "steep": steep}
	return best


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