extends Node3D
## Race numbers and a sponsor name on the blank white door boards of the closed-car bodies.
## The boards are found in the body's "LiveryWhite" surface (the faces on the flanks, between
## the axles), so no per-car coordinates are needed. Fictional brands. Label3D, not decals: a
## decal costs a pass over its pixels on the Mobile renderer for every car it lies on.

const NUMBERS := {"touring": "17", "german_touring": "11", "aus_touring": "88", "gt": "63",
		"super_gt": "36", "rally": "7", "rallycross": "43", "rally_raid": "205",
		"hill_climb": "2", "drift": "99"}
const SPONSORS := {"touring": "VELOCIA", "german_touring": "KRAFTWERK", "aus_touring": "SOUTHERN CROSS",
		"gt": "ALTURA", "super_gt": "HIKARI", "rally": "NORDWIND", "rallycross": "VOLTIC",
		"rally_raid": "SIROCCO", "hill_climb": "SUMMIT", "drift": "APEX OIL"}
const FONT := preload("res://assets/ui/fonts/BarlowCondensed-BoldItalic.ttf")

static func add_to(body: Node3D, kit: String) -> void:
	if not NUMBERS.has(kit):
		return
	for side: float in [-1.0, 1.0]:
		var box := _board(body, side)
		if box.size.z < 0.25 or box.size.y < 0.08:
			continue
		var c := box.get_center()
		var x := (box.end.x if side > 0.0 else box.position.x) + side * 0.012
		var h := minf(box.size.y, 0.34)
		_label(body, String(NUMBERS[kit]), Vector3(x, c.y + h * 0.13, c.z), side, h * 0.74, box.size.z * 0.9)
		_label(body, String(SPONSORS[kit]), Vector3(x, c.y - h * 0.34, c.z), side, h * 0.22, box.size.z * 0.9)

## Bounds (body space) of the white faces on one flank.
static func _board(body: Node3D, side: float) -> AABB:
	var out := AABB()
	var first := true
	for node: Node in body.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := Transform3D.IDENTITY
		var up: Node = mi
		while up != null and up != body:
			xf = (up as Node3D).transform * xf
			up = up.get_parent()
		for surf in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(surf)
			var names := String(mi.name) + " " + (mat.resource_name if mat != null else "")
			if not "LiveryWhite" in names:
				continue
			var arrays := mi.mesh.surface_get_arrays(surf)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			for i in verts.size():
				var p := xf * verts[i]
				var n := (xf.basis * norms[i]).normalized()
				# Outward flank faces of the door area only.
				if p.x * side < 0.65 or n.x * side < 0.85 or absf(p.z) > 0.85 or p.y < -0.15 or p.y > 0.75:
					continue
				if first:
					out = AABB(p, Vector3.ZERO)
					first = false
				else:
					out = out.expand(p)
	return out

static func _label(body: Node3D, text: String, at: Vector3, side: float, height: float, width: float) -> void:
	var l := Label3D.new()
	l.name = "LiveryText"
	l.text = text
	l.font = FONT
	l.font_size = 128
	l.outline_size = 0
	var size := FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 128)
	l.pixel_size = minf(height / (128.0 * 0.72), width / maxf(size.x, 1.0))
	l.modulate = Color(0.04, 0.05, 0.08)
	l.shaded = true
	l.double_sided = false
	l.alpha_cut = Label3D.ALPHA_CUT_DISCARD
	l.position = at
	l.rotation.y = side * PI * 0.5
	l.visibility_range_end = 90.0
	body.add_child(l)
