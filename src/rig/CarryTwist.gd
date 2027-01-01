class_name CarryTwist
extends SkeletonModifier3D

## Owns the forearm twist a carry-authored strike leaves free.
##
## Position-only IK has no opinion about twist around the limb axis: the chain's forearm
## twist lands wherever the solve leaves it, and the hand -- rigid to the forearm under a
## Lagrangian carry -- rolls with it, out of the cut plane. No per-frame correction inside
## the stack survives either: the next solve re-lands the twist downstream of whoever
## corrected it. Added last in the skeleton's modifier stack, after JointLimits, this
## rolls the forearm about its own axis back to the palm direction the carry froze at
## armement, once per frame, after everything else has had its say. The wrist joint is
## never articulated: the forearm's own rotation drives the hand, as anatomy has it.

var rig: CharacterRig


func _process_modification_with_delta(_delta: float) -> void:
	if rig == null:
		return
	var sk := get_skeleton()
	for key: String in rig.limbs:
		var limb: Limb = rig.limbs[key]
		if not limb.target.has_meta("carry_palm"):
			continue
		var cm: Variant = limb.target.get_meta("carry_palm")
		if not (cm is Vector3):
			continue
		var side: String = "Right" if key.begins_with("Right") else "Left"
		var hb: Transform3D = rig.bone_world_transform(side + "Hand")
		var lb: Transform3D = rig.bone_world_transform(side + "LowerArm")
		var cur: Vector3 = (hb.basis * _rest_palm_axis(sk, side)).normalized()
		var fore: Vector3 = (hb.origin - lb.origin).normalized()
		var ang := atan2(cur.cross(cm as Vector3).dot(fore), cur.dot(cm as Vector3))
		if absf(ang) > deg_to_rad(0.5):
			LimbTurn.set_world_basis(sk, sk.find_bone(side + "LowerArm"),
				Basis(fore, ang) * lb.basis.orthonormalized())


## The rest-palm normal of a hand bone: the same convention the technique script's carry
## freezes with, so the target direction and the measured one speak the same language.
static func _rest_palm_axis(sk: Skeleton3D, side: String) -> Vector3:
	var g := sk.global_transform
	var rest_hand: Vector3 = (g * sk.get_bone_global_rest(sk.find_bone(side + "Hand"))).origin
	var f0: Vector3 = (g * sk.get_bone_global_rest(sk.find_bone(side + "MiddleProximal")).origin - rest_hand).normalized()
	var across: Vector3 = g * sk.get_bone_global_rest(sk.find_bone(side + "IndexProximal")).origin - g * sk.get_bone_global_rest(sk.find_bone(side + "LittleProximal")).origin
	return f0.cross(across).normalized()