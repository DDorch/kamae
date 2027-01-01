extends SceneTree
## Prints world positions of key bones of a saved pose: godot --headless -s measure_pose.gd -- <pose.json>

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: -- <pose.json>")
		quit(2)
		return
	var path: String = args[0]
	var world := Node3D.new(); root.add_child(world)
	var scene := PosingScene.new(); world.add_child(scene)
	var cam := OrbitCamera.new(); world.add_child(cam)
	var gizmo := RotationGizmo.new(); world.add_child(gizmo)
	var ctrl := PoseController.new(); world.add_child(ctrl); ctrl.setup(scene, cam, gizmo)
	var director := GripDirector.new(); world.add_child(director); director.setup(scene, ctrl)
	await physics_frame
	PoseFile.apply(PoseFile.load(path), scene, director, ctrl)
	for i in 6:
		await process_frame
	for r in scene.characters:
		print("%s root %s" % [r.character_id, r.global_position])
		for bone in ["Hips", "Spine", "Chest", "Head", "RightShoulder", "LeftShoulder",
				"RightHand", "LeftHand", "RightUpperLeg", "LeftUpperLeg",
				"RightLowerLeg", "LeftLowerLeg", "RightFoot", "LeftFoot", "RightToe", "LeftToe"]:
			var v: Vector3 = r.bone_world_transform(bone).origin
			print("  %-14s y=%6.3f  x=%6.3f z=%6.3f" % [bone, v.y, v.x, v.z])
		print("  resting_lowest=%.3f lowest_point=%.3f" % [Ukemi.resting_lowest(r), Ukemi.lowest_point(r)])
		var segs := Anatomy.segments(r)
		var dressed := r.gi_visible
		for bone in ["Hips", "Spine", "Chest", "RightUpperLeg", "LeftUpperLeg", "RightLowerLeg", "LeftLowerLeg", "RightFoot", "LeftFoot", "RightHand", "LeftHand", "Head"]:
			if not segs.has(bone): continue
			var seg: Array = segs[bone]
			var cloth := 0.0
			if dressed:
				cloth = 0.035 if bone.ends_with("Arm") else (0.015 if not bone.ends_with("Hand") and not bone.ends_with("Foot") else 0.0)
			print("    %-14s bottom=%.3f (origin_y=%.3f r=%.3f cloth=%.2f)" % [bone, min(seg[0].y, seg[1].y) - seg[2] - cloth, min(seg[0].y, seg[1].y), seg[2], cloth])
	quit(0)