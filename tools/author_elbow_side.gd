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
				if not limb.is_arm or key.begins_with("Left") or ch_id != "uke1":
					continue  # the left hand stays at its place; tori receives, untouched
				var sk: Skeleton3D = rig.skeleton
				var iua: int = sk.find_bone("RightUpperArm")
				var ifo: int = sk.find_bone("RightLowerArm")
				var ihc: int = sk.find_bone("RightHand")
				var sha: Vector3 = sk.get_bone_global_pose(iua).origin
				var el: Vector3 = sk.get_bone_global_pose(ifo).origin
				var wr: Vector3 = sk.get_bone_global_pose(ihc).origin
				# Hand world orientation, authored from the maintainer's spec (right hand):
				# garde = edge back, palm inward; rise = edge down, palm inward-horizontal,
				# fingers forward; frappe = edge forward, palm inward. Bone roles measured from
				# the validated serve: palm = +X, ulnar = -Z, fingers = +Y.
				var spec: Basis
				if si == 0:
					spec = Basis(Vector3(-1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, 1))
				elif si == 1:
					spec = Basis(Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0))
				else:
					spec = Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1))
				var hand_w: Transform3D = Transform3D(rig.global_basis * spec, wr)
				var hand_l: Transform3D = sk.get_bone_pose(ihc)
				var fo_w_des := hand_w * hand_l.affine_inverse()
				var dir_f_des: Vector3 = fo_w_des.basis * Vector3.UP
				var fore_len: float = (wr - el).length()
				var el_des: Vector3 = wr - dir_f_des * fore_len
				var upper_len: float = (el - sha).length()
				var dir_u_des: Vector3 = (el_des - sha).normalized()
				var dir_u_old: Vector3 = (el - sha).normalized()
				var stretch: float = (el_des - sha).length() - upper_len
				var c_des := (wr - sha).normalized()
				var dp := Vector3.DOWN - c_des * c_des.dot(Vector3.DOWN)
				var vdev: float = -1.0
				if dp.length_squared() > 1e-4:
					var fold := ElbowPlane.fold_dir(sha, el_des, wr)
					vdev = rad_to_deg(fold.normalized().angle_to(dp.normalized()))
				var rot_u := _from_to(dir_u_old, dir_u_des)
				var up_w_old: Transform3D = sk.get_bone_global_pose(iua)
				var up_w_new: Transform3D = Transform3D(rot_u * up_w_old.basis, sha)
				var pu: int = sk.get_bone_parent(iua)
				var par_w: Transform3D = sk.get_bone_global_pose(pu) if pu >= 0 else sk.global_transform
				_write_into_pose(poses_dir, steps[si]["pose"], ch_id, sk, iua, ifo,
						par_w.affine_inverse() * up_w_new, up_w_new.affine_inverse() * fo_w_des)
				print("authored hand %s %s/%s stretch=%.3f vdev=%.1f" % [steps[si]["pose"], ch_id, key, stretch, vdev])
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
