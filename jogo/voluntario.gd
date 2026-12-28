extends Node3D
# Voluntario de teste: o boneco a pe (macacao laranja, rosto "olhao"), montado em codigo.
# Frente do modelo = +Z, pes em y = 0. Quem usa chama build(cfg) uma vez e animate() todo quadro.
#
# cfg: skin, hair, wing (Color), hair_style ("curto", "comprido", "coque", "careca"),
#      number (String), mustache, glasses, detail (bool; false = versao leve pra plateia)

const Estilo = preload("res://estilo.gd")
const EmotePoses = preload("res://emote_poses.gd")
const Roupas = preload("res://roupas.gd")

const SUIT := Color(0.949, 0.404, 0.11)
const SEAM := Color(0.812, 0.298, 0.047)
const INK := Color(0.082, 0.09, 0.11)
const HIP_Y := 0.87
const POSE_KEYS := ["pivot_x", "pivot_y", "pivot_z", "body_x", "body_y", "body_z", "head_x",
	"sway", "splay", "leg0_x", "leg1_x", "knee0", "knee1", "arm0_x", "arm1_x", "arm0_z", "arm1_z", "elb0", "elb1",
	"hips_x", "lean_z", "head_y", "head_z",     # cambalhota em volta do quadril, corpo inteiro de lado, cabeca virando/tombando
	"hips_y"]                                   # giro do quadril em pe (samba, pombo)

var pivot: Node3D
var hips: Node3D
var body: Node3D
var head: Node3D
var legs: Array = []
var knees: Array = []
var arms: Array = []
var elbows: Array = []
var eyes: Array = []
var mouth_line: MeshInstance3D
var mouth_open: MeshInstance3D
var detail := true
var guard := false     # lutador: punhos levantados quando esta parado ou andando
var fp := false        # este boneco e visto pelos proprios olhos (camera na cabeca)
# Lutador do duelo (fight = true): os golpes e as pancadas sao curvas no tempo (antecipacao,
# impacto, recuperacao) em vez de alvos fixos. Quem anima preenche estes campos antes de animate().
# Os outros jogos nao ligam `fight` e continuam com as poses de sempre.
var fight := false
var alt := false       # soco: troca a mao que bate
var perfect := true    # parry: ainda na janela perfeita
var strain := 0.0      # guarda: 0 = descansada, 1 = quebrando (treme e cede)
var jolt_t := 9.0      # guarda: tempo desde a ultima pancada segurada
var hit_kind := -1     # pancada: 0 soco, 1 voadora, 6 rebatido (foi aparado), 7 guarda quebrada; -1 generica
var hit_ang := 0.0     # pancada: de onde veio (0 = de frente, PI = por tras, + = pela esquerda do boneco)
var stomp_t := 9.0     # caido: tempo desde que levou pisao
var down_left := 9.0   # caido: quanto falta pra levantar (pra comecar a sentar antes)
var walk_phase := 0.0
var clock := 0.0
var cur := {}
var tgt := {}
var _m := {}


func build(cfg: Dictionary) -> void:
	detail = cfg.get("detail", true)
	var skin_c: Color = cfg.get("skin", Color(0.89, 0.79, 0.68))
	var hair_c: Color = cfg.get("hair", Color(0.11, 0.11, 0.12))
	var wing_c: Color = cfg.get("wing", Color(0.24, 0.55, 0.95))
	_m = {
		"suit": Estilo.toon(SUIT, false), "seam": Estilo.toon(SEAM, false), "skin": Estilo.toon(skin_c, false),
		"hair": Estilo.toon(hair_c, false), "wing": Estilo.toon(wing_c, false), "white": Estilo.toon(Color(0.96, 0.95, 0.93), false),
		"dark": Estilo.toon(Color(0.23, 0.25, 0.31), false), "ink": _flat(INK), "yellow": _flat(Color(0.95, 0.76, 0.11)),
		"paper": _flat(Color(1, 1, 1)),
	}
	pivot = Node3D.new()
	add_child(pivot)
	hips = Node3D.new()
	hips.position.y = HIP_Y
	pivot.add_child(hips)
	for i in 2:
		_build_leg(-1.0 if i == 0 else 1.0)
	body = Node3D.new()
	hips.add_child(body)
	_build_torso(str(cfg.get("number", "0000")))
	_build_head(cfg)
	for i in 2:
		_build_arm(-1.0 if i == 0 else 1.0)
	for k in POSE_KEYS:
		cur[k] = 0.0
		tgt[k] = 0.0
	_rest()
	for k in POSE_KEYS:
		cur[k] = tgt[k]
	_apply()
	Roupas.apply(self, cfg)


# ---------------------------------------------------------------- pecas

func _flat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _mi(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, width: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	if width > 0.0:
		Estilo.outline(mi, width)
	return mi


func _sph(parent: Node3D, r: float, mat: Material, pos: Vector3, scl: Vector3 = Vector3.ONE, width: float = Estilo.W_CHAR) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = r
	mesh.height = r * 2.0
	mesh.radial_segments = 10 if r < 0.06 else 18
	mesh.rings = 5 if r < 0.06 else 9
	var mi := _mi(parent, mesh, mat, pos, width)
	mi.scale = scl
	return mi


func _cyl(parent: Node3D, r_top: float, r_bottom: float, h: float, mat: Material, pos: Vector3, width: float = Estilo.W_CHAR) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r_top
	mesh.bottom_radius = r_bottom
	mesh.height = h
	mesh.radial_segments = 12
	mesh.rings = 1
	return _mi(parent, mesh, mat, pos, width)


func _box(parent: Node3D, size: Vector3, mat: Material, pos: Vector3, width: float = 0.0) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mi(parent, mesh, mat, pos, width)


func _cap(parent: Node3D, r: float, h: float, mat: Material, pos: Vector3, width: float = Estilo.W_FINE) -> MeshInstance3D:
	var mesh := CapsuleMesh.new()
	mesh.radius = r
	mesh.height = maxf(h, r * 2.0)
	mesh.radial_segments = 8
	mesh.rings = 3
	return _mi(parent, mesh, mat, pos, width)


# adesivo de calibragem: disco amarelo com cruz preta
func _sticker(parent: Node3D, pos: Vector3, rot: Vector3, r: float) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation = rot
	parent.add_child(n)
	var disc := _cyl(n, r, r, 0.004, _m["yellow"], Vector3.ZERO, 0.0)
	disc.rotation.x = PI / 2.0
	_box(n, Vector3(r * 2.0, r * 0.3, 0.006), _m["ink"], Vector3.ZERO)
	_box(n, Vector3(r * 0.3, r * 2.0, 0.006), _m["ink"], Vector3.ZERO)


func _number(parent: Node3D, text: String, pos: Vector3, size: Vector2, back: bool) -> void:
	var quad := QuadMesh.new()
	quad.size = size
	var plate := _mi(parent, quad, _m["paper"], pos, 0.0)
	var lbl := Label3D.new()
	lbl.text = text
	lbl.font_size = 64
	lbl.pixel_size = size.y / 90.0
	lbl.modulate = INK
	lbl.outline_size = 0
	lbl.position = Vector3(0.0, 0.0, 0.002)
	plate.add_child(lbl)
	if back:
		plate.rotation.y = PI


func _build_leg(s: float) -> void:
	var p := Node3D.new()
	p.position = Vector3(s * 0.1, 0.0, 0.0)
	hips.add_child(p)
	legs.append(p)
	_cyl(p, 0.094, 0.071, 0.39, _m["suit"], Vector3(0.0, -0.195, 0.0))
	var j := Node3D.new()
	j.position.y = -0.39
	p.add_child(j)
	knees.append(j)
	_sph(j, 0.071, _m["suit"], Vector3.ZERO)
	_cyl(j, 0.071, 0.056, 0.39, _m["suit"], Vector3(0.0, -0.195, 0.0))
	_cyl(j, 0.062, 0.066, 0.045, _m["seam"], Vector3(0.0, -0.376, 0.0))
	_cyl(j, 0.075, 0.071, 0.04, _m["wing"], Vector3(0.0, -0.24, 0.0), 0.0)
	if detail:
		_sph(j, 0.062, _m["seam"], Vector3(0.0, -0.015, 0.045), Vector3(1.0, 1.25, 0.5), 0.0)
		_sticker(j, Vector3(0.0, -0.015, 0.079), Vector3.ZERO, 0.034)
	# tenis de lona
	var sh := Node3D.new()
	sh.position = Vector3(0.0, -0.44, 0.05)
	sh.rotation.y = s * 0.1
	j.add_child(sh)
	_sph(sh, 0.1, _m["white"], Vector3(0.0, -0.012, 0.0), Vector3(0.76, 0.26, 1.5))
	_sph(sh, 0.06, _m["dark"], Vector3(0.0, 0.012, 0.0), Vector3(0.82, 0.68, 2.0))
	_sph(sh, 0.05, _m["white"], Vector3(0.0, 0.006, 0.082), Vector3(0.98, 0.62, 0.9), Estilo.W_FINE)


func _build_torso(number: String) -> void:
	_sph(body, 0.19, _m["suit"], Vector3(0.0, 0.03, 0.0), Vector3(1.0, 0.6, 0.72))
	var cap := CapsuleMesh.new()
	cap.radius = 0.19
	cap.height = 0.62
	cap.radial_segments = 16
	cap.rings = 5
	var torso := _mi(body, cap, _m["suit"], Vector3(0.0, 0.3, 0.0), Estilo.W_CHAR)
	torso.scale = Vector3(1.0, 1.0, 0.7)
	_sph(body, 0.22, _m["suit"], Vector3(0.0, 0.43, 0.0), Vector3(1.0, 0.72, 0.7))
	_sph(body, 0.2, _m["suit"], Vector3(0.0, 0.495, 0.0), Vector3(1.5, 0.43, 0.74))
	var belt := _cyl(body, 0.197, 0.2, 0.035, _m["seam"], Vector3(0.0, 0.15, 0.0), 0.0)
	belt.scale.z = 0.7
	_cyl(body, 0.085, 0.11, 0.05, _m["suit"], Vector3(0.0, 0.585, 0.0))
	_cyl(body, 0.05, 0.055, 0.14, _m["skin"], Vector3(0.0, 0.64, 0.0))
	_number(body, number, Vector3(0.0, 0.38, -0.158), Vector2(0.24, 0.12), true)
	if detail:
		_box(body, Vector3(0.012, 0.34, 0.01), _m["ink"], Vector3(0.0, 0.36, 0.152))
		for s in [-1.0, 1.0]:
			var fl := _box(body, Vector3(0.08, 0.05, 0.014), _m["seam"], Vector3(s * 0.052, 0.545, 0.128))
			fl.rotation.z = -s * 0.5
		_number(body, number, Vector3(-0.1, 0.42, 0.153), Vector2(0.11, 0.055), false)
		_sticker(body, Vector3(0.1, 0.42, 0.155), Vector3.ZERO, 0.038)


func _build_head(cfg: Dictionary) -> void:
	head = Node3D.new()
	head.position.y = 0.87
	body.add_child(head)
	_sph(head, 0.17, _m["skin"], Vector3.ZERO, Vector3(0.95, 1.1, 1.0))
	for s in [-1.0, 1.0]:
		_sph(head, 0.04, _m["skin"], Vector3(s * 0.16, -0.01, 0.0), Vector3(0.5, 1.0, 0.8), Estilo.W_FINE)
	var style: String = cfg.get("hair_style", "curto")
	if style != "careca":
		var hm := SphereMesh.new()
		hm.radius = 0.18
		hm.height = 0.18
		hm.is_hemisphere = true
		hm.radial_segments = 18
		hm.rings = 6
		var hr := _mi(head, hm, _m["hair"], Vector3(0.0, 0.012, -0.004), Estilo.W_CHAR)
		hr.scale = Vector3(0.97, 1.1, 1.02)
		hr.rotation.x = -0.72
	if style == "comprido":
		_sph(head, 0.15, _m["hair"], Vector3(0.0, -0.13, -0.07), Vector3(1.05, 1.3, 0.7))
	if style == "coque":
		_sph(head, 0.075, _m["hair"], Vector3(0.0, 0.23, -0.05))
	# rosto "olhao": dois olhos brancos grandes e colados, boca miuda
	for s in [-1.0, 1.0]:
		var e := Node3D.new()
		e.position = Vector3(s * 0.047, 0.045, 0.146)
		e.scale = Vector3(0.85, 1.2, 0.5)
		head.add_child(e)
		_sph(e, 0.05, _m["paper"], Vector3.ZERO, Vector3.ONE, Estilo.W_FINE)
		_sph(e, 0.016, _m["ink"], Vector3(-s * 0.008, -0.006, 0.037), Vector3.ONE, 0.0)
		eyes.append(e)
	mouth_line = _box(head, Vector3(0.036, 0.01, 0.012), _m["ink"], Vector3(0.0, -0.092, 0.152))
	mouth_open = _sph(head, 0.03, _m["ink"], Vector3(0.0, -0.094, 0.149), Vector3(0.9, 0.65, 0.3), 0.0)
	mouth_open.visible = false
	if cfg.get("mustache", false):
		_sph(head, 0.04, _m["hair"], Vector3(0.0, -0.064, 0.158), Vector3(1.25, 0.38, 0.5), Estilo.W_FINE)
	if cfg.get("glasses", false):
		for s in [-1.0, 1.0]:
			var tm := TorusMesh.new()
			tm.inner_radius = 0.046
			tm.outer_radius = 0.06
			tm.rings = 16
			tm.ring_segments = 6
			var g := _mi(head, tm, _m["ink"], Vector3(s * 0.053, 0.045, 0.176), 0.0)
			g.rotation.x = PI / 2.0


func _build_arm(s: float) -> void:
	var p := Node3D.new()
	p.position = Vector3(s * 0.256, 0.468, 0.0)
	body.add_child(p)
	arms.append(p)
	_sph(p, 0.064, _m["suit"], Vector3.ZERO)
	_cyl(p, 0.064, 0.05, 0.31, _m["suit"], Vector3(0.0, -0.155, 0.0))
	_cyl(p, 0.061, 0.058, 0.035, _m["wing"], Vector3(0.0, -0.155, 0.0), 0.0)
	var j := Node3D.new()
	j.position.y = -0.31
	p.add_child(j)
	elbows.append(j)
	_sph(j, 0.05, _m["suit"], Vector3.ZERO)
	_cyl(j, 0.05, 0.04, 0.31, _m["suit"], Vector3(0.0, -0.155, 0.0))
	_cyl(j, 0.044, 0.047, 0.036, _m["seam"], Vector3(0.0, -0.298, 0.0))
	_cyl(j, 0.03, 0.03, 0.04, _m["skin"], Vector3(0.0, -0.33, 0.0), Estilo.W_FINE)
	if not detail:
		_sph(j, 0.05, _m["skin"], Vector3(0.0, -0.385, 0.0), Vector3(0.6, 1.15, 0.85), Estilo.W_FINE)
		return
	_sticker(p, Vector3(s * 0.066, -0.085, 0.0), Vector3(0.0, s * PI / 2.0, 0.0), 0.032)
	# mao: palma virada pra coxa, quatro dedos e polegar
	var hn := Node3D.new()
	hn.position = Vector3(0.0, -0.385, 0.0)
	j.add_child(hn)
	_sph(hn, 0.042, _m["skin"], Vector3.ZERO, Vector3(0.42, 1.05, 0.95), Estilo.W_FINE)
	var zs := [-0.027, -0.009, 0.009, 0.027]
	var lens := [0.042, 0.054, 0.056, 0.048]
	for i in 4:
		var z: float = zs[i]
		var ln: float = lens[i]
		var f := _cap(hn, 0.0105, ln + 0.021, _m["skin"], Vector3(-s * 0.006, -0.04 - ln * 0.5, z))
		f.rotation.z = -s * 0.2
		f.rotation.x = z * 3.0
	var th := _cap(hn, 0.012, 0.05, _m["skin"], Vector3(0.0, -0.012, 0.042))
	th.rotation.x = -0.85


# ---------------------------------------------------------------- poses

func _rest() -> void:
	for k in POSE_KEYS:
		tgt[k] = 0.0
	tgt["arm0_z"] = -0.13
	tgt["arm1_z"] = 0.13
	tgt["elb0"] = -0.22
	tgt["elb1"] = -0.22


# state: parado, andando, soco, parry, rasteira, atordoado, caido, pulo, torcida, arremesso, triste, danca, aceno
# p: progresso do golpe (0..1). speed: velocidade no chao (m/s), so pro passo.
func animate(delta: float, state: String, p: float = 0.0, speed: float = 0.0) -> void:
	clock += delta
	_rest()
	var shocked := false
	if EmotePoses.has(state):
		EmotePoses.fill(tgt, clock, state)      # emotes que moram em emote_poses.gd (samba, pombo)
	match state:
		"andando":
			walk_phase += delta * (4.0 + speed * 1.5)
			var w := sin(walk_phase)
			tgt["leg0_x"] = w * 0.7
			tgt["leg1_x"] = -w * 0.7
			tgt["knee0"] = maxf(0.0, -w) * 0.9 + 0.1
			tgt["knee1"] = maxf(0.0, w) * 0.9 + 0.1
			tgt["arm0_x"] = -w * 0.6
			tgt["arm1_x"] = w * 0.6
			tgt["elb0"] = -0.6
			tgt["elb1"] = -0.6
			tgt["body_x"] = 0.08
			tgt["pivot_y"] = absf(cos(walk_phase)) * 0.03
		"soco" when fight:
			_pose_punch(p)
		"parry" when fight:
			_pose_guard(p)
		"pisao":
			_pose_stomp(p)
		"atordoado" when fight:
			shocked = true
			_pose_hurt(p)
		"caido" when fight:
			shocked = true
			_pose_down(p)
		"soco":
			# a mao de tras fica na guarda; a da frente arma atras e estica
			tgt["arm0_x"] = -1.0
			tgt["elb0"] = -1.75
			tgt["arm0_z"] = 0.25
			tgt["leg0_x"] = -0.3
			tgt["leg1_x"] = 0.3
			tgt["knee1"] = 0.3
			if p < 0.5:
				tgt["arm1_x"] = 0.5
				tgt["elb1"] = -2.1
				tgt["body_y"] = 0.0 if fp else 0.5
				tgt["body_x"] = -0.05
			else:
				# visto pelos proprios olhos o tronco nao gira (a camera nao gira junto) e o braco
				# sobe e fecha pro meio da tela
				tgt["arm1_x"] = -1.95 if fp else -1.55
				tgt["arm1_z"] = -0.32 if fp else -0.1
				tgt["elb1"] = -0.05
				tgt["body_y"] = 0.0 if fp else -0.45
				tgt["body_x"] = 0.0 if fp else 0.18
		"parry":
			# os dois antebracos cruzados na frente do rosto; p = 0 na janela boa, 1 quando ja passou
			var drop := clampf(p, 0.0, 1.0)
			tgt["arm0_x"] = -1.5 + drop * 0.45
			tgt["arm1_x"] = -1.5 + drop * 0.45
			tgt["elb0"] = -1.5 - drop * 0.25
			tgt["elb1"] = -1.5 - drop * 0.25
			tgt["arm0_z"] = 0.6 - drop * 0.25
			tgt["arm1_z"] = -0.6 + drop * 0.25
			tgt["leg0_x"] = -0.3
			tgt["leg1_x"] = 0.2
			tgt["knee0"] = 0.35
			tgt["knee1"] = 0.45
			tgt["body_x"] = 0.12 - drop * 0.1
			tgt["head_x"] = 0.15
			tgt["pivot_y"] = -0.05
		"rasteira":
			# deslize de beisebol: corpo deitado pra tras quase no chao, uma perna esticada na frente,
			# a outra dobrada por baixo, uma mao arrastando atras e a outra no ar. p = tempo deslizando.
			var settle := 1.0 if p <= 0.0 else clampf(p * 6.0, 0.0, 1.0)      # sem tempo informado: ja no chao
			var rattle := sin(clock * 31.0) * 0.012
			tgt["pivot_x"] = -1.25 * settle
			tgt["pivot_z"] = 0.5 * settle
			tgt["pivot_y"] = -0.15 * settle + rattle
			tgt["body_x"] = 0.5
			tgt["head_x"] = 0.45
			tgt["leg1_x"] = -0.2
			tgt["knee1"] = 0.05
			tgt["leg0_x"] = -0.95
			tgt["knee0"] = 1.9
			tgt["splay"] = 0.1
			tgt["arm0_x"] = 1.0
			tgt["arm0_z"] = -0.45
			tgt["elb0"] = -0.25
			tgt["arm1_x"] = -0.7
			tgt["arm1_z"] = 0.75
			tgt["elb1"] = -0.9
		"voadora":
			# pe na frente, a outra perna recolhida, corpo inclinado pra tras, bracos abertos pra tras
			tgt["pivot_x"] = -0.55
			tgt["pivot_y"] = 0.12
			tgt["body_x"] = 0.25
			tgt["head_x"] = 0.3
			tgt["leg1_x"] = -1.5
			tgt["knee1"] = 0.05
			tgt["leg0_x"] = -0.75
			tgt["knee0"] = 1.9
			tgt["arm0_x"] = 0.7
			tgt["arm1_x"] = 0.5
			tgt["arm0_z"] = -0.8
			tgt["arm1_z"] = 0.8
			tgt["elb0"] = -0.5
			tgt["elb1"] = -0.5
		"pouso":
			# aterrissou: agachado fundo, uma mao no chao
			tgt["pivot_y"] = -0.3
			tgt["leg0_x"] = -1.0
			tgt["leg1_x"] = -0.55
			tgt["knee0"] = 1.9
			tgt["knee1"] = 1.5
			tgt["body_x"] = 0.45
			tgt["head_x"] = -0.3
			tgt["arm0_x"] = -0.5
			tgt["elb0"] = -0.2
			tgt["arm1_z"] = 0.6
		"atordoado":
			shocked = true
			if p < 0.14 and p >= 0.0001:
				# o tranco da pancada: tronco e cabeca vao pra tras de uma vez, bracos abrem
				tgt["body_x"] = -0.6
				tgt["head_x"] = -0.55
				tgt["arm0_x"] = -0.9
				tgt["arm1_x"] = -0.9
				tgt["arm0_z"] = -1.1
				tgt["arm1_z"] = 1.1
				tgt["leg0_x"] = -0.35
				tgt["knee1"] = 0.4
			else:
				tgt["body_x"] = -0.22 + sin(clock * 9.0) * 0.07
				tgt["body_z"] = sin(clock * 7.0) * 0.14
				tgt["head_x"] = -0.2 + sin(clock * 11.0) * 0.1
				tgt["arm0_z"] = -0.7
				tgt["arm1_z"] = 0.7
				tgt["elb0"] = -0.5
				tgt["elb1"] = -0.5
				tgt["knee0"] = 0.3
				tgt["knee1"] = 0.3
				tgt["leg0_x"] = -0.15
				tgt["leg1_x"] = -0.15
		"caido":
			shocked = true
			tgt["pivot_x"] = -PI / 2.0
			tgt["pivot_y"] = 0.17
			tgt["arm0_z"] = -1.3
			tgt["arm1_z"] = 1.3
			tgt["leg0_x"] = -0.2
			tgt["leg1_x"] = 0.15
		"pulo":
			tgt["leg0_x"] = -0.6
			tgt["leg1_x"] = -0.6
			tgt["knee0"] = 1.1
			tgt["knee1"] = 1.1
			tgt["arm0_z"] = -0.9
			tgt["arm1_z"] = 0.9
		"torcida":
			var w2 := sin(clock * 8.0)
			tgt["arm0_z"] = -2.5 + w2 * 0.3
			tgt["arm1_z"] = 2.5 + w2 * 0.3
			tgt["elb0"] = -0.5
			tgt["elb1"] = -0.5
			tgt["pivot_y"] = absf(w2) * 0.06
		"arremesso":
			tgt["arm1_x"] = -2.7 + p * 1.6
			tgt["elb1"] = -0.6
			tgt["body_x"] = p * 0.2
		"triste":
			tgt["head_x"] = 0.5
			tgt["body_x"] = 0.22
		"danca":
			# requebra (estudado quadro a quadro): o quadril faz um circulo - vai pra frente, pro lado,
			# volta, pro outro lado - com um estalo na ida. O tronco quase nao sai do lugar, os bracos
			# ficam soltos pra baixo chacoalhando de leve, a cabeca balanca pouco. Ciclo de ~0,7 s.
			var beat := clock * 9.0
			var raw := sin(beat)
			var th := signf(raw) * pow(absf(raw), 0.65)         # frente / tras
			var sd := cos(beat)                                 # lado
			var jig := sin(beat * 2.0 + 0.7)                    # chacoalho dos bracos e do quique
			var bend := 0.5 - th * 0.14
			tgt["pivot_z"] = th * 0.12
			tgt["sway"] = sd * 0.06
			tgt["pivot_y"] = -0.05 + jig * 0.012
			tgt["splay"] = 0.12
			tgt["leg0_x"] = -bend * 0.5 + th * 0.16
			tgt["leg1_x"] = -bend * 0.5 + th * 0.16
			tgt["knee0"] = bend
			tgt["knee1"] = bend
			tgt["body_x"] = -th * 0.2 - 0.03
			tgt["body_z"] = -sd * 0.13
			tgt["body_y"] = sd * 0.06
			tgt["head_x"] = th * 0.14
			tgt["arm0_x"] = th * 0.2 + 0.03 + jig * 0.07
			tgt["arm1_x"] = th * 0.2 + 0.03 - jig * 0.07
			tgt["arm0_z"] = -0.14 - maxf(0.0, jig) * 0.12 + sd * 0.08
			tgt["arm1_z"] = 0.14 + maxf(0.0, -jig) * 0.12 + sd * 0.08
			tgt["elb0"] = -0.16 - maxf(0.0, jig) * 0.14
			tgt["elb1"] = -0.16 - maxf(0.0, -jig) * 0.14
		"aceno":
			tgt["arm1_z"] = 2.5 + sin(clock * 11.0) * 0.32
			tgt["elb1"] = -0.45
			tgt["body_z"] = -0.06
	if guard and (state == "parado" or state == "andando" or state == "pulo"):
		# guarda de luta: punhos na altura do queixo, balancando de leve
		var sway := sin(clock * 2.6) * 0.05
		var step_sway := sin(walk_phase) * 0.12 if state == "andando" else 0.0
		tgt["arm0_x"] = -1.0 + sway + step_sway
		tgt["arm1_x"] = -0.95 - sway - step_sway
		tgt["elb0"] = -1.75
		tgt["elb1"] = -1.8
		tgt["arm0_z"] = 0.25
		tgt["arm1_z"] = -0.25
		if state == "parado":
			tgt["leg0_x"] = -0.18
			tgt["leg1_x"] = 0.18
			tgt["knee0"] = 0.2
			tgt["knee1"] = 0.25
			tgt["pivot_y"] = -0.02 + sin(clock * 2.6) * 0.008
	var quick: bool = state == "soco" or state == "parry" or state == "voadora" or state == "pisao" or (state == "atordoado" and p < (0.5 if fight else 0.14)) or (fight and state == "caido" and (p < 0.4 or stomp_t < 0.3))
	var k := clampf(delta * (28.0 if quick else 18.0), 0.0, 1.0)
	var hx: float = cur["hips_x"]
	for key in POSE_KEYS:
		cur[key] = lerpf(cur[key], tgt[key], k)
	# a cambalhota da volta inteira: vai pelo caminho curto e nao desenrola ao voltar pro zero
	cur["hips_x"] = wrapf(hx + wrapf(tgt["hips_x"] - hx, -PI, PI) * k, -PI, PI)
	_apply()
	# rosto: pisca, e abre a boca quando leva pancada
	var blink := 0.1 if fmod(clock, 3.7) < 0.12 else 1.0
	var big := 1.2 if shocked else 1.0
	for e in eyes:
		e.scale = Vector3(0.85 * big, 1.2 * big * blink, 0.5)
	mouth_open.visible = shocked
	mouth_line.visible = not shocked


# ---------------------------------------------------------------- poses de luta (fight = true)

func _ease(x: float) -> float:
	var c := clampf(x, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)


# Guarda de luta nos dois bracos (o ponto de partida dos golpes).
func _fists_up() -> void:
	tgt["arm0_x"] = -1.0
	tgt["arm1_x"] = -0.95
	tgt["elb0"] = -1.75
	tgt["elb1"] = -1.8
	tgt["arm0_z"] = 0.25
	tgt["arm1_z"] = -0.25


# Soco: p = 0..1 no tempo todo do golpe. Arma (tronco gira pra tras, peso na perna de tras),
# estica (tronco gira por cima, passo a frente, passa um pouco do ponto) e recolhe pra guarda.
# `alt` troca a mao, entao dois socos seguidos saem direita/esquerda.
func _pose_punch(p: float) -> void:
	var h := "0" if alt else "1"            # braco que bate
	var sg := -1.0 if alt else 1.0          # espelha o que e de lado
	_fists_up()
	tgt["leg" + h + "_x"] = 0.3
	tgt["leg" + ("1" if alt else "0") + "_x"] = -0.3
	tgt["knee" + h] = 0.3
	if p < 0.44:
		# armando: e o aviso pra quem vai aparar, entao e bem legivel
		var u := _ease(p / 0.3)
		tgt["arm" + h + "_x"] = lerpf(-0.95, 0.55, u)
		tgt["elb" + h] = -2.1
		tgt["arm" + h + "_z"] = sg * 0.15
		tgt["body_y"] = sg * 0.6 * u
		tgt["head_y"] = -sg * 0.45 * u       # o olho fica no alvo enquanto o ombro vai pra tras
		tgt["body_x"] = -0.08 * u
		tgt["pivot_y"] = -0.05 * u
		tgt["pivot_z"] = -0.04 * u
		tgt["knee0"] = 0.3
		tgt["knee1"] = 0.3
	elif p < 0.74:
		# estica: nos primeiros instantes passa do ponto (o ombro vai junto), depois assenta
		var over := 1.0 - _ease((p - 0.44) / 0.14)
		tgt["arm" + h + "_x"] = -1.55 - 0.1 * over
		tgt["elb" + h] = -0.05
		tgt["arm" + h + "_z"] = -sg * 0.12
		tgt["body_y"] = -sg * (0.5 + 0.2 * over)
		tgt["head_y"] = sg * 0.35
		tgt["body_x"] = 0.2 + 0.08 * over
		tgt["pivot_z"] = 0.1 + 0.05 * over
		tgt["pivot_y"] = -0.04
		tgt["leg" + ("1" if alt else "0") + "_x"] = -0.55
		tgt["knee" + ("1" if alt else "0")] = 0.45
		tgt["leg" + h + "_x"] = 0.45
		tgt["knee" + h] = 0.2
		# a outra mao fecha no queixo
		tgt["elb" + ("1" if alt else "0")] = -2.05
	else:
		# recolhe: o braco volta dobrando, o tronco desvira
		var r := _ease((p - 0.74) / 0.26)
		tgt["arm" + h + "_x"] = lerpf(-1.4, -0.95, r)
		tgt["elb" + h] = lerpf(-0.9, -1.8, r)
		tgt["body_y"] = -sg * 0.3 * (1.0 - r)
		tgt["body_x"] = 0.12 * (1.0 - r)
		tgt["pivot_z"] = 0.06 * (1.0 - r)


# Defesa: p = segundos desde que levantou. Na janela perfeita os antebracos cruzam alto na frente
# do rosto (sobem passando do ponto); segurando, vira guarda fechada: mais baixa, encolhida,
# respirando. `strain` faz os bracos tremerem e cederem perto de quebrar; `jolt_t` e o tranco
# de cada pancada segurada.
func _pose_guard(p: float) -> void:
	tgt["leg0_x"] = -0.3
	tgt["leg1_x"] = 0.2
	tgt["knee0"] = 0.35
	tgt["knee1"] = 0.45
	tgt["head_x"] = 0.15
	if perfect:
		var up := 1.0 - _ease(p / 0.1)      # sobe forte e assenta
		tgt["arm0_x"] = -1.5 - 0.3 * up
		tgt["arm1_x"] = -1.5 - 0.3 * up
		tgt["elb0"] = -1.5
		tgt["elb1"] = -1.5
		tgt["arm0_z"] = 0.6
		tgt["arm1_z"] = -0.6
		tgt["body_x"] = 0.12
		tgt["pivot_y"] = -0.05 + 0.04 * up
	else:
		var breath := sin(clock * 3.2) * 0.02
		var tr := strain * strain
		var shake := sin(clock * 43.0) * 0.07 * tr
		tgt["arm0_x"] = -1.2 + breath + shake + 0.3 * tr
		tgt["arm1_x"] = -1.2 + breath - shake + 0.3 * tr
		tgt["elb0"] = -1.95
		tgt["elb1"] = -1.95
		tgt["arm0_z"] = 0.38
		tgt["arm1_z"] = -0.38
		tgt["body_x"] = 0.22 + 0.1 * tr
		tgt["body_z"] = sin(clock * 37.0) * 0.035 * tr
		tgt["head_x"] = 0.25
		tgt["pivot_y"] = -0.07 - 0.04 * tr
		tgt["knee0"] = 0.55 + 0.15 * tr
		tgt["knee1"] = 0.65 + 0.15 * tr
		tgt["leg0_x"] = -0.42
		tgt["leg1_x"] = 0.22
	if jolt_t < 0.4:
		# pancada na guarda: o corpo todo recua e volta
		var j := exp(-jolt_t * 11.0) * cos(jolt_t * 16.0)
		tgt["body_x"] -= 0.38 * j
		tgt["head_x"] -= 0.25 * j
		tgt["pivot_z"] = -0.12 * j
		tgt["arm0_x"] += 0.3 * j
		tgt["arm1_x"] += 0.3 * j
		tgt["elb0"] -= 0.25 * j
		tgt["elb1"] -= 0.25 * j
		tgt["pivot_y"] -= 0.04 * j


# Pisao em quem esta no chao: p = 0..1. Levanta o joelho bem alto com os bracos abrindo pra
# equilibrar (antecipacao), desce o pe com o corpo todo (impacto), volta.
func _pose_stomp(p: float) -> void:
	tgt["head_x"] = 0.5
	if p < 0.42:
		var u := _ease(p / 0.34)
		tgt["leg1_x"] = -1.55 * u
		tgt["knee1"] = 1.95 * u
		tgt["knee0"] = 0.12
		tgt["body_x"] = -0.22 * u
		tgt["pivot_y"] = 0.05 * u
		tgt["arm0_x"] = 0.35 * u
		tgt["arm1_x"] = 0.35 * u
		tgt["arm0_z"] = -1.2 * u
		tgt["arm1_z"] = 1.2 * u
		tgt["elb0"] = -0.9
		tgt["elb1"] = -0.9
	elif p < 0.7:
		var dig := 1.0 - _ease((p - 0.5) / 0.2)       # afunda no impacto e solta
		tgt["leg1_x"] = -0.8
		tgt["knee1"] = 0.15
		tgt["leg0_x"] = 0.35
		tgt["knee0"] = 0.75 + 0.2 * dig
		tgt["body_x"] = 0.55 + 0.12 * dig
		tgt["pivot_y"] = -0.14 - 0.05 * dig
		tgt["pivot_z"] = 0.1
		tgt["arm0_x"] = -0.55
		tgt["arm1_x"] = -0.55
		tgt["arm0_z"] = -0.35
		tgt["arm1_z"] = 0.35
		tgt["elb0"] = -0.6
		tgt["elb1"] = -0.6
		tgt["head_x"] = 0.65
	else:
		var r := _ease((p - 0.7) / 0.3)
		_fists_up()
		tgt["leg1_x"] = -0.5 * (1.0 - r)
		tgt["knee0"] = 0.6 * (1.0 - r) + 0.2
		tgt["body_x"] = 0.4 * (1.0 - r)
		tgt["pivot_y"] = -0.1 * (1.0 - r)
		tgt["head_x"] = 0.5 * (1.0 - r)


# Levou pancada em pe: p = segundos desde a pancada. O corpo vai pro lado contrario de onde veio
# o golpe (frente, lado, costas) num tranco e volta balancando, cada vez menos (mola amortecida);
# a cabeca atrasa um tico. Depois sobra so a tontura. Tipos com cara propria: voadora (cambalhota
# no ar e aterrissa agachado), rebatido (o braco que bateu volta pra tras), guarda quebrada
# (bracos escancarados e depois o corpo pendurado).
func _pose_hurt(p: float) -> void:
	var cx := cos(hit_ang)       # 1 = veio de frente (vai pra tras)
	var sx := sin(hit_ang)       # 1 = veio da esquerda do boneco (vai pra direita)
	var env := exp(-p * 5.5)
	var d := env * cos(p * 13.0)
	var d_head := exp(-maxf(0.0, p - 0.04) * 5.5) * cos(maxf(0.0, p - 0.04) * 13.0)
	var calm := 1.0 - env
	# tontura de fundo (o que sobra quando o tranco morre)
	tgt["body_x"] = (-0.2 + sin(clock * 9.0) * 0.07) * calm
	tgt["body_z"] = sin(clock * 7.0) * 0.14 * calm
	tgt["head_x"] = (-0.2 + sin(clock * 11.0) * 0.1) * calm
	# bracos meio caidos balancando (abertos em T ficava duro)
	tgt["arm0_z"] = -0.4
	tgt["arm1_z"] = 0.4
	tgt["arm0_x"] = -0.2 + sin(clock * 6.0) * 0.15
	tgt["arm1_x"] = -0.2 - sin(clock * 6.0) * 0.15
	tgt["elb0"] = -0.9
	tgt["elb1"] = -0.9
	tgt["knee0"] = 0.3
	tgt["knee1"] = 0.3
	tgt["leg0_x"] = -0.15 * calm
	tgt["leg1_x"] = -0.15 * calm
	if hit_kind == 7:
		_pose_guard_broken(p)
		return
	if hit_kind == 1:
		_pose_kicked(p, cx)
		return
	# tranco na direcao do golpe
	tgt["body_x"] += -0.7 * cx * d
	tgt["body_z"] += 0.6 * sx * d
	tgt["head_x"] += -0.75 * cx * d_head
	tgt["head_z"] = 0.55 * sx * d_head
	tgt["head_y"] = -0.7 * sx * env
	tgt["pivot_x"] = -0.16 * cx * env
	tgt["lean_z"] = 0.2 * sx * env
	tgt["pivot_y"] = -0.05 * env
	# os bracos largam a guarda e voam pro lado contrario do corpo
	tgt["arm0_x"] = lerpf(tgt["arm0_x"], -0.95 * cx, env)
	tgt["arm1_x"] = lerpf(tgt["arm1_x"], -0.95 * cx, env)
	tgt["arm0_z"] = -0.4 - 0.9 * env + 0.5 * sx * env
	tgt["arm1_z"] = 0.4 + 0.9 * env + 0.5 * sx * env
	tgt["elb0"] = -0.9 + 0.5 * env
	tgt["elb1"] = -0.9 + 0.5 * env
	# passo de quem perdeu o pe: uma perna vai pra onde o corpo foi
	tgt["leg0_x"] += 0.45 * cx * env
	tgt["leg1_x"] += -0.3 * cx * env
	tgt["knee0"] += 0.25 * env
	tgt["splay"] = 0.12 * absf(sx) * env
	if hit_kind == 6:
		# foi aparado: o braco do soco e jogado pra cima e pra tras, o tronco abre
		var e2 := exp(-p * 3.2)
		var h := "0" if alt else "1"
		var sg := -1.0 if alt else 1.0
		tgt["arm" + h + "_x"] = 0.9 * e2 - 2.2 * e2 * e2
		tgt["arm" + h + "_z"] = sg * (0.7 + 0.9 * e2)
		tgt["elb" + h] = -0.3
		tgt["body_y"] = sg * 0.55 * e2
		tgt["body_x"] += -0.2 * e2


# Levou voadora: sai do chao dando uma cambalhota (pra tras se veio de frente) encolhido,
# aterrissa agachado e sobe tonto.
func _pose_kicked(p: float, cx: float) -> void:
	var flip_t := 0.36
	var way := -1.0 if cx >= -0.3 else 1.0
	if p < flip_t:
		var u := p / flip_t
		tgt["hips_x"] = way * TAU * (u * u * (3.0 - 2.0 * u) * 0.6 + u * 0.4)
		var tuck := sin(u * PI)
		tgt["pivot_y"] = 0.1 * tuck
		tgt["leg0_x"] = -1.3 * tuck - 0.2
		tgt["leg1_x"] = -1.0 * tuck - 0.2
		tgt["knee0"] = 1.7 * tuck + 0.2
		tgt["knee1"] = 1.4 * tuck + 0.2
		tgt["body_x"] = 0.55 * tuck - 0.3 * (1.0 - u)
		tgt["head_x"] = 0.4 * tuck - 0.5 * (1.0 - u)
		tgt["arm0_x"] = -0.8
		tgt["arm1_x"] = -0.8
		tgt["arm0_z"] = -1.3
		tgt["arm1_z"] = 1.3
	else:
		var land := exp(-(p - flip_t) * 7.0)
		tgt["pivot_y"] = -0.26 * land
		tgt["knee0"] += 1.3 * land
		tgt["knee1"] += 1.0 * land
		tgt["leg0_x"] += -0.8 * land
		tgt["leg1_x"] += -0.45 * land
		tgt["body_x"] += 0.55 * land
		tgt["arm0_z"] = -0.7 - 0.5 * land
		tgt["arm1_z"] = 0.7 + 0.5 * land


# Guarda quebrada: os bracos sao arrancados pros lados com o tronco indo pra tras; depois o corpo
# despenca pra frente, cabeca baixa, bracos pendurados balancando, joelhos moles.
func _pose_guard_broken(p: float) -> void:
	var burst := exp(-p * 6.0)
	var slump := _ease((p - 0.12) / 0.3)
	var swing := sin(clock * 5.0)
	tgt["body_x"] = -0.45 * burst + 0.6 * slump
	tgt["head_x"] = -0.6 * burst + 0.6 * slump
	tgt["body_z"] = swing * 0.12 * slump
	tgt["head_z"] = -swing * 0.1 * slump
	tgt["arm0_x"] = -0.7 * burst + (0.1 + swing * 0.18) * slump
	tgt["arm1_x"] = -0.7 * burst + (0.1 - swing * 0.18) * slump
	tgt["arm0_z"] = -1.7 * burst - 0.15
	tgt["arm1_z"] = 1.7 * burst + 0.15
	tgt["elb0"] = -0.6 * burst - 0.12
	tgt["elb1"] = -0.6 * burst - 0.12
	# joelhos dobrados com a coxa pra frente: o pe fica embaixo do quadril (senao parecia uma tabua caindo)
	tgt["knee0"] = 0.3 + 0.45 * slump
	tgt["knee1"] = 0.3 + 0.35 * slump
	tgt["leg0_x"] = -0.5 * slump
	tgt["leg1_x"] = -0.38 * slump
	tgt["pivot_y"] = -0.05 * slump
	tgt["pivot_z"] = -0.06 * slump
	tgt["pivot_x"] = -0.08 * burst


# No chao: p = segundos desde que caiu. As pernas saem de baixo e sobem enquanto o corpo deita,
# quica ao bater, assenta de bracos abertos; perto de levantar ja vai sentando. Pisao: encolhe
# num tranco (joelhos e bracos pra barriga) e solta.
func _pose_down(p: float) -> void:
	var up := 1.0 - _ease(p / 0.38)                # pernas no ar no comeco da queda
	var bounce := 0.0
	if p > 0.16:
		bounce = absf(sin((p - 0.16) * 13.0)) * exp(-(p - 0.16) * 6.5) * 0.14
	var rise := _ease(1.0 - down_left / 0.3)       # sentando pra levantar
	# sentar = dobrar o tronco no quadril com as costas ainda no chao (girar o corpo inteiro pelo
	# pe deixava ele flutuando)
	tgt["pivot_x"] = -PI / 2.0
	tgt["pivot_y"] = 0.17 + bounce
	tgt["arm0_z"] = -1.3 + 0.7 * rise
	tgt["arm1_z"] = 1.3 - 0.7 * rise
	tgt["arm0_x"] = -1.3 * up + 0.5 * rise
	tgt["arm1_x"] = -1.0 * up + 0.5 * rise
	tgt["leg0_x"] = -0.2 - 1.35 * up - 0.8 * rise
	tgt["leg1_x"] = 0.15 - 1.6 * up - 0.9 * rise
	tgt["knee0"] = 0.5 * up + 1.5 * rise
	tgt["knee1"] = 0.2 * up + 1.3 * rise
	tgt["body_x"] = 0.45 * up + 1.15 * rise
	tgt["head_x"] = 0.4 * up + 0.1 * rise
	if stomp_t < 0.5:
		var c := exp(-stomp_t * 6.0)
		tgt["body_x"] += 0.85 * c
		tgt["head_x"] += 0.5 * c
		tgt["leg0_x"] += -1.25 * c
		tgt["leg1_x"] += -1.05 * c
		tgt["knee0"] += 1.5 * c
		tgt["knee1"] += 1.3 * c
		tgt["arm0_x"] += -1.1 * c
		tgt["arm1_x"] += -1.1 * c
		tgt["arm0_z"] += 0.95 * c
		tgt["arm1_z"] += -0.95 * c
		tgt["elb0"] = -0.22 - 1.2 * c
		tgt["elb1"] = -0.22 - 1.2 * c
		tgt["pivot_y"] += absf(sin(stomp_t * 15.0)) * 0.12 * c


func _apply() -> void:
	pivot.rotation = Vector3(cur["pivot_x"], 0.0, cur["lean_z"])
	pivot.position = Vector3(cur["sway"], cur["pivot_y"], cur["pivot_z"])
	hips.rotation = Vector3(cur["hips_x"], cur["hips_y"], cur["sway"] * 1.6)
	body.rotation = Vector3(cur["body_x"], cur["body_y"], cur["body_z"])
	head.rotation = Vector3(cur["head_x"], cur["head_y"], cur["head_z"])
	legs[0].rotation = Vector3(cur["leg0_x"], 0.0, -cur["splay"])
	legs[1].rotation = Vector3(cur["leg1_x"], 0.0, cur["splay"])
	knees[0].rotation.x = cur["knee0"]
	knees[1].rotation.x = cur["knee1"]
	arms[0].rotation = Vector3(cur["arm0_x"], 0.0, cur["arm0_z"])
	arms[1].rotation = Vector3(cur["arm1_x"], 0.0, cur["arm1_z"])
	elbows[0].rotation.x = cur["elb0"]
	elbows[1].rotation.x = cur["elb1"]


# Primeira pessoa: o boneco de quem esta jogando deixa de ser desenhado inteiro (os bracos e as
# pernas que aparecem na tela sao os da camera, em fparms.gd), mas continua fazendo sombra.
func set_first_person(on: bool) -> void:
	fp = on
	if pivot != null:
		_ghost(pivot, on)


func _ghost(n: Node, on: bool) -> void:
	if n is Label3D or n is Decal:
		n.visible = not on
	elif n is GeometryInstance3D:
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if on else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for c in n.get_children():
		_ghost(c, on)
