extends SceneTree
## Do the landmarks sit on the bodies they name?
##
## Landmarks (ADR 0002) owns two surface points: the centre of the tranchant and the top of the
## forehead. This test pins them to the rig with readings that do NOT go through the module: the
## ulnar side from the little-finger bone, the skull from the head bone's own frame. A landmark
## that drifts off the edge of the hand or off the sphere fails here, not in a render.
##
##   godot --headless -s tests/check_landmarks.gd

var scene: PosingScene
var ctrl: PoseController
var director: GripDirector
var failures := 0


func check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS ", msg)
	else:
		failures += 1
		print("FAIL ", msg)


func _initialize() -> void:
	await process_frame
	var world := Node3D.new(); root.add_child(world)
	scene = PosingScene.new(); world.add_child(scene)
	var cam := Camera3D.new(); world.add_child(cam)
	var gizmo := RotationGizmo.new(); world.add_child(gizmo)
	ctrl = PoseController.new(); world.add_child(ctrl); ctrl.setup(scene, cam, gizmo)
	director = GripDirector.new(); world.add_child(director); director.setup(scene, ctrl)
	await physics_frame
	scene.add_character("tori", "Tori", "Tori")
	scene.add_character("uke1", "Uke", "Uke")
	await settle(6)
	var tori = null
	var uke = null
	for r in scene.characters:
		if r.character_id == "tori":
			tori = r
		if r.character_id == "uke1":
			uke = r
	if tori == null or uke == null:
		print("FAIL cast missing"); quit(1); return

	# --- the tranchant centre: on the ulnar edge of uke's right hand -------------------------
	var gt: Dictionary = Landmarks.tranchant_center(uke, "Right")
	check(not gt.is_empty(), "tranchant_center resolves on the right hand")
	var hand_bt: Transform3D = uke.bone_world_transform("RightHand")
	var ip: Vector3 = uke.bone_world_transform("RightIndexProximal").origin
	var lp: Vector3 = uke.bone_world_transform("RightLittleProximal").origin
	var to_index: Vector3 = (ip - lp).normalized()
	# the axis points away from the index finger: the little-finger side, the glossary's edge
	check(gt["axis"].dot(-to_index) > 0.9, "tranchant axis points to the little-finger side (%.2f)" % gt["axis"].dot(-to_index))
	# the point itself: mid along the hand, mid depth, at the ulnar edge of the palm box
	var pb: Dictionary = uke.palm_box("Right")
	var local: Vector3 = hand_bt.affine_inverse() * gt["pos"]
	var w: Vector3 = uke.fingers.palm_width("Right").normalized()
	check(absf(local.dot(w) - float(pb["across_min"])) < 0.002, "tranchant centre at the ulnar edge of the palm box")
	check(local.y > float(pb["y_min"]) - 0.002 and local.y < float(pb["y_max"]) + 0.002,
		"tranchant centre between wrist and knuckles (y %.3f of [%.3f, %.3f])" % [local.y, pb["y_min"], pb["y_max"]])
	# stability: resolving twice on the same pose gives the same point
	check((Landmarks.tranchant_center(uke, "Right")["pos"] - gt["pos"]).length() < 1e-6, "tranchant centre stable across resolves")

	# --- the forehead top: on the skull sphere, above the brow --------------------------------
	var ft: Dictionary = Landmarks.forehead_top(tori)
	var head_bt: Transform3D = tori.bone_world_transform("Head")
	var centre: Vector3 = head_bt * Landmarks.SKULL_CENTRE
	check(absf((ft["pos"] - centre).length() - Landmarks.SKULL_RADIUS) < 0.0005, "forehead top on the skull sphere")
	var hl: Vector3 = head_bt.affine_inverse() * ft["pos"]
	check(hl.y > Landmarks.SKULL_CENTRE.y and hl.z > Landmarks.SKULL_CENTRE.z,
		"forehead top above and before the skull centre (head frame y %.3f z %.3f)" % [hl.y, hl.z])
	check(absf(ft["axis"].length() - 1.0) < 0.0005 and ft["axis"].dot((ft["pos"] - centre).normalized()) > 0.99,
		"forehead axis is the sphere's outward normal there")

	# --- the resolver dispatches on bone and landmark -----------------------------------------
	var rt: Dictionary = Landmarks.resolve(uke, "RightHand", "tranchant_center")
	check(not rt.is_empty() and rt["pos"].distance_to(gt["pos"]) < 1e-6,
		"resolve RightHand.tranchant_center matches the direct call")
	check(Landmarks.resolve(uke, "RightHand", "forehead_top").is_empty(), "forehead_top refused on a hand")
	check(Landmarks.resolve(tori, "Head", "tranchant_center").is_empty(), "tranchant refused on the head")
	check(not Landmarks.is_landmark("Head"), "bone names are not landmarks")

	# --- the continuation axis: the rest pose's elbow-to-wrist, in the rig frame ---------------
	var ax: Vector3 = uke.continuation_axis("Right")
	var sk: Skeleton3D = uke.skeleton
	var rest_a: Vector3 = sk.get_bone_global_rest(sk.find_bone("RightLowerArm")).origin
	var rest_b: Vector3 = sk.get_bone_global_rest(sk.find_bone("RightHand")).origin
	check(ax.dot(((rest_b - rest_a).normalized())) > 0.999, "continuation_axis is the rest forearm direction")

	print("RESULT %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)


func settle(frames: int) -> void:
	for _i in frames:
		await process_frame