extends SceneTree
## The fold plane (src/rig/ElbowPlane.gd, ADR 0003): the rule is a direction, the pole is a
## derived point, the near-straight window is a rule too, and the measurement face agrees with
## what the eye would call "the elbow points down". Scene-free: the interface is the test
## surface, so these checks cross no rig and no Godot scene.

var failures := 0
func check(cond: bool, msg: String) -> void:
	if cond: print("PASS ", msg)
	else: failures += 1; print("FAIL ", msg)


func _initialize() -> void:
	var shoulder := Vector3(0.0, 1.2, 0.0)
	var wrist := Vector3(0.3, 0.9, 0.4)
	var chord := (wrist - shoulder).normalized()
	var rule := Vector3.DOWN

	# The pole sits POLE_OUT off the chord, on the rule plane, perpendicular to the chord.
	var hint := Vector3(0.0, -0.3, 0.0)
	var pole := ElbowPlane.pole_point(shoulder, wrist, rule, hint)
	var off := pole - (shoulder + wrist) * 0.5
	check(absf(off.dot(chord)) < 1e-5, "pole is perpendicular to the chord")
	check(absf(off.length() - ElbowPlane.POLE_OUT) < 1e-5, "pole sits POLE_OUT off the chord")
	var want := (rule - chord * rule.dot(chord)).normalized()
	check(off.normalized().distance_to(want) < 1e-5, "pole lies on the rule plane")

	# The rule runs along the chord: the plane it names is undefined; continuity wins.
	var pole2 := ElbowPlane.pole_point(shoulder, wrist, chord, hint)
	var off2 := pole2 - (shoulder + wrist) * 0.5
	check(absf(off2.dot(chord)) < 1e-5, "degenerate rule still leaves a perpendicular pole")
	var hint2 := (chord * 2.0 + Vector3(0.0, -0.3, 0.0)).normalized()
	var pole3 := ElbowPlane.pole_point(shoulder, wrist, chord, hint2)
	var off3 := pole3 - (shoulder + wrist) * 0.5
	check(off3.normalized().distance_to((hint2 - chord * hint2.dot(chord)).normalized()) < 1e-4,
		"degenerate rule follows the bend hint for continuity")

	# The cone floor: an authored pole pointing up is pushed down to the floor, azimuth kept.
	var up_hint := Vector3(0.0, 0.6, 0.2)
	var pole_up := ElbowPlane.pole_point(shoulder, wrist, rule, up_hint, true)
	var off_up := pole_up - (shoulder + wrist) * 0.5
	check(off_up.y <= ElbowPlane.POLE_OUT * sin(deg_to_rad(ElbowPlane.POLE_FLOOR_ELEV_DEG)) + 1e-4,
		"pole floor pins an up-pointing pole below the cone")

	# Nothing to follow either: any perpendicular, unit length, never NaN.
	var pole4 := ElbowPlane.pole_point(shoulder, wrist, chord, chord)
	check(pole4.is_finite() and absf((pole4 - (shoulder + wrist) * 0.5).length() - ElbowPlane.POLE_OUT) < 1e-5,
		"fully degenerate chain still gets a pole")

	# The near-straight rule: minimum flexion on the rule plane.
	var u := Vector3(0.0, -0.8, 0.6).normalized()
	var fore := Vector3(0.0, -0.9, 0.44).normalized()
	var n := Vector3(1.0, 0.0, 0.0)
	var fixed := ElbowPlane.corrected_fore_dir(u, fore, n)
	var flex_deg := rad_to_deg(acos(maxf(-1.0, minf(1.0, u.dot(fixed)))))
	check(absf(flex_deg - ElbowPlane.MIN_FLEX_DEG) < 1e-3, "corrected forearm holds MIN_FLEX_DEG")
	var n_perp := n - u * n.dot(u)
	check(absf(fixed.dot(u.cross(n_perp))) < 1e-5,
		"corrected forearm bows on the rule plane")

	# The measurement face: an elbow on the rule reads zero error, the opposite side reads 180.
	var elbow_on := (shoulder + wrist) * 0.5 + want * 0.1
	var fold := ElbowPlane.fold_dir(shoulder, elbow_on, wrist)
	check(ElbowPlane.plane_error_deg(fold, want) < 0.5, "elbow on the rule plane reads no error")
	var elbow_off := (shoulder + wrist) * 0.5 - want * 0.1
	var fold2 := ElbowPlane.fold_dir(shoulder, elbow_off, wrist)
	check(absf(ElbowPlane.plane_error_deg(fold2, want) - 180.0) < 0.5, "elbow opposite the rule reads 180")
	var straight := ElbowPlane.fold_dir(shoulder, (shoulder + wrist) * 0.5, wrist)
	check(straight.is_zero_approx(), "a straight chain has no fold direction")

	# Guarded roll (ADR 0003 amended): the roll must not swing the elbow sideways. Steep chord
	# with the fold out to the side: the plane's lowest point lies sideways, outside the guard.
	var c_steep := Vector3(0.1, 1.0, 0.15).normalized()
	var fold_side := Vector3(1.0, 0.0, 0.0)
	fold_side = (fold_side - c_steep * fold_side.dot(c_steep)).normalized()
	var up_steep := Vector3(0.3, 0.9, 0.3).normalized()
	var fore_steep := Vector3(0.5, -0.8, 0.3).normalized()
	var roll_side := ElbowPlane.best_roll(c_steep, fold_side, up_steep, fore_steep)
	check(roll_side.azim <= ElbowPlane.AZIM_MAX_DEG + 0.5
		and absf(rad_to_deg(roll_side.delta)) <= ElbowPlane.MAX_ROLL_DEG + 0.01,
		"guarded roll stays inside the guards on a steep chord, no sideways throw")

	# Flat chord, fold up-forward: the cone floor is reachable inside the guards, and the
	# guarded roll takes it.
	var c_flat := Vector3(1.0, 0.0, 0.0)
	var fold_up := Vector3(0.0, 0.5, -0.866).normalized()
	var up_flat := Vector3(0.9, -0.4, 0.1).normalized()
	var fore_flat := Vector3(0.8, -0.5, -0.2).normalized()
	var roll_flat := ElbowPlane.best_roll(c_flat, fold_up, up_flat, fore_flat)
	check(roll_flat.elev <= ElbowPlane.FLOOR_ELEV_DEG + 0.5,
		"guarded roll reaches the cone floor when the guards allow")
	check(absf(rad_to_deg(roll_flat.delta)) <= ElbowPlane.MAX_ROLL_DEG + 0.01
		and roll_flat.spin <= ElbowPlane.TWIST_MAX_DEG + 0.5
		and roll_flat.azim <= ElbowPlane.AZIM_MAX_DEG + 0.5,
		"guarded roll stays inside every guard")

	# Straight chain along the chord: the roll spins the bones; the guards cap that spin.
	var roll_straight := ElbowPlane.best_roll(c_flat, fold_up, c_flat, c_flat)
	check(roll_straight.spin <= ElbowPlane.TWIST_MAX_DEG + 0.5
		and absf(rad_to_deg(roll_straight.delta)) <= ElbowPlane.MAX_ROLL_DEG + 0.01,
		"guarded roll caps the spin on a straight chain")

	if failures > 0:
		print("ELBOW PLANE: ", failures, " failures")
		quit(1)
	else:
		print("ELBOW PLANE: all checks pass")
		quit(0)