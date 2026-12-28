extends RefCounted
# Itens do almoxarifado (prop hunt), montados em codigo.
# Origem de cada item = centro da base no chao; frente = +Z.
# O item de verdade e o disfarce do jogador saem da MESMA funcao (build), entao sao identicos.
#
# INFO[tipo]: nome (texto na tela), size (largura X, altura, fundura Z), r (raio de colisao
# de quem esta disfarcado), n (quantos existem na sala).

const Estilo = preload("res://estilo.gd")

const TYPES := ["mesa", "cadeira", "arquivo", "caixa", "planta", "bebedouro", "impressora", "lixeira", "cone", "papel"]
const INFO := {
	"mesa": {"nome": "MESA", "size": Vector3(1.4, 0.76, 0.7), "r": 0.36, "n": 7},
	"cadeira": {"nome": "CADEIRA", "size": Vector3(0.62, 1.12, 0.62), "r": 0.3, "n": 9},
	"arquivo": {"nome": "ARQUIVO", "size": Vector3(0.5, 1.35, 0.6), "r": 0.27, "n": 10},
	"caixa": {"nome": "CAIXA", "size": Vector3(0.7, 0.6, 0.7), "r": 0.33, "n": 12},
	"planta": {"nome": "PLANTA", "size": Vector3(0.5, 1.3, 0.5), "r": 0.24, "n": 8},
	"bebedouro": {"nome": "BEBEDOURO", "size": Vector3(0.4, 1.3, 0.4), "r": 0.2, "n": 6},
	"impressora": {"nome": "IMPRESSORA", "size": Vector3(0.7, 0.95, 0.6), "r": 0.3, "n": 7},
	"lixeira": {"nome": "LIXEIRA", "size": Vector3(0.42, 0.52, 0.42), "r": 0.2, "n": 9},
	"cone": {"nome": "CONE", "size": Vector3(0.46, 0.72, 0.46), "r": 0.22, "n": 9},
	"papel": {"nome": "PILHA DE PAPEL", "size": Vector3(0.36, 0.45, 0.44), "r": 0.2, "n": 9},
}

static var _mats := {}


static func nome(type: String) -> String:
	var info: Dictionary = INFO[type]
	return str(info["nome"])


static func size(type: String) -> Vector3:
	var info: Dictionary = INFO[type]
	var s: Vector3 = info["size"]
	return s


# Raio usado pra mirar no item (soco, disfarce). Igual pro item real e pro disfarce.
static func pick_r(type: String) -> float:
	var s := size(type)
	return maxf(s.x, s.z) * 0.45


static func col_r(type: String) -> float:
	var info: Dictionary = INFO[type]
	return float(info["r"])


# Materiais compartilhados por cor (os itens nunca sao recoloridos).
static func _mat(col: Color) -> StandardMaterial3D:
	var key := col.to_html()
	if not _mats.has(key):
		_mats[key] = Estilo.toon(col, false)
	return _mats[key]


static func _put(parent: Node3D, mesh: Mesh, pos: Vector3, col: Color, w: float, rot: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(col)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	if w > 0.0:
		Estilo.outline(mi, w)
	return mi


static func _box(parent: Node3D, sz: Vector3, pos: Vector3, col: Color, w: float = Estilo.W_PROP, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = sz
	return _put(parent, mesh, pos, col, w, rot)


static func _cyl(parent: Node3D, r_top: float, r_bottom: float, h: float, pos: Vector3, col: Color, w: float = Estilo.W_PROP, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r_top
	mesh.bottom_radius = r_bottom
	mesh.height = h
	mesh.radial_segments = 14
	mesh.rings = 1
	return _put(parent, mesh, pos, col, w, rot)


static func _sph(parent: Node3D, r: float, pos: Vector3, col: Color, scl: Vector3 = Vector3.ONE, w: float = Estilo.W_PROP) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = r
	mesh.height = r * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	var mi := _put(parent, mesh, pos, col, w, Vector3.ZERO)
	mi.scale = scl
	return mi


# Monta o item dentro de um Node3D novo e devolve.
static func build(type: String) -> Node3D:
	var n := Node3D.new()
	match type:
		"mesa":
			_mesa(n)
		"cadeira":
			_cadeira(n)
		"arquivo":
			_arquivo(n)
		"caixa":
			_caixa(n)
		"planta":
			_planta(n)
		"bebedouro":
			_bebedouro(n)
		"impressora":
			_impressora(n)
		"lixeira":
			_lixeira(n)
		"cone":
			_cone(n)
		_:
			_papel(n)
	return n


static func _mesa(n: Node3D) -> void:
	var wood := Color(0.78, 0.6, 0.38)
	var steel := Color(0.56, 0.59, 0.63)
	var dark := Color(0.2, 0.22, 0.26)
	_box(n, Vector3(1.4, 0.06, 0.7), Vector3(0.0, 0.73, 0.0), wood)
	for s in [-1.0, 1.0]:
		_box(n, Vector3(0.05, 0.7, 0.62), Vector3(s * 0.64, 0.35, 0.0), steel)
	_box(n, Vector3(1.22, 0.36, 0.04), Vector3(0.0, 0.5, -0.27), steel, Estilo.W_CHAR)
	_box(n, Vector3(0.38, 0.5, 0.58), Vector3(0.4, 0.44, 0.0), steel.darkened(0.12), Estilo.W_CHAR)
	for i in 2:
		_box(n, Vector3(0.2, 0.025, 0.02), Vector3(0.4, 0.56 - float(i) * 0.22, 0.3), dark, 0.0)


static func _cadeira(n: Node3D) -> void:
	var dark := Color(0.16, 0.17, 0.2)
	var metal := Color(0.62, 0.64, 0.68)
	var cloth := Color(0.2, 0.42, 0.72)
	for i in 5:
		var a := float(i) * TAU / 5.0 + 0.3
		var dir := Vector3(sin(a), 0.0, cos(a))
		_box(n, Vector3(0.06, 0.04, 0.3), dir * 0.15 + Vector3(0.0, 0.09, 0.0), dark, Estilo.W_CHAR, Vector3(0.0, a, 0.0))
		_sph(n, 0.045, dir * 0.29 + Vector3(0.0, 0.045, 0.0), dark, Vector3.ONE, Estilo.W_CHAR)
	_cyl(n, 0.03, 0.03, 0.36, Vector3(0.0, 0.28, 0.0), metal, Estilo.W_CHAR)
	_box(n, Vector3(0.52, 0.09, 0.5), Vector3(0.0, 0.5, 0.0), cloth)
	_box(n, Vector3(0.07, 0.36, 0.04), Vector3(0.0, 0.64, -0.26), dark, Estilo.W_CHAR)
	_box(n, Vector3(0.48, 0.46, 0.08), Vector3(0.0, 0.88, -0.25), cloth)
	_cyl(n, 0.04, 0.04, 0.48, Vector3(0.0, 1.11 - 0.03, -0.25), cloth, Estilo.W_CHAR, Vector3(0.0, 0.0, PI / 2.0))


static func _arquivo(n: Node3D) -> void:
	var body := Color(0.47, 0.55, 0.5)
	var front := Color(0.58, 0.66, 0.6)
	var dark := Color(0.16, 0.17, 0.2)
	_box(n, Vector3(0.5, 1.35, 0.6), Vector3(0.0, 0.675, 0.0), body)
	for i in 4:
		var y := 0.2 + float(i) * 0.32
		_box(n, Vector3(0.44, 0.28, 0.02), Vector3(0.0, y, 0.305), front, 0.0)
		_box(n, Vector3(0.16, 0.03, 0.03), Vector3(0.0, y + 0.03, 0.325), dark, 0.0)
		_box(n, Vector3(0.1, 0.05, 0.012), Vector3(0.0, y - 0.06, 0.318), Color(0.95, 0.95, 0.92), 0.0)


static func _caixa(n: Node3D) -> void:
	var card := Color(0.74, 0.57, 0.36)
	_box(n, Vector3(0.7, 0.6, 0.7), Vector3(0.0, 0.3, 0.0), card)
	_box(n, Vector3(0.12, 0.012, 0.705), Vector3(0.0, 0.602, 0.0), Color(0.86, 0.74, 0.52), 0.0)
	_box(n, Vector3(0.12, 0.2, 0.012), Vector3(0.0, 0.5, 0.352), Color(0.86, 0.74, 0.52), 0.0)
	_box(n, Vector3(0.26, 0.16, 0.012), Vector3(-0.16, 0.26, 0.352), Color(0.95, 0.95, 0.92), 0.0)
	_box(n, Vector3(0.18, 0.02, 0.014), Vector3(-0.16, 0.28, 0.353), Color(0.2, 0.22, 0.26), 0.0)


static func _planta(n: Node3D) -> void:
	var pot := Color(0.72, 0.38, 0.24)
	var leaf := Color(0.2, 0.58, 0.3)
	_cyl(n, 0.23, 0.16, 0.38, Vector3(0.0, 0.19, 0.0), pot)
	_cyl(n, 0.2, 0.2, 0.02, Vector3(0.0, 0.385, 0.0), Color(0.25, 0.17, 0.12), 0.0)
	_cyl(n, 0.03, 0.04, 0.5, Vector3(0.0, 0.62, 0.0), Color(0.36, 0.26, 0.16), Estilo.W_CHAR)
	_sph(n, 0.2, Vector3(0.0, 1.08, 0.0), leaf, Vector3(1.0, 1.1, 1.0))
	_sph(n, 0.16, Vector3(0.14, 0.88, 0.05), leaf.darkened(0.12), Vector3(1.1, 0.8, 1.0))
	_sph(n, 0.16, Vector3(-0.13, 0.92, -0.06), leaf, Vector3(1.1, 0.8, 1.0))
	_sph(n, 0.14, Vector3(0.02, 0.86, -0.15), leaf.darkened(0.12), Vector3(1.0, 0.8, 1.1))
	_sph(n, 0.13, Vector3(-0.03, 0.9, 0.16), leaf, Vector3(1.0, 0.8, 1.1))


static func _bebedouro(n: Node3D) -> void:
	var white := Color(0.92, 0.93, 0.94)
	_box(n, Vector3(0.38, 0.92, 0.38), Vector3(0.0, 0.46, 0.0), white)
	_box(n, Vector3(0.26, 0.2, 0.03), Vector3(0.0, 0.66, 0.19), Color(0.6, 0.63, 0.68), 0.0)
	_box(n, Vector3(0.05, 0.06, 0.05), Vector3(-0.07, 0.74, 0.21), Color(0.2, 0.45, 0.9), 0.0)
	_box(n, Vector3(0.05, 0.06, 0.05), Vector3(0.07, 0.74, 0.21), Color(0.86, 0.2, 0.16), 0.0)
	_cyl(n, 0.1, 0.16, 0.08, Vector3(0.0, 0.96, 0.0), Color(0.36, 0.62, 0.9), Estilo.W_CHAR)
	_cyl(n, 0.16, 0.16, 0.24, Vector3(0.0, 1.12, 0.0), Color(0.45, 0.7, 0.95))
	_cyl(n, 0.09, 0.16, 0.06, Vector3(0.0, 1.27, 0.0), Color(0.45, 0.7, 0.95), Estilo.W_CHAR)


static func _impressora(n: Node3D) -> void:
	var light := Color(0.84, 0.85, 0.86)
	var mid := Color(0.4, 0.43, 0.48)
	_box(n, Vector3(0.64, 0.56, 0.54), Vector3(0.0, 0.28, 0.0), light)
	_box(n, Vector3(0.5, 0.16, 0.012), Vector3(0.0, 0.16, 0.272), mid, 0.0)
	_box(n, Vector3(0.5, 0.16, 0.012), Vector3(0.0, 0.38, 0.272), mid, 0.0)
	_box(n, Vector3(0.7, 0.3, 0.6), Vector3(0.0, 0.71, 0.0), mid)
	_box(n, Vector3(0.62, 0.07, 0.5), Vector3(0.0, 0.9, -0.02), light, Estilo.W_CHAR)
	_box(n, Vector3(0.3, 0.02, 0.2), Vector3(0.0, 0.7, 0.36), Color(0.96, 0.96, 0.94), Estilo.W_CHAR)
	_box(n, Vector3(0.14, 0.05, 0.012), Vector3(0.22, 0.8, 0.302), Color(0.3, 0.85, 0.45), 0.0)


static func _lixeira(n: Node3D) -> void:
	var bin := Color(0.3, 0.33, 0.38)
	_cyl(n, 0.2, 0.15, 0.46, Vector3(0.0, 0.23, 0.0), bin)
	_cyl(n, 0.21, 0.21, 0.035, Vector3(0.0, 0.46, 0.0), bin.darkened(0.25), Estilo.W_CHAR)
	_sph(n, 0.09, Vector3(0.04, 0.47, 0.02), Color(0.96, 0.96, 0.93), Vector3(1.0, 0.7, 1.0), Estilo.W_CHAR)
	_sph(n, 0.07, Vector3(-0.07, 0.46, -0.04), Color(0.9, 0.9, 0.86), Vector3(1.0, 0.7, 1.0), Estilo.W_CHAR)


static func _cone(n: Node3D) -> void:
	var orange := Color(1.0, 0.45, 0.05)
	_box(n, Vector3(0.46, 0.04, 0.46), Vector3(0.0, 0.02, 0.0), orange.darkened(0.2), Estilo.W_CHAR)
	_cyl(n, 0.03, 0.19, 0.68, Vector3(0.0, 0.38, 0.0), orange)
	_cyl(n, 0.091, 0.121, 0.12, Vector3(0.0, 0.42, 0.0), Color(0.96, 0.96, 0.94), 0.0)


static func _papel(n: Node3D) -> void:
	var cols := [Color(0.96, 0.96, 0.93), Color(0.88, 0.89, 0.86)]
	var offs := [Vector3(0.0, 0.0, 0.0), Vector3(0.012, 0.0, -0.01), Vector3(-0.01, 0.0, 0.008), Vector3(0.006, 0.0, 0.012), Vector3(-0.008, 0.0, -0.006)]
	var rots := [0.0, 0.06, -0.05, 0.03, -0.08]
	for i in 5:
		var off: Vector3 = offs[i]
		var c: Color = cols[i % 2]
		var ry: float = rots[i]
		_box(n, Vector3(0.3, 0.082, 0.4), off + Vector3(0.0, 0.043 + float(i) * 0.086, 0.0), c, Estilo.W_CHAR, Vector3(0.0, ry, 0.0))
	_box(n, Vector3(0.3, 0.008, 0.4), Vector3(0.01, 0.438, 0.0), Color(1.0, 1.0, 1.0), 0.0, Vector3(0.0, 0.3, 0.0))
