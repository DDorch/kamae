extends SceneTree
## Author the elbow side in the pose keys (P3): the elbow is COMMANDED into the vertical
## plane through the shoulder-wrist chord (the maintainer's rule: the rise keeps verticality).
## Shoulder and wrist stay put; the two-link chain is placed in closed form on the commanded
## side. No solver invents the motion: the keys carry the authored elbow command.

const SIDE_FUDGE := 1.0


func _from_to(a: Vector3, b: Vector3) -> Basis:
	var av := a.normalized()
	var bv := b.normalized()
	var ax := av.cross(bv)
	if ax.length_squared() < 1e-10:
		return Basis() if av.dot(bv) > 0 else Basis(Vector3.UP, PI)
	return Basis(ax.normalized(), acos(maxf(-1.0, minf(1.0, av.dot(bv)))))


func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var seq_path: String = args[0]
	var poses_dir: String = args[1]
	var sf := FileAccess.open(seq_path, FileAccess.READ)
	var sdoc = JSON.parse_string(sf.get_as_text())
	var steps: Array = sdoc["steps"]
	var key_times := [0.0]
	var t := 0.0
	for i in steps.size():
		t += float(steps[i].get("transition", 0.0)) if i > 0 else 0.0
		key_times.append(t)
		t += float(steps[i].get("hold", 0.0))
	var world := Node3D.new()
	root.add_child(world)
	var scene := PosingScene.new()
	world.add_child(scene)
	var cam := Camera3D.new(); world.add_child(cam)
	var gizmo := RotationGizmo.new(); world.add_child(gizmo)
	var ctrl := PoseController.new()
	world.add_child(ctrl)
	ctrl.setup(scene, cam, gizmo)
	var director := GripDirector.new()
	world.add_child(director)
	director.setup(scene, ctrl)
	var player := SequencePlayer.new()
	world.add_child(player)
	player.setup(scene, director)
	var seq := Sequence.load(seq_path)
	if not player.load_sequence(seq, poses_dir).is_empty():
		push_error("cannot load sequence")
		quit(1)
		return
	for si in steps.size():
		var kt: float = key_times[si]
		player.apply_time(kt)
		await process_frame
		await process_frame
		for rig in scene.characters:
			var ch_id: String = rig.character_id
			for key in rig.limbs:
				var limb = rig.limbs[key]
				if not limb.is_arm:
					continue
				var sk: Skeleton3D = rig.skeleton
				var iua: int = sk.find_bone(("Right" if key.begins_with("Right") else "Left") + "UpperArm")
				var ifo: int = sk.find_bone(("Right" if key.begins_with("Right") else "Left") + "LowerArm")
				var ihc: int = sk.find_bone(("Right" if key.begins_with("Right") else "Left") + "Hand")
				var sha: Vector3 = sk.get_bone_global_pose(iua).origin
				var el: Vector3 = sk.get_bone_global_pose(ifo).origin
				var wr: Vector3 = sk.get_bone_global_pose(ihc).origin
				var chord := wr - sha
				var clen := chord.length()
				if clen < 1e-6:
					continue
				var c := chord / clen
				var dp := Vector3.DOWN - c * c.dot(Vector3.DOWN)
				if dp.length_squared() < 1e-3:
					continue  # hanging chord: the authored azimuth memory keeps the side
				dp = dp.normalized()
				var upper := (el - sha).length()
				var fore := (wr - el).length()
				var mid := (sha + wr) * 0.5
				var tt := (upper * upper - fore * fore + clen * clen) / (2.0 * clen)
				var hh := sqrt(maxf(0.0, upper * upper - tt * tt)) * SIDE_FUDGE
				var el_des := mid + c * tt + dp * hh
				var dir_u_old := (el - sha).normalized()
				var dir_u_new := (el_des - sha).normalized()
				var dir_f_old := (wr - el).normalized()
				var dir_f_new := (wr - el_des).normalized()
				var pu: int = sk.get_bone_parent(iua)
				var par_w: Transform3D = sk.get_bone_global_pose(pu) if pu >= 0 else sk.global_transform
				var rot_u := _from_to(dir_u_old, dir_u_new)
				var up_w_old: Transform3D = sk.get_bone_global_pose(iua)
				var up_w_new: Transform3D = Transform3D(rot_u * up_w_old.basis, sha)
				var up_l_new: Transform3D = par_w.affine_inverse() * up_w_new
				var rot_f := _from_to(dir_f_old, dir_f_new)
				var fo_w_old: Transform3D = sk.get_bone_global_pose(ifo)
				var fo_w_new: Transform3D = Transform3D(rot_f * fo_w_old.basis, el_des)
				# Compensate the twist about the new forearm axis so the validated tranchant
				# (palm and ulnar axes, rigid with the hand local) keeps its world direction:
				# moving the elbow into the vertical plane must not spin the edge away.
				var hand_l: Transform3D = sk.get_bone_pose(ihc)
				var palm_axis := Vector3(0, 0, -1)
				var p_old: Vector3 = fo_w_old.basis * (hand_l.basis * palm_axis)
				var p0: Vector3 = fo_w_new.basis * (hand_l.basis * palm_axis)
				var y_ax := dir_f_new
				var theta := atan2(p0.cross(p_old).dot(y_ax), p0.dot(p_old))
				fo_w_new = Transform3D(Basis(y_ax, theta) * fo_w_new.basis, el_des)
				var fo_l_new: Transform3D = up_w_new.affine_inverse() * fo_w_new
				_write_into_pose(poses_dir, steps[si]["pose"], ch_id, sk, iua, ifo, up_l_new, fo_l_new)
				print("authored elbow %s %s/%s" % [steps[si]["pose"], ch_id, key])
	quit()


func _write_into_pose(poses_dir: String, pose_name: String, ch_id: String, sk: Skeleton3D,
		iua: int, ifo: int, up_l: Transform3D, fo_l: Transform3D) -> void:
	var path := poses_dir + "/" + pose_name + ".json"
	var pf := FileAccess.open(path, FileAccess.READ)
	var doc = JSON.parse_string(pf.get_as_text())
	var side: String = "Right" if sk.find_bone("RightUpperArm") == iua else "Left"
	for ch in doc["characters"]:
		if ch.get("id", "") != ch_id:
			continue
		ch["bones"][side + "UpperArm"] = _quat_list(up_l.basis)
		ch["bones"][side + "LowerArm"] = _quat_list(fo_l.basis)
	var wf := FileAccess.open(path, FileAccess.WRITE)
	wf.store_string(JSON.stringify(doc))


func _quat_list(b: Basis) -> Array:
	var q := b.orthonormalized().get_rotation_quaternion()
	return [q.x, q.y, q.z, q.w]
