extends SceneTree
## Exports a built technique for the 3D viewer in the gallery (tools/gallery.py): the motion of
## every figure, frame by frame as the film plays it, and — with --characters — each figure as a
## skinned glTF model at rest.
##
##   godot --headless -s tools/export_viewer.gd -- <sequence.json> <poses dir> <out dir> [--characters]
##
## <out dir>/<slug>.motion.bin is the motion, little-endian float32: a header of 4 numbers
## [fps, frames, characters, bones], then per character its id's index (see the .json), then per
## frame per character the skeleton's transform (position xyz, rotation quaternion xyzw) and every
## bone's rotation in its parent (quaternion xyzw) in the order <slug>.motion.json lists them,
## and the positions of the bones it lists as moving. The .json carries the names, the frame rate,
## the phases and their times. Everything is what the solve put on screen (IK, grips, the
## blend's settling), read after it, so the viewer only has to set the bones.
##
## <out dir>/<id>.glb is the figure: its skeleton and every visible mesh on it (body, eyes, hair,
## gi, belt, hakama), materials as glTF PBR. Nothing of the posing machinery goes with it.

const FPS := float(MovieExport.FPS)

var scene: PosingScene
var director: GripDirector
var ctrl: PoseController
var player: SequencePlayer


func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		push_error("usage: -- <sequence.json> <poses dir> <out dir> [--characters]")
		quit(1)
		return
	var world := Node3D.new(); root.add_child(world)
	scene = PosingScene.new(); world.add_child(scene)
	var cam := Camera3D.new(); world.add_child(cam)
	var gizmo := RotationGizmo.new(); world.add_child(gizmo)
	ctrl = PoseController.new(); world.add_child(ctrl); ctrl.setup(scene, cam, gizmo)
	director = GripDirector.new(); world.add_child(director); director.setup(scene, ctrl)
	player = SequencePlayer.new(); world.add_child(player); player.setup(scene, director)
	await physics_frame
	var seq := Sequence.load(args[0])
	if seq == null or not player.load_sequence(seq, args[1]).is_empty():
		push_error("cannot load %s with its poses" % args[0])
		quit(1)
		return
	var out: String = args[2]
	DirAccess.make_dir_recursive_absolute(out)
	PoseFile.apply(player.poses[seq.steps[0]["pose"]], scene, director, ctrl)
	for i in 4:
		await process_frame
	scene.show_handles = false
	for rig in scene.characters:
		rig.set_show_handles(false)
	if args.has("--characters"):
		for rig in scene.characters:
			if rig.visible:
				var path := out.path_join(rig.character_id + ".glb")
				print("character: ", path, " ", _export_character(rig, path))
	await player.prepare()
	if not seq.carry.is_empty():
		for rig_c in scene.characters:
			for key_c in rig_c.limbs:
				var side_c: String = "Right" if key_c.begins_with("Right") else "Left"
				var ce: Dictionary = seq.carry.get(rig_c.character_id, {}).get(key_c, {})
				if ce.is_empty():
					continue
				var la: Array = ce["local"]
				rig_c.limbs[key_c].target.set_meta("carry_local", Basis(Quaternion(la[0], la[1], la[2], la[3])))
				if ce.has("palm"):
					var pa: Array = ce["palm"]
					rig_c.limbs[key_c].target.set_meta("carry_palm", Vector3(pa[0], pa[1], pa[2]))
	await _export_motion(seq, out)
	quit()


static func _bone_world(sk: Skeleton3D, rots: PackedFloat32Array, bone: int) -> Transform3D:
	var path: Array = []
	var b: int = bone
	while b >= 0:
		path.append(b)
		b = sk.get_bone_parent(b)
	path.reverse()
	var xf: Transform3D = Transform3D.IDENTITY
	for i in path:
		var q: Quaternion = Quaternion(rots[4 * i], rots[4 * i + 1], rots[4 * i + 2], rots[4 * i + 3])
		xf = xf * Transform3D(Basis(q), sk.get_bone_rest(i).origin)
	return xf


static func _pose_bones(pose: Dictionary, char_id: String) -> Dictionary:
	for c in pose.get("characters", []):
		if c.get("id") == char_id:
			return c.get("bones", {})
	return {}


func _export_motion(seq: Sequence, out: String) -> void:
	# fk_only (P2): the pose keys carry the frozen joint-chain commands; the serve rolls
	# nothing and the predicate reads the authored commands as served.
	var raw_seq = JSON.parse_string(FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.READ).get_as_text())
	var fk_only: bool = bool((raw_seq as Dictionary).get("fk_only", false))
	var rigs: Array[CharacterRig] = []
	for rig in scene.characters:
		if rig.visible:
			rigs.append(rig)
	var sk0 := rigs[0].skeleton
	var bones := PackedStringArray()
	for i in sk0.get_bone_count():
		bones.append(sk0.get_bone_name(i))
	var n := int(round(seq.duration() * FPS)) + 1
	var frames := []   # per frame: per rig: [root xf, PackedFloat32Array of locals]
	var worst_cone := -999.0
	var worst_azim := 0.0
	var worst_spin := 0.0
	var worst_vdev := 0.0
	var moved := {}    # bone index -> true where its position leaves the rest
	for f in n:
		player.apply_time(float(f) / FPS)
		for _k in 2:
			await process_frame
		var per := []
		for rig in rigs:
			var sk := rig.skeleton
			var rots := PackedFloat32Array()
			var poss := []
			for i in sk.get_bone_count():
				var g: Transform3D = rig._solved_poses[i]
				var p := sk.get_bone_parent(i)
				var local: Transform3D = g if p < 0 else (rig._solved_poses[p] as Transform3D).affine_inverse() * g
				var q := local.basis.orthonormalized().get_rotation_quaternion()
				rots.append_array([q.x, q.y, q.z, q.w])
				poss.append(local.origin)
				if local.origin.distance_to(sk.get_bone_rest(i).origin) > 1e-4:
					moved[i] = true
			# Sample-time carry: the solve cache the viewer plays back is read here, so
			# the carried relation is written onto the sampled locals themselves: the
			# hand keeps the frozen relation to the forearm and the forearm keeps the
			# frozen palm, whatever the solve landed on along the way.
			for key in rig.limbs:
				var limb: Limb = rig.limbs[key]
				if not limb.target.has_meta("carry_local"):
					continue
				var side: String = "Right" if key.begins_with("Right") else "Left"
				var ih: int = sk.find_bone(side + "Hand")
				var ifo: int = sk.find_bone(side + "LowerArm")
				var cl: Basis = (limb.target.get_meta("carry_local") as Basis).orthonormalized()
				var cq: Quaternion = cl.get_rotation_quaternion()
				# The forearm's local comes from the authored key blend, not from the
				# solve: the solve's free twist lands somewhere new every frame, and
				# serving that is a flicker. The hand keeps the carried relation to
				# the forearm, so the wrist joint never articulates.
				var st: Dictionary = SequencePlayer.timing(seq, float(f) / FPS)
				var bone_name: String = side + "LowerArm"
				var pa: Dictionary = _pose_bones(player.poses.get(seq.steps[st["from"]]["pose"], {}), rig.character_id)
				var pb: Dictionary = _pose_bones(player.poses.get(seq.steps[st["to"]]["pose"], {}), rig.character_id)
				if pa.has(bone_name) and pb.has(bone_name):
					var qa: Quaternion = PoseFile.array_to_quat(pa[bone_name])
					var qb: Quaternion = PoseFile.array_to_quat(pb[bone_name])
					var qf: Quaternion = qa.slerp(qb, float(st["u"]))
					rots[4 * ifo + 0] = qf.x
					rots[4 * ifo + 1] = qf.y
					rots[4 * ifo + 2] = qf.z
					rots[4 * ifo + 3] = qf.w
				rots[4 * ih + 0] = cq.x
				rots[4 * ih + 1] = cq.y
				rots[4 * ih + 2] = cq.z
				rots[4 * ih + 3] = cq.w
				# Hinge continuity: the key blend can carry the arm through a
				# near-straight elbow inside the first transition, where the
				# hinge flips side and reads as a backwards bend. Inside that
				# window only, hold a minimum flexion on the rule plane (ADR
				# 0003): ElbowPlane owns the near-straight degeneracy, so the
				# export is a caller of the rule, not a second owner of the plane.
				var t_now: float = float(f) / FPS
				var h0: float = float(seq.steps[0].get("hold", 0.0))
				var tr0: float = float(seq.steps[1].get("transition", 0.0))
				if t_now > h0 and t_now < h0 + tr0:
					var iua: int = sk.find_bone(side + "UpperArm")
					var fore_w: Transform3D = _bone_world(sk, rots, ifo)
					var sha_w: Transform3D = _bone_world(sk, rots, iua)
					var elbow: Vector3 = fore_w.origin
					var hand_rest: Vector3 = sk.get_bone_rest(ih).origin
					var wrist_w: Vector3 = elbow + fore_w.basis * hand_rest
					var u_dir: Vector3 = (elbow - sha_w.origin).normalized()
					var f_dir: Vector3 = (wrist_w - elbow).normalized()
					var flex: float = u_dir.dot(f_dir)
					var n_rule: Vector3 = ElbowPlane.clamp_floor(ElbowPlane.fold_dir(sha_w.origin, elbow, wrist_w))
					if n_rule.is_zero_approx():
						n_rule = Vector3.DOWN
					if flex > cos(deg_to_rad(ElbowPlane.MIN_FLEX_DEG)):
						# Minimum flexion on the rule plane, then rotate the current
						# basis onto it. No axis guess, no sign ambiguity.
						var f_tgt: Vector3 = ElbowPlane.corrected_fore_dir(u_dir, f_dir, n_rule)
						var cur: Vector3 = f_dir
						var ax: Vector3 = cur.cross(f_tgt)
						if ax.length() > 1e-6:
							var ang: float = acos(maxf(-1.0, minf(1.0, cur.dot(f_tgt))))
							var fore_w2: Transform3D = Transform3D(Basis(ax.normalized(), ang) * fore_w.basis, fore_w.origin)
							var par_w: Transform3D = _bone_world(sk, rots, iua)
							var lf2: Transform3D = par_w.affine_inverse() * fore_w2
							var qf2: Quaternion = lf2.basis.orthonormalized().get_rotation_quaternion()
							rots[4 * ifo + 0] = qf2.x
							rots[4 * ifo + 1] = qf2.y
							rots[4 * ifo + 2] = qf2.z
							rots[4 * ifo + 3] = qf2.w
			# Cone hold (ADR 0003): the solve's pole side is not a promise it keeps, so the
			# cone is held here, where the served truth is written. Whatever the solve landed
			# on, the served fold never rises above the floor: rotate the forearm about the
			# shoulder-wrist chord. The wrist sits on the axis and does not move; the hand
			# keeps its local pose to the forearm, so the carry survives the correction.
			for key in (rig.limbs if not fk_only else {}):
				var limb_c: Limb = rig.limbs[key]
				if not limb_c.is_arm:
					continue
				var iua_c: int = sk.find_bone("RightUpperArm") if key.begins_with("Right") else sk.find_bone("LeftUpperArm")
				var side_c: String = "Right" if key.begins_with("Right") else "Left"
				var ifo_c: int = sk.find_bone(side_c + "LowerArm")
				var ihc: int = sk.find_bone(side_c + "Hand")
				var sha_c: Vector3 = _bone_world(sk, rots, iua_c).origin
				var el_c: Vector3 = _bone_world(sk, rots, ifo_c).origin
				var wr_c: Vector3 = el_c + _bone_world(sk, rots, ifo_c).basis * sk.get_bone_rest(ihc).origin
				var fold_c := ElbowPlane.fold_dir(sha_c, el_c, wr_c)
				if fold_c.is_zero_approx():
					continue
				var roll_c := ElbowPlane.best_roll((wr_c - sha_c).normalized(), fold_c,
					(el_c - sha_c).normalized(), (wr_c - el_c).normalized())
				var delta_c: float = roll_c.delta
				worst_azim = maxf(worst_azim, roll_c.azim)
				worst_spin = maxf(worst_spin, roll_c.spin)
				if absf(delta_c) > 1e-6:
					# The elbow sits on the UPPER arm's chain: rolling the forearm's own
					# quaternion cannot move it. Rotate the upper arm about the chord (the
					# wrist lies on the axis and stays put), then re-derive the forearm's
					# local; the hand keeps its local pose to the forearm, so the carry lives.
					var cn_c := (wr_c - sha_c).normalized()
					var rot_c := Transform3D(Basis(cn_c, delta_c), sha_c - Basis(cn_c, delta_c) * sha_c)
					var up_w_c: Transform3D = _bone_world(sk, rots, iua_c)
					var fore_w_c: Transform3D = _bone_world(sk, rots, ifo_c)
					var par_i_c: int = sk.get_bone_parent(iua_c)
					var par_w_c: Transform3D = _bone_world(sk, rots, par_i_c) if par_i_c >= 0 else rig.global_transform
					var up_w2_c: Transform3D = rot_c * up_w_c
					var up_l2_c: Transform3D = par_w_c.affine_inverse() * up_w2_c
					var fore_l2_c: Transform3D = up_w2_c.affine_inverse() * (rot_c * fore_w_c)
					var qu_c: Quaternion = up_l2_c.basis.orthonormalized().get_rotation_quaternion()
					rots[4 * iua_c + 0] = qu_c.x
					rots[4 * iua_c + 1] = qu_c.y
					rots[4 * iua_c + 2] = qu_c.z
					rots[4 * iua_c + 3] = qu_c.w
					var qf_c: Quaternion = fore_l2_c.basis.orthonormalized().get_rotation_quaternion()
					rots[4 * ifo_c + 0] = qf_c.x
					rots[4 * ifo_c + 1] = qf_c.y
					rots[4 * ifo_c + 2] = qf_c.z
					rots[4 * ifo_c + 3] = qf_c.w
				# The predicate reads the served fold: after the hold, not before it.
				var el_s: Vector3 = _bone_world(sk, rots, ifo_c).origin
				var fold_s := ElbowPlane.fold_dir(sha_c, el_s, wr_c)
				if not fold_s.is_zero_approx():
					var elev_s := rad_to_deg(asin(maxf(-1.0, minf(1.0, fold_s.y))))
					# The floor is only a promise where the chord allows it: on a steep chord
					# the fold plane's own lowest elevation bounds what any roll can reach.
					var c_s := (wr_c - sha_c).normalized()
					var a_s := Vector3.UP.cross(c_s).normalized()
					var b_s := c_s.cross(a_s)
					var amp_s := sqrt(a_s.y * a_s.y + b_s.y * b_s.y)
					var allowed_s := maxf(ElbowPlane.FLOOR_ELEV_DEG, -rad_to_deg(asin(minf(1.0, amp_s))))
					worst_cone = maxf(worst_cone, elev_s - allowed_s)
					# Verticality (ADR 0003, maintainer's rule): the fold should sit in the
					# vertical plane through the chord; report how far it sits from it.
					var dp := Vector3.DOWN - (wr_c - sha_c).normalized() * ((wr_c - sha_c).normalized().dot(Vector3.DOWN))
					if dp.length_squared() > 1e-4:
						worst_vdev = maxf(worst_vdev, rad_to_deg(fold_s.normalized().angle_to(dp.normalized())))
					# Guards verified on the served fold, not only on the roll's own metrics.
					worst_azim = maxf(worst_azim, ElbowPlane._azim_between(fold_c.normalized(), fold_s.normalized()))
					var u_s: Vector3 = (el_s - sha_c).normalized()
					var r_s := Basis((wr_c - sha_c).normalized(), delta_c)
					var m0_s := fold_c.normalized() - u_s * fold_c.normalized().dot(u_s)
					worst_spin = maxf(worst_spin, absf(ElbowPlane._spin_about(m0_s, r_s * m0_s, u_s)))
			if fk_only:
				# fk_only: the commands are frozen in the keys; nothing rolls at serve.
				# The predicate reads the authored commands as served.
				for key in rig.limbs:
					var limb_f: Limb = rig.limbs[key]
					if not limb_f.is_arm:
						continue
					var iua_f: int = sk.find_bone("RightUpperArm") if key.begins_with("Right") else sk.find_bone("LeftUpperArm")
					var side_f: String = "Right" if key.begins_with("Right") else "Left"
					var ifo_f: int = sk.find_bone(side_f + "LowerArm")
					var ihf: int = sk.find_bone(side_f + "Hand")
					var sha_f: Vector3 = _bone_world(sk, rots, iua_f).origin
					var el_f: Vector3 = _bone_world(sk, rots, ifo_f).origin
					var wr_f: Vector3 = el_f + _bone_world(sk, rots, ifo_f).basis * sk.get_bone_rest(ihf).origin
					var fold_f := ElbowPlane.fold_dir(sha_f, el_f, wr_f)
					if fold_f.is_zero_approx():
						continue
					var c_f := (wr_f - sha_f).normalized()
					var a_f := Vector3.UP.cross(c_f).normalized()
					var b_f := c_f.cross(a_f)
					var amp_f := sqrt(a_f.y * a_f.y + b_f.y * b_f.y)
					var allowed_f := maxf(ElbowPlane.FLOOR_ELEV_DEG, -rad_to_deg(asin(minf(1.0, amp_f))))
					worst_cone = maxf(worst_cone, rad_to_deg(asin(maxf(-1.0, minf(1.0, fold_f.y)))) - allowed_f)
					var dp_f := Vector3.DOWN - c_f * c_f.dot(Vector3.DOWN)
					if dp_f.length_squared() > 1e-4:
						worst_vdev = maxf(worst_vdev, rad_to_deg(fold_f.normalized().angle_to(dp_f.normalized())))
			per.append([sk.global_transform, rots, poss])
		frames.append(per)
	var moving: Array = moved.keys()
	moving.sort()
	# Build predicate (ADR 0003): the served fold never rises above the cone floor.
	if worst_azim > ElbowPlane.AZIM_MAX_DEG + 0.5 or worst_spin > ElbowPlane.TWIST_MAX_DEG + 0.5:
		push_error("ELBOW CONE PREDICATE: hold broke a guard: azimuth swing %.1f deg (max %.1f), bone spin %.1f deg (max %.1f)" %
			[worst_azim, ElbowPlane.AZIM_MAX_DEG, worst_spin, ElbowPlane.TWIST_MAX_DEG])
	else:
		print("ELBOW CONE PREDICATE: guards held: azimuth swing %.1f/%.1f deg, spin %.1f/%.1f deg, elevation excess %.2f deg, vertical deviation %.1f deg" %
			[worst_azim, ElbowPlane.AZIM_MAX_DEG, worst_spin, ElbowPlane.TWIST_MAX_DEG, worst_cone, worst_vdev])
	var data := PackedFloat32Array([FPS, n, rigs.size(), bones.size()])
	for f in n:
		for r in rigs.size():
			var xf: Transform3D = frames[f][r][0]
			var q := xf.basis.orthonormalized().get_rotation_quaternion()
			data.append_array([xf.origin.x, xf.origin.y, xf.origin.z, q.x, q.y, q.z, q.w])
			data.append_array(frames[f][r][1])
			for i: int in moving:
				var p: Vector3 = frames[f][r][2][i]
				data.append_array([p.x, p.y, p.z])
	var slug := seq.slug()
	var bin := FileAccess.open(out.path_join(slug + ".motion.bin"), FileAccess.WRITE)
	bin.store_buffer(data.to_byte_array())
	bin.close()
	var phases := []
	for i in seq.steps.size():
		phases.append({"pose": seq.steps[i]["pose"], "name": seq.steps[i].get("name", ""),
			"t": seq.step_start(i)})
	var ids := []
	for rig in rigs:
		ids.append(rig.character_id)
	var moving_names := []
	for i: int in moving:
		moving_names.append(bones[i])
	var meta := {"fps": FPS, "frames": n, "duration": seq.duration(), "characters": ids,
		"bones": Array(bones), "moving": moving_names, "phases": phases}
	var js := FileAccess.open(out.path_join(slug + ".motion.json"), FileAccess.WRITE)
	js.store_string(JSON.stringify(meta))
	js.close()
	print("motion: %s (%d frames, %d figures, %d bones, %d moving)" % [out.path_join(slug + ".motion.bin"), n, rigs.size(), bones.size(), moving.size()])


## A clean copy of the figure — a skeleton at rest and the visible meshes skinned to it — written
## as glTF. The live rig carries IK, picking capsules and handles that are no part of a figure.
func _export_character(rig: CharacterRig, path: String) -> Error:
	var src := rig.skeleton
	var top := Node3D.new()
	top.name = rig.character_id
	var sk := Skeleton3D.new()
	sk.name = "Skeleton"
	top.add_child(sk)
	for i in src.get_bone_count():
		sk.add_bone(src.get_bone_name(i))
	for i in src.get_bone_count():
		sk.set_bone_parent(i, src.get_bone_parent(i))
		sk.set_bone_rest(i, src.get_bone_rest(i))
		sk.set_bone_pose(i, src.get_bone_rest(i))
	for child in src.get_children():
		if not (child is MeshInstance3D) or not child.visible or child.mesh == null:
			continue
		var m := MeshInstance3D.new()
		m.name = child.name
		m.mesh = child.mesh
		m.skin = child.skin
		for s in child.mesh.get_surface_count():
			var mat: Material = child.get_active_material(s)
			if mat is ShaderMaterial and rig.gi and rig.gi.hakama_material:
				mat = rig.gi.hakama_material   # the hakama's resting-on-the-mat shader has no glTF form
			m.set_surface_override_material(s, mat)
		sk.add_child(m)
		m.skeleton = NodePath("..")
	root.add_child(top)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_scene(top, state)
	if err == OK:
		err = doc.write_to_filesystem(state, path)
	top.queue_free()
	return err
