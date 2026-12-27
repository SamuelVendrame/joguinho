extends RefCounted
# Ajudantes para montar formas simples (malha + colisao) direto no codigo.


const Estilo = preload("res://estilo.gd")


# Material de desenho animado (estilo.gd). Um por malha, pra dar pra recolorir depois.
static func mat(col: Color) -> StandardMaterial3D:
	return Estilo.toon(col)


static func box(parent: Node3D, size: Vector3, pos: Vector3, col: Color, collide: bool = true, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var shape: Shape3D = null
	if collide:
		var bs := BoxShape3D.new()
		bs.size = size
		shape = bs
	return _add(parent, mesh, shape, pos, rot, col)


static func cyl(parent: Node3D, radius: float, height: float, pos: Vector3, col: Color, collide: bool = true, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	# menos lados nas pecas pequenas: o contorno esconde as quinas e o jogo fica mais leve
	mesh.radial_segments = 12 if radius < 0.12 else (20 if radius < 0.5 else 32)
	mesh.rings = 1
	var shape: Shape3D = null
	if collide:
		var cs := CylinderShape3D.new()
		cs.radius = radius
		cs.height = height
		shape = cs
	return _add(parent, mesh, shape, pos, rot, col)


static func ball(parent: Node3D, radius: float, pos: Vector3, col: Color, collide: bool = true) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 10 if radius < 0.08 else (16 if radius < 0.3 else 32)
	mesh.rings = mesh.radial_segments / 2
	var shape: Shape3D = null
	if collide:
		var ss := SphereShape3D.new()
		ss.radius = radius
		shape = ss
	return _add(parent, mesh, shape, pos, Vector3.ZERO, col)


static func _add(parent: Node3D, mesh: Mesh, shape: Shape3D, pos: Vector3, rot: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat(col)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	if shape != null:
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = pos
		cs.rotation = rot
		parent.add_child(cs)
	return mi


# ---- Rede: transformacao <-> 7 floats (posicao + quaternion) ----

static func put_xf(out: PackedFloat32Array, xf: Transform3D) -> void:
	var q := xf.basis.get_rotation_quaternion()
	out.append(xf.origin.x)
	out.append(xf.origin.y)
	out.append(xf.origin.z)
	out.append(q.x)
	out.append(q.y)
	out.append(q.z)
	out.append(q.w)


static func get_xf(d: PackedFloat32Array, o: int) -> Transform3D:
	var q := Quaternion(d[o + 3], d[o + 4], d[o + 5], d[o + 6]).normalized()
	return Transform3D(Basis(q), Vector3(d[o], d[o + 1], d[o + 2]))
