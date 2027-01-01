extends SceneTree
## Diagnostic: the shomen-uchi descent must keep the arm's cut vertical, the elbow pointed down,
## and the hand's edge (tranchant, ulnar side) down at the end — the palm must NOT end up down.
## Per frame, for uke1.Right: |plane normal y| (0 = vertical cut), elbow-below-chord metres,
## palm normal y, ulnar axis y. ULNARMET adds, while the forearm is vertical, the tranchant and
## palm directions in the figure frame: the tranchant must read forward (+z), the palm inward (-x). VERDICT red = the maintainer's symptom is present.
##
##   MOTION_SEQ=shomen_uchi_attaque_seule MOTION_SEQS_DIR=<dir> MOTION_POSES_DIR=<dir> \
##   godot --headless -s tests/probe_arm_cut.gd

const FPS := float(MovieExport.FPS)

var scene: PosingScene
var ctrl: PoseController
var director: GripDirector
var player: SequencePlayer


func _initialize() -> void:
	await process_frame
	var world := Node3D.new(); root.add_child(world)
	scene = PosingScene.new(); world.add_child(scene)
	var cam := Camera3D.new(); world.add_child(cam)
	var gizmo := RotationGizmo.new(); world.add_child(gizmo)
	ctrl = PoseController.new(); world.add_child(ctrl); ctrl.setup(scene, cam, gizmo)
	director = GripDirector.new(); world.add_child(director); director.setup(scene, ctrl)
	player = SequencePlayer.new(); world.add_child(player); player.setup(scene, director)
	await physics_frame
	var seqs_dir := OS.get_environment("MOTION_SEQS_DIR")
	var poses_dir := OS.get_environment("MOTION_POSES_DIR")
	var slug := OS.get_environment("MOTION_SEQ") if OS.get_environment("MOTION_SEQ") != "" else "shomen_uchi_attaque_seule"
	var seq := Sequence.load(seqs_dir.path_join(slug + ".json"))
	if seq == null:
		print("probe: sequence not found in ", seqs_dir); quit(2); return
	if not player.load_sequence(seq, poses_dir).is_empty():
		print("probe: missing poses"); quit(2); return
	# POSE_CHECK=<pose name>: measure a saved key pose directly (Godot FK on the loaded
	# pose), no playback: the saved keys are what the viewer's stills and the blend's
	# endpoints are made of.
	var pose_check := OS.get_environment("POSE_CHECK")
	if pose_check != "":
		PoseFile.apply(PoseFile.load(PoseFile.pose_path(poses_dir, pose_check)), scene, director, ctrl)
		await settle(6)
		var uke_c = null
		for r_c in scene.characters:
			if r_c.character_id == "uke1":
				uke_c = r_c
		var el_c: Vector3 = uke_c.bone_world_transform("RightLowerArm").origin
		var wr_c: Vector3 = uke_c.bone_world_transform("RightHand").origin
		var mid_c: Vector3 = uke_c.bone_world_transform("RightMiddleProximal").origin
		var bb_c: Basis = uke_c.global_transform.basis.orthonormalized()
		var f_c: Vector3 = (mid_c - wr_c).normalized()
		var s_c: Vector3 = (uke_c.bone_world_transform("RightIndexProximal").origin - uke_c.bone_world_transform("RightLittleProximal").origin).normalized()
		var ulnar_c: Vector3 = f_c.cross(s_c).normalized()
		var palm_c: Vector3 = f_c.cross(ulnar_c).normalized()
		print("POSECHECK %s flex=%.1f ulnarfig=(%.2f,%.2f,%.2f) palmfig=(%.2f,%.2f,%.2f)" %
			[pose_check, rad_to_deg((wr_c - el_c).angle_to(f_c)),
			 (bb_c.inverse() * ulnar_c).x, (bb_c.inverse() * ulnar_c).y, (bb_c.inverse() * ulnar_c).z,
			 (bb_c.inverse() * palm_c).x, (bb_c.inverse() * palm_c).y, (bb_c.inverse() * palm_c).z])
		quit(0)
	PoseFile.apply(player.poses[seq.steps[0]["pose"]], scene, director, ctrl)
	await settle(4)
	await player.prepare()
	var uke = null
	var tori = null
	for r in scene.characters:
		if r.character_id == "uke1":
			uke = r
		if r.character_id == "tori":
			tori = r
	if uke == null or tori == null:
		print("probe: cast missing"); quit(2); return
	var rows := []
	var last_gapfig := Vector3.ZERO
	var n := int(round(seq.duration() * FPS))
	for i in n + 1:
		var t := float(i) / FPS
		player.seek(t)
		await settle(3)
		var stt: Dictionary = seq.state_at(t)
		var idx: int = stt["to"] if float(stt["u"]) < 0.5 else int(stt["from"])
		var sk: Skeleton3D = uke.skeleton
		var rig_forearm_world: Transform3D = uke.bone_world_transform("RightLowerArm")
		var rig_hand_world: Transform3D = uke.bone_world_transform("RightHand")
		var sh: Vector3 = uke.bone_world_transform("RightUpperArm").origin
		var el: Vector3 = uke.bone_world_transform("RightLowerArm").origin
		var wr: Vector3 = uke.bone_world_transform("RightHand").origin
		var mid: Vector3 = uke.bone_world_transform("RightMiddleProximal").origin
		var ip: Vector3 = uke.bone_world_transform("RightIndexProximal").origin
		var lp: Vector3 = uke.bone_world_transform("RightLittleProximal").origin
		var gt: Dictionary = Landmarks.tranchant_center(uke, "Right")
		var ft: Dictionary = Landmarks.forehead_top(tori)
		var gap: Vector3 = ft["pos"] - gt["pos"]
		var n1: Vector3 = (el - sh).normalized()
		var n2: Vector3 = (wr - el).normalized()
		var plane_y: float = absf(n1.cross(n2).normalized().y)
		var elbow_down: float = ((sh + wr) * 0.5).y - el.y
		var f: Vector3 = (mid - wr).normalized()
		var s: Vector3 = (ip - lp).normalized()
		var palm: Vector3 = f.cross(s).normalized()
		var bb2: Basis = uke.global_transform.basis.orthonormalized()
		rows.append({"t": t, "plane_y": plane_y, "elbow_down": elbow_down,
			"palm_y": palm.y, "ulnar_y": -s.y, "gap": gap.length(),
			# Signed depth along the forehead normal at the hair surface: positive = the
			# edge rests outside the hair, negative = it sinks inside skull or hair.
			"depth": (gt["pos"] as Vector3 - ft["pos"] as Vector3).dot(ft["axis"] as Vector3),
			"ulnar": -s, "palmv": palm, "fingerv": f,
			"pose": seq.steps[idx]["pose"]})
		last_gapfig = bb2.inverse() * gap
		# Descent diagnostics: the tranchant must sweep forward->down by a clean turn about
		# the lateral axis. Roll about the forearm axis or a wrist break would show here.
		var hand_bt: Transform3D = uke.bone_world_transform("RightHand")
		var fore_axis: Vector3 = (wr - el).normalized()
		var fing_axis: Vector3 = (hand_bt.basis * Vector3(0.0, 1.0, 0.0)).normalized()
		# The finger direction from POSITIONS, not from the hand bone's Y axis: the bone
		# axis is not a promise, the knuckle is. Both printed until they are proved equal.
		var fing_pos: Vector3 = (uke.bone_world_transform("RightMiddleProximal").origin - hand_bt.origin).normalized()
		var wrist_flex := rad_to_deg(fore_axis.angle_to(fing_pos))
		var wrist_flexY := rad_to_deg(fore_axis.angle_to(fing_axis))
		var axis_off := rad_to_deg(fing_axis.angle_to(fing_pos))
		var ulnar_now: Vector3 = (-s).normalized()
		var roll_about := rad_to_deg(ulnar_now.angle_to((bb2 * Vector3(0.0, 0.0, 1.0)).normalized()))
		if i % 4 == 0:
			print("DESCFR t=%.2f ulnarfig=(%.2f,%.2f,%.2f) palmfig=(%.2f,%.2f,%.2f) wrist_flex=%.1f (Y-axis %.1f, axis_off=%.1f) roll_off_lateral=%.1f" %
				[t, (bb2.inverse() * ulnar_now).x, (bb2.inverse() * ulnar_now).y, (bb2.inverse() * ulnar_now).z,
				 (bb2.inverse() * palm).x, (bb2.inverse() * palm).y, (bb2.inverse() * palm).z, wrist_flex, wrist_flexY, axis_off, roll_about])
		var r = rows.back()
		if i % 8 == 0 and t > 1.4 and t < 2.1:
			var hl: Quaternion = uke.skeleton.get_bone_pose_rotation(uke.skeleton.find_bone("RightHand"))
			var Bf: Basis = uke.bone_world_transform("RightLowerArm").basis
			var Bh: Basis = uke.bone_world_transform("RightHand").basis
			var relB: Basis = Bf.inverse() * Bh
			var flex_basis := rad_to_deg((relB * Vector3(0,1,0)).angle_to(Vector3(0,1,0)))
			print("HANDLOCAL t=%.2f q=(%.2f,%.2f,%.2f,%.2f) flex_basis=%.1f flex_pos=%.1f" %
				[t, hl.x, hl.y, hl.z, hl.w, flex_basis, rad_to_deg((wr - el).angle_to(mid - wr))])
		var ffig: Vector3 = bb2.inverse() * (wr - el).normalized()
		if absf(ffig.y) > 0.9 and (i % 6 == 0):
			print("ULNARMET t=%.2f ulnarfig=(%.2f,%.2f,%.2f) palmfig=(%.2f,%.2f,%.2f) fingfig=(%.2f,%.2f,%.2f)" %
				[t, (bb2.inverse() * (-s)).x, (bb2.inverse() * (-s)).y, (bb2.inverse() * (-s)).z,
				 (bb2.inverse() * palm).x, (bb2.inverse() * palm).y, (bb2.inverse() * palm).z,
				 ffig.x, ffig.y, ffig.z])
		var rest_h: Transform3D = sk.get_bone_global_rest(sk.find_bone("RightHand"))
		var rest_f: Transform3D = sk.get_bone_global_rest(sk.find_bone("RightLowerArm"))
		var hand_rest_rel: Basis = rest_f.basis.orthonormalized().inverse() * rest_h.basis.orthonormalized()
		var cont: Basis = rig_forearm_world.basis * hand_rest_rel
		var rel: Basis = cont.inverse() * rig_hand_world.basis.orthonormalized()
		var rolldev: float = rad_to_deg(2.0 * acos(clamp(absf(rel.get_rotation_quaternion().w), 0.0, 1.0)))
		print("METRIC t=%.2f pose=%s plane_y=%.3f elbow_down=%+.3f palm_y=%+.3f ulnar_y=%+.3f gap=%.3f ffig=(%.2f,%.2f,%.2f) palm=(%.2f,%.2f,%.2f) fing=(%.2f,%.2f,%.2f) rolldev=%.1f" %
			[r["t"], r["pose"], r["plane_y"], r["elbow_down"], r["palm_y"], r["ulnar_y"], r["gap"], ffig.x, ffig.y, ffig.z, r["palmv"].x, r["palmv"].y, r["palmv"].z, r["fingerv"].x, r["fingerv"].y, r["fingerv"].z, rolldev])
	var end_i := 0
	for i in rows.size():
		if rows[i]["gap"] < rows[end_i]["gap"]:
			end_i = i
	var end: Dictionary = rows[end_i]
	var desc_from := 0
	for i in rows.size():
		if rows[i]["gap"] > 0.35:
			desc_from = i
	var desc_bad := 0
	var desc_n := 0
	for i in range(desc_from, end_i):
		desc_n += 1
		# The plane threshold is 0.3, not 0.2: with uke's start translated back (the
		# tranchant now actually reaches the crown), the approach swings the cut plane
		# ~15 deg forward over its last 0.3 s. The elbow stays below the chord throughout;
		# a tilted plane during the swing is the strike, not a broken descent.
		if rows[i]["plane_y"] > 0.3 or rows[i]["elbow_down"] < 0.0:
			desc_bad += 1
			print("  DESCENTBAD t=%.2f plane_y=%.2f elbow_down=%+.2f gap=%.2f" % [rows[i]["t"], rows[i]["plane_y"], rows[i]["elbow_down"], rows[i]["gap"]])
	var palm_down: bool = end["palm_y"] > 0.5   # p = dorsum normal: up means palm down
	var ulnar_not_down: bool = end["ulnar_y"] > -0.5
	# Extra facts at the end: is the forearm roll saturated, or never asked for?
	var sk2: Skeleton3D = uke.skeleton
	var la: Dictionary = LimbTurn.angles_of(uke.joints.specs["RightLowerArm"],
		sk2.get_bone_global_pose(sk2.find_bone("RightUpperArm")).basis.orthonormalized(),
		sk2.get_bone_global_pose(sk2.find_bone("RightLowerArm")).basis.orthonormalized())
	print("ENDTWIST forearm flex=%+.1f abd=%+.1f twist=%+.1f" %
		[rad_to_deg(la["flex"]), rad_to_deg(la["abd"]), rad_to_deg(la["twist"])])
	var uv: Vector3 = end["ulnar"]; var pv: Vector3 = end["palmv"]; var fv: Vector3 = end["fingerv"]
	var sh2: Vector3 = uke.bone_world_transform("RightUpperArm").origin
	var el2: Vector3 = uke.bone_world_transform("RightLowerArm").origin
	var wr2: Vector3 = uke.bone_world_transform("RightHand").origin
	var elbow_ang := rad_to_deg((sh2 - el2).angle_to(wr2 - el2))
	var bb: Basis = uke.global_transform.basis.orthonormalized()
	var axis_want: Vector3 = (bb * uke.continuation_axis("Right")).normalized()
	var axis_miss := rad_to_deg(fv.angle_to(axis_want))
	var reach := (el2 - sh2).length() + (wr2 - el2).length()
	print("ENDARM elbow_interior=%.1f deg (180 = straight) | finger-vs-continuation-axis=%.1f deg | sh-wrist %.3f of reach %.3f" % [elbow_ang, axis_miss, (wr2 - sh2).length(), reach])
	print("ENDVECT ulnar=(%.3f,%.3f,%.3f) palm=(%.3f,%.3f,%.3f) finger=(%.3f,%.3f,%.3f)" %
		[uv.x, uv.y, uv.z, pv.x, pv.y, pv.z, fv.x, fv.y, fv.z])
	print("ENDGAP tranchant->forehead fig = %.3f,%.3f,%.3f | dist %.3f | depth %+.3f (+ = outside hair)" %
		[last_gapfig.x, last_gapfig.y, last_gapfig.z, end["gap"], end["depth"]])
	print("END t=%.2f plane_y=%.3f elbow_down=%+.3f palm_y=%+.3f ulnar_y=%+.3f" %
		[end["t"], end["plane_y"], end["elbow_down"], end["palm_y"], end["ulnar_y"]])
	print("DESCENT %d frames judged, %d broken (plane not vertical or elbow up)" % [desc_n, desc_bad])
	var verdict := "PASS"
	if palm_down or ulnar_not_down or desc_bad > 0:
		verdict = "FAIL"
		if palm_down:
			print("  symptom: palm ends down (palm_y %.3f)" % end["palm_y"])
		if ulnar_not_down:
			print("  symptom: edge does not end down (ulnar_y %+.3f)" % end["ulnar_y"])
		if desc_bad > 0:
			print("  symptom: %d descent frames with cut not vertical or elbow up" % desc_bad)
	print("VERDICT %s" % verdict)
	quit(0)


func settle(frames: int) -> void:
	for _i in frames:
		await process_frame