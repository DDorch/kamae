class_name Landmarks
extends RefCounted

## Named points on the body's SURFACE, in the domain's own vocabulary, resolved to world for the
## pose as it stands. GLOSSARY.md names two of them: the centre of the tranchant (the ulnar edge
## of the hand, tegatana) and the top of the forehead — the point a shomen-uchi cut must reach.
##
## Before this module every layer named a position as a bone origin and approximated the surface
## with a figure-frame offset: the contact probe aimed at the Head origin plus [0, 0.1, 0], the
## fall grounding used a skull sphere of its own, the contact solver a third head capsule. Three
## heads, no vocabulary. This module owns the surface model; the callers (probes, expect, and
## later the contact seam) name a landmark instead of inventing an offset. ADR 0002.
##
## A landmark is a pair, never a bare point: {pos, axis}. The axis is defined per landmark — for
## the tranchant the ulnar direction (the glossary's "tranchant vers le bas" predicate reads
## it), for the forehead the outward normal of the skull sphere. Positions are resolved live from
## the pose as it stands; authoring freezes what it targets (the carry rule, ADR 0001).

## The skull and face, which reach past the head's capsule (the crown by 1.5 cm, the face by 4):
## a sphere a little up and forward of the head bone. Owned here; Ukemi (mat grounding) and,
## later, the contact seam read it from here instead of keeping a model of their own.
const SKULL_CENTRE := Vector3(0.0, 0.10, 0.035)
const SKULL_RADIUS := 0.095

## Where on that sphere the forehead top sits, in the head bone's frame: forward and above the
## brow line. The old texts say "haut du crâne", kamae's catalogue says forehead — same point.
const FOREHEAD_DIR := Vector3(0.0, 0.5, 0.866)

## The names a technique script may use. Anything else fails at parse, not mid-build.
const NAMES := ["tranchant_center", "forehead_top"]


static func is_landmark(name: String) -> bool:
	return NAMES.has(name)


## The ulnar edge's midpoint: half-way along the hand, mid-depth, at the ulnar edge of the
## palm box (the mesh-measured box the closing fingers stop at). The axis points away from the
## index finger, i.e. along the little-finger side — the direction the glossary keeps downward.
static func tranchant_center(rig: CharacterRig, side: String) -> Dictionary:
	var pb: Dictionary = rig.palm_box(side)
	if pb.is_empty():
		return {}
	var bt: Transform3D = rig.bone_world_transform(side + "Hand")
	var n: Vector3 = rig.fingers.palm_normal(side).normalized()
	var w: Vector3 = rig.fingers.palm_width(side).normalized()
	var along: float = 0.5 * (float(pb["y_min"]) + float(pb["y_max"]))
	var depth: float = 0.5 * (float(pb["back"]) + float(pb["front"]))
	var across: float = float(pb.get("across_min", -float(pb["half_width"])))
	# The palm's own axes are not orthogonal (palm_width leans ~11° off the bone), so the box's
	# three readings are projections on a skew frame: invert the frame, do not add the parts.
	# Columns of the transpose of Basis(n, w, up): its product with p is (p·n, p·w, p·up).
	var mt := Basis(Vector3(n.x, w.x, 0.0), Vector3(n.y, w.y, 1.0), Vector3(n.z, w.z, 0.0))
	var p: Vector3 = mt.inverse() * Vector3(depth, across, along)
	return {"pos": bt * p, "axis": (bt.basis * (-w)).normalized()}


## Hair thickness above the skull sphere: the eye sees hair, and a cut that lands on the bare
## sphere lands inside the hair. The landmark sits on the hair surface, so the non-penetration
## control keeps the edge above what the viewer sees.
const HAIR_THICKNESS := 0.02

## A point on the hair surface above the brow: the target of a shomen cut. The axis is the
## sphere's outward normal there.
static func forehead_top(rig: CharacterRig) -> Dictionary:
	var bt: Transform3D = rig.bone_world_transform("Head")
	var centre: Vector3 = bt * SKULL_CENTRE
	var dir: Vector3 = (bt.basis * FOREHEAD_DIR).normalized()
	return {"pos": centre + dir * (SKULL_RADIUS + HAIR_THICKNESS), "axis": dir}


## The skull sphere's centre in world, for the callers that need the model and not a point.
static func skull_centre(rig: CharacterRig) -> Vector3:
	return rig.bone_world_transform("Head") * SKULL_CENTRE


## Resolve "<bone>.<landmark>" from a technique script: the landmark must fit the bone it hangs
## on (a tranchant lives on a hand, a forehead top on the head). Empty dictionary = no such
## landmark on that bone; the caller fails the build, never silently falls back.
static func resolve(rig: CharacterRig, bone: String, landmark: String) -> Dictionary:
	match landmark:
		"tranchant_center":
			if bone.ends_with("Hand"):
				return tranchant_center(rig, "Right" if bone.begins_with("Right") else "Left")
		"forehead_top":
			if bone == "Head":
				return forehead_top(rig)
	return {}