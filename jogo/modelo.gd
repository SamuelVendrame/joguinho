extends RefCounted
# Modelo do boneco, da cadeira, do extintor e da escopeta, tudo com formas simples.
# So visual: as colisoes da cadeira sao criadas aqui com as MESMAS medidas de antes
# (base cilindrica, assento e encosto), entao a fisica nao muda.
#
# Contrato com o resto do jogo (anim.gd, inventario):
#   p.limbs   -> MeshInstance3D com material_override proprio (da pra trocar albedo_color):
#                torso, head, arm_l/r, thigh_l/r, shin_l/r  (os de sempre)
#                neck, hand_l/r, hips, foot_l/r             (novos)
#                cada um tem meta "slot": "skin", "shirt", "pants" ou "shoes"
#   p.sockets -> Node3D vazios pra pendurar coisas: head_top, face, back, torso_front
#   p.face    -> pecas do rosto usadas por set_face (olhos, pupilas, sobrancelhas, boca)

# ---- Numeros para brincar ----
const HEAD_R := 0.23           # raio da cabeca (cabecao de desenho)
const HEAD_Y := 1.5            # altura do centro da cabeca, sentado
const EYE_R := 0.055           # raio do olho
const EYE_GAP := 0.085         # distancia de cada olho ate o meio do rosto
const EYE_POP := 0.75          # quanto o olho cresce no panico total (fracao)
const BROW_LIFT := 0.05        # quanto a sobrancelha sobe no panico (m)
const MOUTH_OPEN := 3.6        # altura da boca no panico total (vezes a fechada)
const BLINK_EVERY := 3.4       # segundos entre piscadas
const BLINK_TIME := 0.11       # duracao da piscada
const SEG := 14                # lados das formas redondas (menos = mais leve)
const SKIN_DEFAULT := Color(0.95, 0.8, 0.65)
const SHOE := Color(0.16, 0.13, 0.12)
const CHAIR_DARK := Color(0.15, 0.15, 0.18)
const CHAIR_METAL := Color(0.62, 0.63, 0.68)

const Estilo = preload("res://estilo.gd")


# ---------------------------------------------------------------- pecas basicas

# Material de desenho animado (estilo.gd). "_rough" ficou so pra nao quebrar quem chama:
# no estilo toon nao tem brilho, entao a rugosidade nao muda nada.
static func mat(col: Color, _rough: float = 0.8) -> StandardMaterial3D:
	return Estilo.toon(col, false)   # false = sem sombra projetada em cima do boneco/cadeira


# Pecas miudas ou de enfeite: sem contorno (nao aparece e custa desenho).
static func _plain(mi: MeshInstance3D) -> MeshInstance3D:
	return Estilo.no_outline(mi)


static func _put(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	parent.add_child(mi)
	Estilo.outline(mi, Estilo.W_CHAR)   # tudo que sai daqui ja nasce com contorno
	return mi


static func sphere(parent: Node3D, r: float, pos: Vector3, material: Material, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = SEG
	m.rings = SEG / 2
	return _put(parent, m, pos, material, Vector3.ZERO, scl)


static func capsule(parent: Node3D, r: float, h: float, pos: Vector3, material: Material, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = SEG
	m.rings = 4
	return _put(parent, m, pos, material, rot, scl)


static func cyl(parent: Node3D, r_top: float, r_bottom: float, h: float, pos: Vector3, material: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = r_top
	m.bottom_radius = r_bottom
	m.height = h
	m.radial_segments = SEG
	m.rings = 1
	return _put(parent, m, pos, material, rot)


static func box(parent: Node3D, size: Vector3, pos: Vector3, material: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return _put(parent, m, pos, material, rot)


# Malha do tronco: capsula achatada com a deformacao "assada" nos vertices, pra o no
# ficar com escala 1 (o anim.gd e o ragdoll do cliente sobrescrevem a escala/transform
# do no, e os acessorios pendurados nele nao podem sair achatados).
static func torso_mesh() -> Mesh:
	var cap := CapsuleMesh.new()
	cap.radius = 0.2
	cap.height = 0.62
	cap.radial_segments = SEG
	cap.rings = 4
	var scl := Vector3(1.05, 1.0, 0.62)
	var arrays := cap.get_mesh_arrays()
	if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null:
		return cap
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in verts.size():
		verts[i] = verts[i] * scl
		norms[i] = (norms[i] / scl).normalized()
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


static func _limb(p, key: String, node: MeshInstance3D, slot: String) -> MeshInstance3D:
	node.set_meta("slot", slot)
	p.limbs[key] = node
	return node


# ---------------------------------------------------------------- cadeira

# Colisoes identicas as antigas + visual novo. Todas as malhas ficam como filhas
# diretas da cadeira, porque o anim.gd amassa exatamente essas no pouso.
static func build_chair(chair: RigidBody3D, color: Color) -> void:
	var base_shape := CylinderShape3D.new()
	base_shape.radius = 0.45
	base_shape.height = 0.12
	_col(chair, base_shape, Vector3(0.0, 0.06, 0.0))
	var seat_shape := BoxShape3D.new()
	seat_shape.size = Vector3(0.9, 0.14, 0.9)
	_col(chair, seat_shape, Vector3(0.0, 0.55, 0.0))
	var back_shape := BoxShape3D.new()
	back_shape.size = Vector3(0.9, 0.9, 0.12)
	_col(chair, back_shape, Vector3(0.0, 1.05, 0.42))

	var dark := mat(CHAIR_DARK, 0.6)
	var metal := mat(CHAIR_METAL, 0.3)
	var cloth := mat(color, 0.95)
	var cloth_dark := mat(color.darkened(0.25), 0.95)

	# base em estrela com 5 pes e rodinhas
	for i in 5:
		var a := float(i) * TAU / 5.0 + 0.3
		var dir := Vector3(sin(a), 0.0, cos(a))
		box(chair, Vector3(0.07, 0.045, 0.4), dir * 0.21 + Vector3(0.0, 0.1, 0.0), dark, Vector3(0.0, a, 0.0))
		sphere(chair, 0.05, dir * 0.4 + Vector3(0.0, 0.05, 0.0), dark, Vector3(0.8, 1.0, 1.0))
	cyl(chair, 0.07, 0.08, 0.1, Vector3(0.0, 0.12, 0.0), dark)
	# pistao
	cyl(chair, 0.055, 0.055, 0.16, Vector3(0.0, 0.24, 0.0), dark)
	cyl(chair, 0.035, 0.035, 0.3, Vector3(0.0, 0.38, 0.0), metal)
	# assento: almofada reta com a frente arredondada
	box(chair, Vector3(0.66, 0.05, 0.66), Vector3(0.0, 0.5, 0.0), dark)
	box(chair, Vector3(0.8, 0.11, 0.72), Vector3(0.0, 0.58, 0.03), cloth)
	cyl(chair, 0.055, 0.055, 0.8, Vector3(0.0, 0.58, -0.33), cloth, Vector3(0.0, 0.0, PI / 2.0))
	# haste que liga o assento ao encosto
	box(chair, Vector3(0.1, 0.42, 0.05), Vector3(0.0, 0.72, 0.46), dark)
	# encosto: uma peca so, alta, com topo arredondado e faixa no meio
	box(chair, Vector3(0.7, 0.72, 0.1), Vector3(0.0, 1.1, 0.42), cloth)
	cyl(chair, 0.05, 0.05, 0.7, Vector3(0.0, 1.46, 0.42), cloth, Vector3(0.0, 0.0, PI / 2.0))
	_plain(box(chair, Vector3(0.2, 0.74, 0.012), Vector3(0.0, 1.1, 0.366), cloth_dark))
	# apoio de cabeca
	box(chair, Vector3(0.36, 0.16, 0.09), Vector3(0.0, 1.58, 0.42), cloth_dark)
	cyl(chair, 0.045, 0.045, 0.36, Vector3(0.0, 1.66, 0.42), cloth_dark, Vector3(0.0, 0.0, PI / 2.0))


static func _col(body: Node3D, shape: Shape3D, pos: Vector3) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = pos
	body.add_child(cs)


# ---------------------------------------------------------------- boneco sentado

static func build_dummy(p, dummy: Node3D, skin: Color, shirt: Color, pants: Color) -> void:
	# tronco: capsula achatada com ombros
	var torso := _limb(p, "torso", _put(dummy, torso_mesh(), Vector3(0.0, 0.95, 0.1), mat(shirt)), "shirt")
	var shirt_mat: Material = torso.material_override
	sphere(torso, 0.085, Vector3(-0.2, 0.2, 0.0), shirt_mat)
	sphere(torso, 0.085, Vector3(0.2, 0.2, 0.0), shirt_mat)
	var white := mat(Color(0.96, 0.96, 0.96))
	_plain(sphere(torso, 0.022, Vector3(0.0, 0.1, -0.125), white))
	_plain(sphere(torso, 0.022, Vector3(0.0, -0.04, -0.128), white))
	_limb(p, "neck", cyl(torso, 0.06, 0.065, 0.14, Vector3(0.0, 0.34, 0.0), mat(skin)), "skin")
	_limb(p, "hips", capsule(torso, 0.125, 0.42, Vector3(0.0, -0.29, 0.0), mat(pants), Vector3(0.0, 0.0, PI / 2.0)), "pants")

	# cabecao com rosto (o rosto olha pra frente da cadeira, que e -Z)
	var head := _limb(p, "head", sphere(dummy, HEAD_R, Vector3(0.0, HEAD_Y, 0.1), mat(skin)), "skin")
	p.face = build_face(head, HEAD_R, head.material_override)

	for s in [-1.0, 1.0]:
		var sf: float = s
		var side := "l" if sf < 0.0 else "r"
		# pernas: coxa deitada, canela em pe com sapato
		_limb(p, "thigh_" + side, capsule(dummy, 0.085, 0.5, Vector3(0.12 * sf, 0.7, -0.2), mat(pants), Vector3(PI / 2.0, 0.0, 0.0)), "pants")
		var shin := _limb(p, "shin_" + side, capsule(dummy, 0.075, 0.5, Vector3(0.12 * sf, 0.42, -0.45), mat(pants)), "pants")
		_limb(p, "foot_" + side, _shoe(shin, Vector3(0.0, -0.27, -0.06)), "shoes")
		if sf > 0.0:
			p.kick_leg = shin
			p.kick_leg_rest = shin.position
		# bracos com mao
		var arm := _limb(p, "arm_" + side, capsule(dummy, 0.062, 0.45, Vector3(0.28 * sf, 0.95, 0.05), mat(shirt)), "shirt")
		_limb(p, "hand_" + side, sphere(arm, 0.068, Vector3(0.0, -0.26, 0.0), mat(skin), Vector3(1.0, 1.15, 0.85)), "skin")

	# pontos pra pendurar acessorios (vazios)
	p.sockets["head_top"] = _socket(head, Vector3(0.0, HEAD_R, 0.0))
	p.sockets["face"] = _socket(head, Vector3(0.0, 0.02, -HEAD_R))
	p.sockets["back"] = _socket(torso, Vector3(0.0, 0.05, 0.13))
	p.sockets["torso_front"] = _socket(torso, Vector3(0.0, 0.05, -0.13))


static func _socket(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	return n


static func _shoe(parent: Node3D, pos: Vector3) -> MeshInstance3D:
	return sphere(parent, 0.1, pos, mat(SHOE, 0.5), Vector3(0.8, 0.55, 1.45))


# Rosto: filhos da cabeca. Orelhas e nariz usam o MESMO material da cabeca
# (recoloriu a cabeca, recoloriu tudo). Devolve as pecas que set_face mexe.
static func build_face(head: Node3D, r: float, skin_mat: Material) -> Dictionary:
	var white := mat(Color(1.0, 1.0, 1.0), 0.3)
	var black := mat(Color(0.05, 0.05, 0.06), 0.4)
	var k := r / HEAD_R
	var face := {"eyes": [], "pupils": [], "brows": [], "brow_y": 0.0}
	for s in [-1.0, 1.0]:
		var sf: float = s
		var eye := _plain(sphere(head, EYE_R * k, Vector3(EYE_GAP * k * sf, 0.04 * k, -r * 0.86), white, Vector3(1.0, 1.0, 0.6)))
		var pupil := _plain(sphere(eye, EYE_R * k * 0.45, Vector3(0.0, 0.0, -EYE_R * k * 0.82), black, Vector3(1.0, 1.0, 0.5)))
		var brow := _plain(box(head, Vector3(0.095, 0.024, 0.03) * k, Vector3(EYE_GAP * k * sf, 0.125 * k, -r * 0.9), black, Vector3(0.0, 0.0, -0.22 * sf)))
		face["eyes"].append(eye)
		face["pupils"].append(pupil)
		face["brows"].append(brow)
		Estilo.outline(sphere(head, 0.05 * k, Vector3(r * 0.97 * sf, 0.0, 0.01), skin_mat, Vector3(0.5, 1.0, 0.8)), Estilo.W_FINE)
	face["brow_y"] = 0.125 * k
	Estilo.outline(sphere(head, 0.035 * k, Vector3(0.0, -0.02 * k, -r * 1.0), skin_mat), Estilo.W_FINE)
	face["mouth"] = _plain(sphere(head, 0.05 * k, Vector3(0.0, -0.105 * k, -r * 0.88), black, Vector3(1.1, 0.22, 0.4)))
	return face


# Expressao: olho arregala, sobrancelha sobe e boca abre com o panico; pisca de vez em quando.
static func set_face(face: Dictionary, panic: float, t: float) -> void:
	if face.is_empty():
		return
	var x := clampf(panic, 0.0, 1.0)
	var blink := x < 0.45 and fmod(t, BLINK_EVERY) < BLINK_TIME
	var grow := 1.0 + EYE_POP * x
	for eye in face["eyes"]:
		var e: Node3D = eye
		e.scale = Vector3(grow, 0.12 if blink else grow, 0.6)
	for pupil in face["pupils"]:
		var pu: Node3D = pupil
		var shrink := 1.0 - 0.45 * x
		pu.scale = Vector3(shrink, shrink, 0.5)
	var by: float = face["brow_y"]
	for brow in face["brows"]:
		var b: Node3D = brow
		b.position.y = by + BROW_LIFT * x
	var mouth: Node3D = face["mouth"]
	mouth.scale = Vector3(1.1 - 0.35 * x, 0.22 * (1.0 + (MOUTH_OPEN - 1.0) * x), 0.4)


# ---------------------------------------------------------------- extintor e escopeta

# Filhos do no "nozzle": o extintor fica deitado ao longo de +Z, bico na ponta.
static func build_extinguisher(nozzle: Node3D) -> void:
	var lying := Vector3(PI / 2.0, 0.0, 0.0)
	var red := mat(Color(0.85, 0.1, 0.1), 0.35)
	var black := mat(Color(0.08, 0.08, 0.09), 0.5)
	var metal := mat(CHAIR_METAL, 0.3)
	cyl(nozzle, 0.1, 0.1, 0.46, Vector3(0.0, 0.0, 0.5), red, lying)                 # cilindro
	sphere(nozzle, 0.1, Vector3(0.0, 0.0, 0.27), red, Vector3(1.0, 1.0, 0.6))        # fundo arredondado
	sphere(nozzle, 0.1, Vector3(0.0, 0.0, 0.73), red, Vector3(1.0, 1.0, 0.7))        # ombro
	cyl(nozzle, 0.102, 0.102, 0.07, Vector3(0.0, 0.0, 0.52), mat(Color(0.95, 0.85, 0.2)), lying)  # faixa/rotulo
	cyl(nozzle, 0.04, 0.045, 0.1, Vector3(0.0, 0.0, 0.82), metal, lying)             # valvula
	box(nozzle, Vector3(0.03, 0.035, 0.2), Vector3(0.0, 0.075, 0.8), black, Vector3(0.25, 0.0, 0.0))  # gatilho
	_plain(sphere(nozzle, 0.028, Vector3(0.05, 0.05, 0.8), mat(Color(0.95, 0.95, 0.95))))    # manometro
	cyl(nozzle, 0.026, 0.026, 0.14, Vector3(0.0, 0.0, 0.92), black, lying)           # mangueira
	cyl(nozzle, 0.035, 0.075, 0.14, Vector3(0.0, 0.0, 1.04), black, lying)           # difusor (corneta)


# Filhos do no "gun_node": cano apontando pra -Z, coronha pra +Z.
static func build_gun(gun: Node3D) -> void:
	var lying := Vector3(PI / 2.0, 0.0, 0.0)
	var steel := mat(Color(0.12, 0.12, 0.13), 0.35)
	var wood := mat(Color(0.45, 0.27, 0.12), 0.7)
	for s in [-1.0, 1.0]:
		var sf: float = s
		cyl(gun, 0.027, 0.027, 0.72, Vector3(0.03 * sf, 0.01, -0.25), steel, lying)   # cano duplo
	box(gun, Vector3(0.085, 0.08, 0.2), Vector3(0.0, 0.0, 0.2), steel)               # caixa do mecanismo
	box(gun, Vector3(0.08, 0.055, 0.26), Vector3(0.0, -0.035, -0.2), wood)           # telha (onde segura)
	box(gun, Vector3(0.07, 0.12, 0.3), Vector3(0.0, -0.035, 0.44), wood, Vector3(-0.12, 0.0, 0.0))  # coronha
	box(gun, Vector3(0.015, 0.05, 0.07), Vector3(0.0, -0.065, 0.2), steel)           # guarda-mato
	_plain(box(gun, Vector3(0.012, 0.03, 0.012), Vector3(0.0, 0.06, -0.58), steel))          # massa de mira


# ---------------------------------------------------------------- pedacos do ragdoll

# Visual de um pedaco solto do boneco. idx: 0 tronco, 1 cabeca, 2 e 4 bracos, 3 e 5 pernas.
# A raiz devolvida tem material_override proprio com a cor pedida.
static func rag_piece(parent: Node3D, idx: int, col: Color) -> MeshInstance3D:
	var m := mat(col)
	var root: MeshInstance3D
	if idx == 0:
		root = _put(parent, torso_mesh(), Vector3.ZERO, m)
		sphere(root, 0.085, Vector3(-0.2, 0.2, 0.0), m)
		sphere(root, 0.085, Vector3(0.2, 0.2, 0.0), m)
	elif idx == 1:
		root = sphere(parent, 0.2, Vector3.ZERO, m)
		# cara de susto: olho arregalado e boca aberta
		set_face(build_face(root, 0.2, m), 1.0, 1.0)
	elif idx == 2 or idx == 4:
		root = capsule(parent, 0.062, 0.5, Vector3.ZERO, m)
		sphere(root, 0.068, Vector3(0.0, -0.27, 0.0), mat(SKIN_DEFAULT), Vector3(1.0, 1.15, 0.85))
	else:
		root = capsule(parent, 0.08, 0.6, Vector3.ZERO, m)
		_shoe(root, Vector3(0.0, -0.3, -0.05))
	return root
