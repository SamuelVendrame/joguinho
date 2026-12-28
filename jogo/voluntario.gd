extends Node3D
# Voluntario de teste: o boneco a pe (macacao laranja, rosto "olhao"), montado em codigo.
# Frente do modelo = +Z, pes em y = 0. Quem usa chama build(cfg) uma vez e animate() todo quadro.
#
# cfg: skin, hair, wing (Color), hair_style ("curto", "comprido", "coque", "careca"),
#      number (String), mustache, glasses, detail (bool; false = versao leve pra plateia)

const Estilo = preload("res://estilo.gd")

const SUIT := Color(0.949, 0.404, 0.11)
const SEAM := Color(0.812, 0.298, 0.047)
const INK := Color(0.082, 0.09, 0.11)
const HIP_Y := 0.87
const POSE_KEYS := ["pivot_x", "pivot_y", "pivot_z", "body_x", "body_y", "body_z", "head_x",
	"sway", "splay", "leg0_x", "leg1_x", "knee0", "knee1", "arm0_x", "arm1_x", "arm0_z", "arm1_z", "elb0", "elb1"]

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
	var k := clampf(delta * (28.0 if (state == "soco" or state == "parry" or state == "voadora" or (state == "atordoado" and p < 0.14)) else 18.0), 0.0, 1.0)
	for key in POSE_KEYS:
		cur[key] = lerpf(cur[key], tgt[key], k)
	_apply()
	# rosto: pisca, e abre a boca quando leva pancada
	var blink := 0.1 if fmod(clock, 3.7) < 0.12 else 1.0
	var big := 1.2 if shocked else 1.0
	for e in eyes:
		e.scale = Vector3(0.85 * big, 1.2 * big * blink, 0.5)
	mouth_open.visible = shocked
	mouth_line.visible = not shocked


func _apply() -> void:
	pivot.rotation.x = cur["pivot_x"]
	pivot.position = Vector3(cur["sway"], cur["pivot_y"], cur["pivot_z"])
	hips.rotation.z = cur["sway"] * 1.6
	body.rotation = Vector3(cur["body_x"], cur["body_y"], cur["body_z"])
	head.rotation.x = cur["head_x"]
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
