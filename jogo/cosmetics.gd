extends Node
# Visual do boneco: catalogo de roupas/acessorios, salvar/carregar, aplicar no boneco
# e sincronizar pela rede. Tudo procedural (formas simples), sem arquivos de arte.
#
# O visual ("look") e um dicionario categoria -> id do item, por exemplo:
#   {"shirt": "vermelho", "pants": "jeans", "skin": "media", "chair": "padrao",
#    "hat": "cartola", "face": "bigode", "back": "capa", "torso": "gravata"}
#
# Este script tambem e o no "Cosmetics" (filho do Main), dono dos RPCs do visual.

const Shapes = preload("res://shapes.gd")
const Estilo = preload("res://estilo.gd")
const OUTLINE_MIN_SIZE := 0.07   # acessorio com o maior lado menor que isso (m) fica sem contorno

const SAVE_PATH := "user://visual.json"
const CATS := ["shirt", "pants", "skin", "chair", "hat", "face", "back", "torso"]
const CAT_NAMES := {
	"shirt": "Camisa", "pants": "Calca", "skin": "Pele", "chair": "Cadeira",
	"hat": "Chapeu", "face": "Rosto", "back": "Costas", "torso": "Roupa",
}
const COLOR_CATS := ["shirt", "pants", "skin", "chair"]

# id, nome, cor (so nas categorias de cor). "padrao" = usa a cor do jogador.
const CATALOG := {
	"shirt": [
		["padrao", "Cor do jogador", Color(0, 0, 0, 0)],
		["branca", "Branca", Color(0.95, 0.95, 0.95)],
		["preta", "Preta", Color(0.12, 0.12, 0.14)],
		["vermelha", "Vermelha", Color(0.85, 0.15, 0.15)],
		["azul", "Azul", Color(0.2, 0.4, 0.9)],
		["verde", "Verde", Color(0.2, 0.7, 0.3)],
		["amarela", "Amarela", Color(0.98, 0.85, 0.15)],
		["laranja", "Laranja", Color(0.98, 0.55, 0.1)],
		["roxa", "Roxa", Color(0.6, 0.3, 0.85)],
		["rosa", "Rosa", Color(0.98, 0.5, 0.7)],
		["ciano", "Ciano", Color(0.2, 0.85, 0.9)],
	],
	"pants": [
		["jeans", "Jeans", Color(0.2, 0.25, 0.45)],
		["preta", "Preta", Color(0.1, 0.1, 0.12)],
		["caqui", "Caqui", Color(0.75, 0.65, 0.45)],
		["cinza", "Cinza", Color(0.5, 0.5, 0.55)],
		["branca", "Branca", Color(0.92, 0.92, 0.92)],
		["vermelha", "Vermelha", Color(0.75, 0.15, 0.15)],
		["verde", "Verde militar", Color(0.3, 0.4, 0.22)],
		["marrom", "Marrom", Color(0.4, 0.26, 0.15)],
	],
	"skin": [
		["clara", "Clara", Color(0.95, 0.8, 0.65)],
		["bege", "Bege", Color(0.88, 0.7, 0.52)],
		["media", "Media", Color(0.75, 0.55, 0.38)],
		["morena", "Morena", Color(0.58, 0.4, 0.26)],
		["escura", "Escura", Color(0.38, 0.25, 0.16)],
		["verde", "Alien", Color(0.5, 0.85, 0.45)],
	],
	"chair": [
		["padrao", "Cor do jogador", Color(0, 0, 0, 0)],
		["preta", "Preta", Color(0.14, 0.14, 0.16)],
		["branca", "Branca", Color(0.93, 0.93, 0.93)],
		["vermelha", "Vermelha", Color(0.85, 0.15, 0.15)],
		["azul", "Azul", Color(0.15, 0.35, 0.85)],
		["verde", "Verde", Color(0.15, 0.65, 0.3)],
		["dourada", "Dourada", Color(0.95, 0.75, 0.2)],
		["rosa", "Rosa", Color(0.98, 0.45, 0.7)],
	],
	"hat": [
		["nenhum", "Nenhum"],
		["bone", "Bone"],
		["cartola", "Cartola"],
		["festa", "Chapeu de festa"],
		["capacete", "Capacete"],
		["coroa", "Coroa"],
		["gorro", "Gorro"],
		["palha", "Chapeu de palha"],
		["cone", "Cone de transito"],
	],
	"face": [
		["nenhum", "Nenhum"],
		["oculos_escuros", "Oculos escuros"],
		["oculos_redondos", "Oculos redondos"],
		["bigode", "Bigode"],
		["nariz_palhaco", "Nariz de palhaco"],
		["tapa_olho", "Tapa-olho"],
	],
	"back": [
		["nenhum", "Nenhum"],
		["capa", "Capa"],
		["mochila", "Mochila"],
		["asas", "Asas"],
		["foguete", "Foguete de brinquedo"],
	],
	"torso": [
		["nenhum", "Nenhum"],
		["gravata", "Gravata"],
		["colete", "Colete"],
		["listras", "Listras"],
		["numero", "Numero nas costas"],
		["suspensorio", "Suspensorio"],
	],
}

var m                      # o Main
var looks := {}            # indice do jogador -> look (host e clientes)
var my_look := {}          # o visual salvo nesta maquina


# ================================================================ catalogo

static func default_look() -> Dictionary:
	return {
		"shirt": "padrao", "pants": "jeans", "skin": "clara", "chair": "padrao",
		"hat": "nenhum", "face": "nenhum", "back": "nenhum", "torso": "nenhum",
	}


static func has_item(cat: String, id: String) -> bool:
	if not CATALOG.has(cat):
		return false
	for it in CATALOG[cat]:
		if it[0] == id:
			return true
	return false


static func item_name(cat: String, id: String) -> String:
	for it in CATALOG.get(cat, []):
		if it[0] == id:
			return it[1]
	return id


# Devolve um look valido: o que nao for texto ou nao existir no catalogo vira o padrao.
static func sanitize(v) -> Dictionary:
	var out := default_look()
	if typeof(v) != TYPE_DICTIONARY:
		return out
	for cat in CATS:
		var id = v.get(cat)
		if typeof(id) == TYPE_STRING and has_item(cat, id):
			out[cat] = id
	return out


static func random_look(rng: RandomNumberGenerator = null) -> Dictionary:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var out := {}
	for cat in CATS:
		var items: Array = CATALOG[cat]
		out[cat] = items[rng.randi() % items.size()][0]
	return out


# Cor de uma categoria de cor. base = cor do jogador (pro item "padrao").
static func look_color(look: Dictionary, cat: String, base: Color) -> Color:
	var id: String = look.get(cat, "")
	for it in CATALOG[cat]:
		if it[0] == id:
			var c: Color = it[2]
			if c.a > 0.5:
				return c
			break
	if cat == "shirt":
		return base.lightened(0.35)
	if cat == "chair":
		return base
	var first: Color = CATALOG[cat][0][2]
	return first


# ================================================================ disco

static func load_saved() -> Dictionary:
	if not FileAccess.file_exists(SAVE_PATH):
		return default_look()
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return default_look()
	var text := f.get_as_text()
	f.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		return default_look()
	return sanitize(json.data)


static func save_look(look: Dictionary) -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(sanitize(look), "  "))
	f.close()


# ================================================================ aplicar

# Cor dos pedacos do ragdoll (0 tronco, 1 cabeca, 2/4 bracos, 3/5 pernas).
static func part_color(p, i: int) -> Color:
	var look: Dictionary = p.look if not p.look.is_empty() else default_look()
	if i == 1:
		return look_color(look, "skin", p.color)
	if i == 3 or i == 5:
		return look_color(look, "pants", p.color)
	return look_color(look, "shirt", p.color)


static func _paint(mesh, col: Color) -> void:
	if mesh is MeshInstance3D and mesh.material_override is StandardMaterial3D:
		mesh.material_override.albedo_color = col


# Meio tamanho da malha de um membro (pra achar topo da cabeca, frente do tronco...).
static func _half(mesh, fallback: Vector3) -> Vector3:
	if mesh is MeshInstance3D and mesh.mesh != null:
		return mesh.mesh.get_aabb().size / 2.0
	return fallback


# Aplica o look no boneco sentado: cores nos membros, cor da cadeira e acessorios.
static func apply(p, raw_look) -> void:
	var look := sanitize(raw_look)
	p.look = look
	if p.chair == null:
		return
	var shirt := look_color(look, "shirt", p.color)
	var pants := look_color(look, "pants", p.color)
	var skin := look_color(look, "skin", p.color)
	var chair_col := look_color(look, "chair", p.color)

	# membros: por prefixo do nome, tolerante a chaves novas do modelo
	for key in p.limbs:
		var k: String = key
		var mesh = p.limbs[k]
		if k.begins_with("torso") or k.begins_with("arm") or k.begins_with("shoulder") or k.begins_with("sleeve"):
			_paint(mesh, shirt)
		elif k.begins_with("head") or k.begins_with("hand") or k.begins_with("neck") or k.begins_with("ear") or k.begins_with("nose"):
			_paint(mesh, skin)
		elif k.begins_with("thigh") or k.begins_with("shin") or k.begins_with("leg") or k.begins_with("hip"):
			_paint(mesh, pants)

	# cadeira: as pecas que tinham a cor do jogador (assento, encosto...)
	if not p.has_meta("cos_chair"):
		var parts: Array = []
		for c in p.chair.get_children():
			if c is MeshInstance3D and c.material_override is StandardMaterial3D:
				var have: Color = c.material_override.albedo_color
				if have.is_equal_approx(p.color):
					parts.append(c)
		p.set_meta("cos_chair", parts)
	for c in p.get_meta("cos_chair"):
		if is_instance_valid(c):
			_paint(c, chair_col)

	# acessorios: tira os antigos, monta os novos
	if p.has_meta("cos_nodes"):
		for n in p.get_meta("cos_nodes"):
			if is_instance_valid(n):
				n.get_parent().remove_child(n)
				n.queue_free()
	var nodes: Array = []
	var head = p.limbs.get("head")
	var torso = p.limbs.get("torso")
	var hh := _half(head, Vector3(0.18, 0.18, 0.18))
	var th := _half(torso, Vector3(0.21, 0.3, 0.12))
	if head is Node3D:
		_mount(nodes, p, "head_top", head, Vector3(0.0, hh.y, 0.0), "hat", look["hat"], hh, th)
		_mount(nodes, p, "face", head, Vector3(0.0, 0.0, -hh.z), "face", look["face"], hh, th)
	if torso is Node3D:
		_mount(nodes, p, "back", torso, Vector3(0.0, 0.0, th.z), "back", look["back"], hh, th)
		_mount(nodes, p, "torso_front", torso, Vector3(0.0, 0.0, -th.z), "torso", look["torso"], hh, th)
	p.set_meta("cos_nodes", nodes)


# Cria o no do acessorio no encaixe certo (p.sockets se o modelo tiver, senao no membro).
static func _mount(nodes: Array, p, socket: String, limb: Node3D, offset: Vector3, cat: String, id: String, hh: Vector3, th: Vector3) -> void:
	if id == "nenhum":
		return
	var holder := Node3D.new()
	holder.name = "cos_" + cat
	var sockets = p.get("sockets")
	if typeof(sockets) == TYPE_DICTIONARY and sockets.get(socket) is Node3D:
		sockets[socket].add_child(holder)
	else:
		limb.add_child(holder)
		holder.position = offset
	build_item(holder, cat, id, hh, th, p.index)
	# contorno de desenho nas pecas do acessorio (as miudinhas ficam sem).
	# Roupa do tronco e estampa colada na camisa: contorno em placa colada vira risco
	# solto, entao ali so entra o acabamento sem sombra (largura 0 = sem contorno).
	Estilo.outline_tree(holder, 0.0 if cat == "torso" else Estilo.W_ITEM, OUTLINE_MIN_SIZE, true)
	nodes.append(holder)


static func _cone(parent: Node3D, radius: float, height: float, pos: Vector3, col: Color, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.0
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 16
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Shapes.mat(col)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _dome(parent: Node3D, radius: float, pos: Vector3, col: Color) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius
	mesh.is_hemisphere = true
	mesh.radial_segments = 20
	mesh.rings = 8
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Shapes.mat(col)
	mi.position = pos
	parent.add_child(mi)
	return mi


# Monta as pecas de um item dentro de n. A origem de n e o encaixe:
#   hat   -> topo da cabeca (y pra cima)
#   face  -> frente do rosto (-Z pra frente)
#   back  -> meio das costas (+Z pra tras)
#   torso -> meio do peito (-Z pra frente)
# hh = meio tamanho da cabeca, th = meio tamanho do tronco.
static func build_item(n: Node3D, cat: String, id: String, hh: Vector3, th: Vector3, seed_index: int = 0) -> void:
	var r := hh.x
	match cat + "/" + id:
		# ---------------------------------------------------- chapeus
		"hat/bone":
			var red := Color(0.85, 0.15, 0.15)
			_dome(n, r * 1.06, Vector3(0.0, -r * 0.55, 0.0), red)
			Shapes.box(n, Vector3(r * 1.5, 0.02, r * 1.1), Vector3(0.0, -r * 0.5, -r * 1.3), red, false)
			Shapes.ball(n, 0.025, Vector3(0.0, r * 0.52, 0.0), Color(0.95, 0.95, 0.95), false)
		"hat/cartola":
			var black := Color(0.08, 0.08, 0.1)
			Shapes.cyl(n, r * 1.55, 0.02, Vector3(0.0, -0.02, 0.0), black, false)
			Shapes.cyl(n, r * 0.95, 0.3, Vector3(0.0, 0.14, 0.0), black, false)
			Shapes.cyl(n, r * 0.97, 0.05, Vector3(0.0, 0.03, 0.0), Color(0.8, 0.1, 0.1), false)
		"hat/festa":
			_cone(n, r * 0.7, 0.36, Vector3(0.0, 0.14, 0.0), Color(0.95, 0.3, 0.7))
			Shapes.cyl(n, r * 0.72, 0.03, Vector3(0.0, -0.03, 0.0), Color(0.98, 0.9, 0.2), false)
			Shapes.ball(n, 0.04, Vector3(0.0, 0.33, 0.0), Color(0.98, 0.9, 0.2), false)
		"hat/capacete":
			_dome(n, r * 1.18, Vector3(0.0, -r * 0.7, 0.0), Color(0.95, 0.75, 0.1))
			Shapes.box(n, Vector3(r * 0.25, 0.02, r * 2.3), Vector3(0.0, r * 0.47, 0.0), Color(0.1, 0.1, 0.1), false)
			Shapes.box(n, Vector3(r * 1.9, 0.05, 0.03), Vector3(0.0, -r * 0.55, -r * 1.12), Color(0.2, 0.2, 0.22), false)
		"hat/coroa":
			var gold := Color(0.98, 0.8, 0.15)
			Shapes.cyl(n, r * 0.85, 0.07, Vector3(0.0, 0.0, 0.0), gold, false)
			for i in 6:
				var a := float(i) * TAU / 6.0
				_cone(n, 0.035, 0.1, Vector3(cos(a) * r * 0.78, 0.08, sin(a) * r * 0.78), gold)
			Shapes.ball(n, 0.03, Vector3(0.0, 0.0, -r * 0.86), Color(0.85, 0.1, 0.2), false)
		"hat/gorro":
			var wool := Color(0.2, 0.45, 0.8)
			_dome(n, r * 1.1, Vector3(0.0, -r * 0.55, 0.0), wool)
			Shapes.cyl(n, r * 1.13, 0.07, Vector3(0.0, -r * 0.5, 0.0), Color(0.95, 0.95, 0.95), false)
			Shapes.ball(n, 0.05, Vector3(0.0, r * 0.6, 0.0), Color(0.95, 0.95, 0.95), false)
		"hat/palha":
			var straw := Color(0.9, 0.78, 0.45)
			Shapes.cyl(n, r * 2.1, 0.02, Vector3(0.0, -0.04, 0.0), straw, false)
			_dome(n, r * 0.98, Vector3(0.0, -0.04, 0.0), straw)
			Shapes.cyl(n, r * 0.99, 0.04, Vector3(0.0, -0.01, 0.0), Color(0.55, 0.3, 0.15), false)
		"hat/cone":
			var orange := Color(1.0, 0.45, 0.05)
			Shapes.box(n, Vector3(r * 2.0, 0.03, r * 2.0), Vector3(0.0, -0.03, 0.0), orange, false)
			_cone(n, r * 0.8, 0.45, Vector3(0.0, 0.2, 0.0), orange)
			Shapes.cyl(n, r * 0.5, 0.06, Vector3(0.0, 0.14, 0.0), Color(0.97, 0.97, 0.97), false)
		# ---------------------------------------------------- rosto
		"face/oculos_escuros":
			var dark := Color(0.05, 0.05, 0.07)
			for s in [-1.0, 1.0]:
				var sf: float = s
				Shapes.box(n, Vector3(r * 0.55, r * 0.34, 0.02), Vector3(sf * r * 0.4, r * 0.18, 0.0), dark, false)
			Shapes.box(n, Vector3(r * 0.3, 0.02, 0.015), Vector3(0.0, r * 0.25, 0.0), dark, false)
			Shapes.box(n, Vector3(r * 2.05, 0.02, 0.02), Vector3(0.0, r * 0.25, r * 0.5), dark, false)
		"face/oculos_redondos":
			for s in [-1.0, 1.0]:
				var sf2: float = s
				Shapes.cyl(n, r * 0.3, 0.012, Vector3(sf2 * r * 0.4, r * 0.18, 0.004), Color(0.25, 0.18, 0.1), false, Vector3(PI / 2.0, 0.0, 0.0))
				Shapes.cyl(n, r * 0.23, 0.014, Vector3(sf2 * r * 0.4, r * 0.18, -0.002), Color(0.7, 0.9, 1.0), false, Vector3(PI / 2.0, 0.0, 0.0))
			Shapes.box(n, Vector3(r * 0.25, 0.015, 0.012), Vector3(0.0, r * 0.2, 0.0), Color(0.25, 0.18, 0.1), false)
		"face/bigode":
			var brown := Color(0.3, 0.18, 0.08)
			for s in [-1.0, 1.0]:
				var sf3: float = s
				Shapes.box(n, Vector3(r * 0.5, r * 0.16, 0.03), Vector3(sf3 * r * 0.26, -r * 0.3, 0.0), brown, false, Vector3(0.0, 0.0, -sf3 * 0.35))
		"face/nariz_palhaco":
			Shapes.ball(n, r * 0.3, Vector3(0.0, -r * 0.05, -r * 0.12), Color(0.95, 0.1, 0.1), false)
		"face/tapa_olho":
			var patch := Color(0.05, 0.05, 0.05)
			Shapes.box(n, Vector3(r * 0.5, r * 0.4, 0.02), Vector3(r * 0.4, r * 0.18, 0.0), patch, false)
			Shapes.box(n, Vector3(r * 2.08, 0.02, r * 2.08), Vector3(0.0, r * 0.3, r * 1.0), patch, false)
		# ---------------------------------------------------- costas
		"back/capa":
			Shapes.box(n, Vector3(th.x * 2.0, th.y * 2.4, 0.02), Vector3(0.0, -th.y * 0.35, 0.09), Color(0.8, 0.1, 0.15), false, Vector3(-0.28, 0.0, 0.0))
			Shapes.box(n, Vector3(th.x * 2.1, 0.06, 0.05), Vector3(0.0, th.y * 0.85, 0.02), Color(0.95, 0.8, 0.2), false)
		"back/mochila":
			Shapes.box(n, Vector3(th.x * 1.5, th.y * 1.3, 0.16), Vector3(0.0, 0.0, 0.08), Color(0.15, 0.45, 0.75), false)
			Shapes.box(n, Vector3(th.x * 1.1, th.y * 0.5, 0.05), Vector3(0.0, -th.y * 0.3, 0.18), Color(0.1, 0.3, 0.55), false)
		"back/asas":
			for s in [-1.0, 1.0]:
				var sf4: float = s
				Shapes.box(n, Vector3(0.34, 0.16, 0.02), Vector3(sf4 * 0.2, th.y * 0.35, 0.03), Color(0.97, 0.97, 1.0), false, Vector3(0.0, -sf4 * 0.3, sf4 * 0.55))
				Shapes.box(n, Vector3(0.24, 0.1, 0.02), Vector3(sf4 * 0.17, th.y * 0.05, 0.03), Color(0.9, 0.93, 1.0), false, Vector3(0.0, -sf4 * 0.3, sf4 * 0.25))
		"back/foguete":
			Shapes.cyl(n, 0.07, 0.38, Vector3(0.0, 0.0, 0.1), Color(0.8, 0.8, 0.85), false)
			_cone(n, 0.07, 0.14, Vector3(0.0, 0.26, 0.1), Color(0.85, 0.15, 0.15))
			for s in [-1.0, 1.0]:
				var sf5: float = s
				Shapes.box(n, Vector3(0.1, 0.12, 0.015), Vector3(sf5 * 0.09, -0.15, 0.1), Color(0.85, 0.15, 0.15), false)
			_cone(n, 0.05, 0.12, Vector3(0.0, -0.25, 0.1), Color(1.0, 0.6, 0.1), Vector3(PI, 0.0, 0.0))
		# ---------------------------------------------------- roupa do tronco
		"torso/gravata":
			var tie := Color(0.75, 0.1, 0.15)
			Shapes.box(n, Vector3(0.06, 0.06, 0.02), Vector3(0.0, th.y * 0.8, -0.01), tie, false)
			Shapes.box(n, Vector3(0.07, th.y * 1.2, 0.015), Vector3(0.0, th.y * 0.15, -0.008), tie, false)
		"torso/colete":
			var vest := Color(0.15, 0.15, 0.2)
			for s in [-1.0, 1.0]:
				var sf6: float = s
				Shapes.box(n, Vector3(th.x * 0.75, th.y * 1.9, 0.015), Vector3(sf6 * th.x * 0.6, 0.0, -0.008), vest, false)
			Shapes.box(n, Vector3(th.x * 2.04, th.y * 1.9, 0.015), Vector3(0.0, 0.0, th.z * 2.0 + 0.008), vest, false)
		"torso/listras":
			for i in 3:
				var y := (float(i) - 1.0) * th.y * 0.6
				Shapes.box(n, Vector3(th.x * 2.03, th.y * 0.26, th.z * 2.03), Vector3(0.0, y, th.z), Color(0.97, 0.97, 0.97), false)
		"torso/numero":
			var lbl := Label3D.new()
			lbl.text = str(7 + seed_index * 3)
			lbl.font_size = 96
			lbl.pixel_size = 0.0035
			lbl.outline_size = 16
			lbl.modulate = Color(1.0, 1.0, 1.0)
			lbl.position = Vector3(0.0, th.y * 0.15, th.z * 2.0 + 0.012)
			n.add_child(lbl)
		"torso/suspensorio":
			var strap := Color(0.75, 0.1, 0.1)
			for s in [-1.0, 1.0]:
				var sf7: float = s
				Shapes.box(n, Vector3(0.04, th.y * 2.0, 0.012), Vector3(sf7 * th.x * 0.5, 0.0, -0.006), strap, false)
				Shapes.box(n, Vector3(0.04, th.y * 2.0, 0.012), Vector3(sf7 * th.x * 0.5, 0.0, th.z * 2.0 + 0.006), strap, false)


# ================================================================ no "Cosmetics" (rede)

func setup(main) -> void:
	m = main
	my_look = load_saved()


func reset() -> void:
	looks.clear()


# Chamado pelo Main logo depois de criar cada jogador.
func on_spawn(p) -> void:
	if m == null:
		return
	if m.net_mode == "local":
		# quem usa o mouse/teclado 1 fica com o visual salvo; os outros ganham um sorteado fixo
		if p.device == "kb1" or p.index == 0:
			apply(p, my_look)
		else:
			var rng := RandomNumberGenerator.new()
			rng.seed = 1000 + p.index
			apply(p, random_look(rng))
		return
	var mine: bool = p.peer_id == multiplayer.get_unique_id()
	if m.net_mode == "host":
		if mine:
			looks[p.index] = my_look
		apply(p, looks.get(p.index, default_look()))
		if not mine:
			# quem acabou de entrar recebe o visual de todo mundo que ja esta aqui
			rpc_id(p.peer_id, "net_looks", looks)
	else:
		apply(p, looks.get(p.index, default_look()))
		if mine:
			rpc_id(1, "net_my_look", my_look)


# Depois de fechar o inventario: recarrega do disco e avisa quem precisa.
func refresh_mine() -> void:
	my_look = load_saved()
	if m == null:
		return
	if m.net_mode == "local":
		for p in m.players:
			if p.device == "kb1" or p.index == 0:
				apply(p, my_look)
	elif m.net_mode == "host":
		if m.my_index >= 0 and m.my_index < m.players.size():
			looks[m.my_index] = my_look
			apply(m.players[m.my_index], my_look)
			rpc("net_looks", looks)
	elif m.my_index >= 0:
		rpc_id(1, "net_my_look", my_look)


# Cliente -> host: "este e o meu visual".
@rpc("any_peer", "call_remote", "reliable")
func net_my_look(look) -> void:
	if m == null or m.net_mode != "host":
		return
	var id := multiplayer.get_remote_sender_id()
	for p in m.players:
		if p.peer_id == id and not p.gone:
			var clean := sanitize(look)  # nunca confia no que vem de fora
			looks[p.index] = clean
			apply(p, clean)
			rpc("net_looks", looks)
			return


# Host -> clientes: tabela completa indice -> visual.
@rpc("authority", "call_remote", "reliable")
func net_looks(table) -> void:
	if m == null or m.net_mode != "client" or typeof(table) != TYPE_DICTIONARY:
		return
	for key in table:
		var idx := int(key)
		looks[idx] = sanitize(table[key])
		if idx >= 0 and idx < m.players.size():
			apply(m.players[idx], looks[idx])


# Chapeu e rosto tambem no pedaco da cabeca do ragdoll (host: corpo fisico; cliente: malha).
func _process(_delta: float) -> void:
	if m == null:
		return
	for p in m.players:
		if p.seated or p.gone or p.look.is_empty():
			continue
		var piece = null
		if p.rag_bodies.size() > 1 and is_instance_valid(p.rag_bodies[1]):
			piece = p.rag_bodies[1]
		elif p.rag_visual.size() > 1 and is_instance_valid(p.rag_visual[1]):
			piece = p.rag_visual[1]
		if piece == null or piece.has_meta("cos_done"):
			continue
		piece.set_meta("cos_done", true)
		var hh := Vector3(0.15, 0.15, 0.15)
		var th := Vector3(0.21, 0.3, 0.12)
		for pair in [["hat", Vector3(0.0, hh.y, 0.0)], ["face", Vector3(0.0, 0.0, -hh.z)]]:
			var cat: String = pair[0]
			var id: String = p.look.get(cat, "nenhum")
			if id == "nenhum":
				continue
			var holder := Node3D.new()
			piece.add_child(holder)
			holder.position = pair[1]
			build_item(holder, cat, id, hh, th, p.index)
			Estilo.outline_tree(holder, Estilo.W_ITEM, OUTLINE_MIN_SIZE, true)
