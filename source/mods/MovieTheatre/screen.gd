extends Spatial

# A drive-in screen: a big white board on posts. The origin is at the ground (or water) under its middle
# and it faces +Z. Made in code so it needs no model files.

const CLEARANCE = 1.6        # bottom of the board above the water
const BELOW = 9.0            # how far the posts reach down

var width = 12.0
var picture                  # the quad the video goes on
var picture_material
var speaker


func build(p_width, ghost = false):
	width = p_width
	var height = width * 9.0 / 16.0
	var border = width * 0.02
	var mid = CLEARANCE + height / 2.0 + border

	var white = _material(Color(0.96, 0.96, 0.94), ghost)
	white.emission_enabled = true
	white.emission = Color(0.14, 0.14, 0.15)      # still reads as a white screen at night
	var frame = _material(Color(0.55, 0.57, 0.6), ghost)
	var steel = _material(Color(0.28, 0.3, 0.33), ghost)

	# the board and its rim
	_box(Vector3(width + border * 2, height + border * 2, 0.25), Vector3(0, mid, -0.14), white)
	for side in [-1.0, 1.0]:
		_box(Vector3(width + border * 4, border, 0.4), Vector3(0, mid + side * (height / 2.0 + border * 1.5), -0.14), frame)
		_box(Vector3(border, height + border * 2, 0.4), Vector3(side * (width / 2.0 + border * 1.5), mid, -0.14), frame)
	# posts behind, with a brace each and a rail between them
	var post = width * 0.022
	var top = CLEARANCE + height * 0.85
	for x in [-width * 0.4, -width * 0.135, width * 0.135, width * 0.4]:
		_beam(Vector3(x, -BELOW, -0.45), Vector3(x, top, -0.45), post, steel)
		_beam(Vector3(x, -BELOW, -width * 0.22), Vector3(x, top * 0.8, -0.5), post * 0.7, steel)
	_box(Vector3(width * 0.84, post, post), Vector3(0, CLEARANCE * 0.6, -0.45), steel)

	picture = MeshInstance.new()
	var quad = QuadMesh.new()
	quad.size = Vector2(width, height)
	picture.mesh = quad
	picture.translation = Vector3(0, mid, 0.02)
	picture_material = SpatialMaterial.new()
	picture_material.flags_unshaded = true
	picture.material_override = picture_material
	picture.visible = false
	add_child(picture)

	speaker = Spatial.new()
	speaker.translation = Vector3(0, mid, 0.5)
	add_child(speaker)


func show_texture(texture):
	if picture_material.albedo_texture != texture:
		picture_material.albedo_texture = texture
	picture.visible = texture != null


func _material(color, ghost):
	var m = SpatialMaterial.new()
	m.albedo_color = color
	m.roughness = 1.0
	if ghost:
		m.albedo_color.a = 0.45
		m.flags_transparent = true
	return m


func _box(size, at, material):
	var node = MeshInstance.new()
	var mesh = CubeMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.translation = at
	node.material_override = material
	add_child(node)
	return node


# a square beam from one point to another
func _beam(from, to, thick, material):
	var along = to - from
	var node = _box(Vector3(thick, along.length(), thick), Vector3(), material)
	var y = along.normalized()
	var x = y.cross(Vector3(0, 0, 1)).normalized()
	node.transform = Transform(Basis(x, y, x.cross(y)), (from + to) / 2.0)
