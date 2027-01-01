extends SceneTree
## Read-only probe for DDorch/aikidoagro#32. Runs the shomen-uchi attack technique twice
## (last phase not saved): once with the requested palm rolled about the finger axis (a twist-like
## over-ask), once with the requested point swung about the palm normal (a swing-like over-ask).
## A recorder modifier between TwistFollow and HandOrient captures the exact inputs HandOrient
## sees and replicates its cost function. Changes nothing in the engine.

class Recorder extends SkeletonModifier3D:
	var rig: CharacterRig
	var printed := false
	func _process_modification_with_delta(_delta: float) -> void:
		if printed:
			return
		printed = true
		var sk := get_skeleton()
		var joints: Joints = rig.joints
		var limb: Limb = rig.limbs["RightArm"]
		var bi := sk.find_bone("RightHand"); var ri := sk.find_bone("RightUpperArm"); var mi := sk.find_bone("RightLowerArm")
		var mid_spec: Dictionary = joints.specs["RightLowerArm"]
		var end_spec: Dictionary = joints.specs["RightHand"]
		var root_spec: Dictionary = joints.specs["RightUpperArm"]
		var wanted := (sk.global_transform.affine_inverse() * limb.target.global_transform).basis.orthonormalized()
		var root_origin := sk.get_bone_global_pose(ri).origin
		var end_origin := sk.get_bone_global_pose(bi).origin
		var line := (end_origin - root_origin).normalized()
		var root0 := sk.get_bone_global_pose(ri).basis.orthonormalized()
		var root_parent := sk.get_bone_global_pose(sk.get_bone_parent(ri)).basis.orthonormalized()
		var mid0 := sk.get_bone_global_pose(mi).basis.orthonormalized()
		var mid_parent0 := sk.get_bone_global_pose(sk.get_bone_parent(mi)).basis.orthonormalized()
		var axis0 := (end_origin - sk.get_bone_global_pose(mi).origin).normalized()
		var hand_rest := Basis(end_spec["rest_q"])
		var curl: float = JointLimits._curl(sk, joints, "Right")
		var end_ctx := {"curl": curl}
		var m_now := LimbTurn.angles_of(mid_spec, mid_parent0, mid0)
		var outcome := func(phi_deg: float) -> Dictionary:
			var turn := Basis(line, deg_to_rad(phi_deg)) if absf(phi_deg) > 1e-9 else Basis.IDENTITY
			var mid := (turn * mid0).orthonormalized()
			var mid_parent := (turn * mid_parent0).orthonormalized()
			var hand := (mid * hand_rest).orthonormalized()
			var axis := turn * axis0
			var need := LimbTurn.twist_between(hand, wanted, axis)
			var roll := LimbTurn.roll_within(mid_spec, mid_parent, mid, axis, need)
			var mid_rolled := (Basis(axis, roll) * mid).orthonormalized()
			var wrist := LimbTurn.angles_of(end_spec, mid_rolled, wanted)
			var wex: Dictionary = Joints.excess(end_spec, wrist, end_ctx)
			var wex_sum: float = wex["flex"] + wex["abd"] + wex["twist"]
			var rangles := LimbTurn.angles_of(root_spec, root_parent, (turn * root0).orthonormalized())
			var rex: Dictionary = Joints.excess(root_spec, rangles)
			var rex_sum: float = rex["flex"] + rex["abd"] + rex["twist"]
			var cost: float = wex_sum + LimbTurn.TURN_COST_PER_DEG * absf(phi_deg) + 4.0 * rex_sum
			return {"cost": cost, "roll": roll, "need": rad_to_deg(need), "wrist": wrist, "wex": wex,
				"rex_sum": rex_sum, "wex_sum": wex_sum}
		print("RECORDER pre-pass mid angles: flex=%.2f abd=%.2f twist=%.2f | shoulder: %s | curl=%.3f" % [
			m_now["flex"], m_now["abd"], m_now["twist"], LimbTurn.angles_of(root_spec, root_parent, root0), curl])
		for phi in [-90.0, -60.0, -30.0, 0.0, 30.0, 60.0, 90.0]:
			var o: Dictionary = outcome.call(phi)
			var w: Dictionary = o["wrist"]; var we: Dictionary = o["wex"]
			print("RECORDER phi=%4.0f cost=%8.3f need=%7.1f roll=%6.1f wrist(f/a/t)=%6.1f/%6.1f/%6.1f wex=%5.2f/%5.2f/%5.2f rex=%5.2f" % [
				phi, o["cost"], o["need"], rad_to_deg(o["roll"]), w["flex"], w["abd"], w["twist"],
				we["flex"], we["abd"], we["twist"], o["rex_sum"]])
		print("RECORDER cost(0)=", outcome.call(0.0)["cost"],
			" search=", LimbTurn.search(func(p: float) -> float: return outcome.call(p)["cost"]),
			" descend=", LimbTurn.descend(func(p: float) -> float: return outcome.call(p)["cost"]))


func _run_variant(scene: PosingScene, ctrl: PoseController, director: GripDirector, mode: String) -> void:
	var ts := TechniqueScript.new(self, scene, director, ctrl)
	var s: Dictionary = TechniqueScript.load_file("res://techniques/shomen_uchi_attaque.json")
	var phases: Array = s["phases"]
	(phases[phases.size() - 1] as Dictionary)["save"] = false
	# Over-ask the hand orientation in the figure's frame: roll the palm about the finger axis
	# (twist-like demand) or swing the point about the palm normal (swing-like demand).
	var last: Dictionary = phases[phases.size() - 1]["do"][-1]
	var pt: Array = last["point"]; var pm: Array = last["palm"]
	var f: Vector3 = Vector3(pt[0], pt[1], pt[2]).normalized()
	var pl0: Vector3 = Vector3(pm[0], pm[1], pm[2])
	pl0 = (pl0 - f * pl0.dot(f)).normalized()
	if mode == "twist":
		var pv: Vector3 = pl0.rotated(f, deg_to_rad(55.0))
		last["palm"] = [pv.x, pv.y, pv.z]
	else:
		var qv: Vector3 = Vector3(pt[0], pt[1], pt[2]).rotated(pl0, deg_to_rad(45.0))
		last["point"] = [qv.x, qv.y, qv.z]
	print("=== VARIANT ", mode, ": palm=", last["palm"], " point=", last["point"], " ===")
	var report: Dictionary = await ts.run(s, "res://tests/out/probe_handorient")
	print("RUN errors=", report["errors"])
	for i in 4:
		await process_frame
	var uke: CharacterRig = scene.get_character("uke1")
	var limb: Limb = uke.limbs["RightArm"]
	var ho: HandOrient = limb.hand_orient
	var sk: Skeleton3D = uke.skeleton
	print("STATE last_turn_deg=", ho.last_turn_deg, " last_middle_twist_deg=", ho.last_middle_twist_deg,
		" local_search=", ho.local_search)
	print("STATE REFUSED ", uke.joint_limits.report())
	var rec := Recorder.new()
	rec.rig = uke
	sk.add_child(rec)
	sk.move_child(rec, limb.twist.get_index() + 1)
	for i in 3:
		await process_frame
	print("STATE (after recorder pass) last_turn_deg=", ho.last_turn_deg, " last_middle_twist_deg=", ho.last_middle_twist_deg)


func _initialize() -> void:
	await process_frame
	var world := Node3D.new(); root.add_child(world)
	var scene := PosingScene.new(); world.add_child(scene)
	var cam := Camera3D.new(); world.add_child(cam)
	var gizmo := RotationGizmo.new(); world.add_child(gizmo)
	var ctrl := PoseController.new(); world.add_child(ctrl); ctrl.setup(scene, cam, gizmo)
	var director := GripDirector.new(); world.add_child(director); director.setup(scene, ctrl)
	await physics_frame
	await _run_variant(scene, ctrl, director, "twist")
	await _run_variant(scene, ctrl, director, "swing")
	quit()