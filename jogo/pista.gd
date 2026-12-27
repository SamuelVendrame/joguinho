extends Node3D
# Pista do Cadeira Grand Prix: trechos, emendas suaves, saltos, obstaculos e decoracao.
# Fica como filho "Pista" do no principal e le SEGMENTS e as constantes de la.
# Tudo que se mexe e RigidBody criado por main._dynamic (lista dyn, sincronizada online).

const Shapes = preload("res://shapes.gd")
const Estilo = preload("res://estilo.gd")

# ---- Numeros para brincar ----
const MAX_DYN := 120            # teto de objetos soltos (rede e fisica)
const BALL_STILL_SPEED := 0.6   # bola mais lenta que isso conta como parada
const BALL_STILL_TIME := 4.0    # segundos parada ate voltar pro lugar de origem
const BALL_MIN_DIST := 4.0      # so recicla se ja saiu de perto da origem
const BALL_SNAP_DIST := 12.0    # no cliente: salto maior que isso nao interpola
const SIGN_EVERY := 100.0       # placa de distancia a cada tantos metros
const CHICANE_FILL := 0.55      # fracao da largura que cada barreira da chicane ocupa
const WALL_GAP := 6.0           # largura da abertura do paredao
const BARRIER_SLANT := 0.35     # inclinacao (rad) das barreiras da chicane e do paredao

const SEAM_DEPTH := 0.04        # emenda convexa: quanto a quina do proximo chao fica enterrada
const SEAM_MARGIN := 0.2        # emenda convexa: sobra do chao anterior alem dessa quina
const SEAM_MAX_SKIP := 1.5      # emenda convexa: recuo maximo do comeco do proximo chao
const WALL_H := 1.6             # altura da parede lateral
const WALL_THICK := 0.6
const WALL_FAN := 0.03          # cada parede abre isso pra fora na ponta de tras

const COL_WALL := Color(0.85, 0.45, 0.1)
const COL_WARN := Color(0.9, 0.15, 0.15)
const COL_WHITE := Color(0.95, 0.95, 0.95)

var m                           # no principal (main.gd)
var rng := RandomNumberGenerator.new()
var ball_ids: Array[int] = []   # indices em m.dyn das bolas gigantes
var ball_timer: Array[float] = []
var total_len := 0.0            # comprimento total, com as transicoes
var dyn_dropped := 0            # objetos que nao couberam no teto MAX_DYN


# ---------------------------------------------------------------- leitura de SEGMENTS

# Cada trecho: [comprimento, graus, tema, queda]. Tema e queda sao opcionais.
static func seg_theme(e: Array) -> String:
	if e.size() > 2:
		var t: String = e[2]
		return t
	return "mix"


static func seg_drop(e: Array) -> float:
	if e.size() > 3:
		var d: float = e[3]
		return d
	return 0.0


# ---------------------------------------------------------------- construcao

func build(main) -> void:
	m = main
	rng.seed = 2026
	var w: float = m.TRACK_W
	var seg_list: Array = m.SEGMENTS

	# Plano da pista: entre dois trechos com inclinacao bem diferente entram trechos
	# curtos de transicao, pra emenda nao virar um degrau que capota a cadeira.
	# Excecao: trecho com "queda" (salto) - a rampa anterior acaba num degrau de proposito.
	var plan: Array = []   # {len, deg, orig, drop, start, end, dir}
	for i in seg_list.size():
		var seg_len: float = seg_list[i][0]
		var seg_ang: float = seg_list[i][1]
		plan.append({"len": seg_len, "deg": seg_ang, "orig": i, "drop": seg_drop(seg_list[i])})
		if i < seg_list.size() - 1:
			if seg_drop(seg_list[i + 1]) > 0.0:
				continue
			var next_ang: float = seg_list[i + 1][1]
			var diff := absf(next_ang - seg_ang)
			if diff > m.SMOOTH_MIN_DEG:
				var steps := int(ceil(diff / m.SMOOTH_STEP_DEG)) - 1
				for s in steps:
					plan.append({"len": m.SMOOTH_LEN, "deg": lerpf(seg_ang, next_ang, float(s + 1) / float(steps + 1)), "orig": -1, "drop": 0.0})
	m.main_segs.resize(seg_list.size())

	# Posicoes de cada trecho
	var p := Vector3.ZERO
	for e in plan:
		var a := deg_to_rad(e["deg"])
		var dir := Vector3(0.0, -sin(a), -cos(a))
		var e_drop: float = e["drop"]
		var e_len: float = e["len"]
		if e_drop > 0.0:
			_build_cliff(p, e_drop, w)
			p.y -= e_drop
		e["start"] = p
		e["dir"] = dir
		p += dir * e_len
		e["end"] = p

	var next_sign := SIGN_EVERY
	for k in plan.size():
		var e: Dictionary = plan[k]
		var length: float = e["len"]
		var angle_deg: float = e["deg"]
		var i: int = e["orig"]
		var start: Vector3 = e["start"]
		var end_pt: Vector3 = e["end"]

		# Um corpo por trecho: chao, paredes e os obstaculos fixos dele.
		var body := StaticBody3D.new()
		m.add_child(body)
		body.global_transform = Transform3D(Basis(Vector3.RIGHT, -deg_to_rad(angle_deg)), start)
		if k == 0:
			m.start_xf = body.global_transform

		var floor_col := Color(0.55, 0.57, 0.6) if k % 2 == 0 else Color(0.47, 0.49, 0.53)
		# Emendas. O chao de cada trecho e uma caixa, e nenhuma quina de caixa pode ficar
		# rente a superficie no caminho da cadeira: a base dela engata e para seco.
		# - Concava (a pista "sobe" em relacao ao trecho anterior): este chao comeca alguns
		#   metros antes, escondido embaixo do anterior, e o anterior tambem avanca por
		#   baixo deste. As duas quinas somem.
		# - Convexa (a pista "cai"): o chao anterior avanca um pouco alem da emenda e este
		#   comeca um pouco depois, com a quina enterrada embaixo dele. Sobra um degrauzinho
		#   de poucos centimetros pra baixo, que a cadeira desce sem sentir.
		# - Salto (queda): a rampa acaba no ar, de proposito.
		var drop: float = e["drop"]
		var z_back := 0.0     # quanto a caixa se estende pra tras da emenda de entrada
		var z_skip := 0.0     # quanto ela comeca depois da emenda de entrada
		var z_fwd := 0.0      # quanto ela passa da emenda de saida
		var wall_back := 0.0
		if drop > 0.0:
			z_back = 1.0  # entra um pouco embaixo do paredao do degrau
		elif k > 0:
			var prev_deg: float = plan[k - 1]["deg"]
			var prev_len: float = plan[k - 1]["len"]
			if angle_deg < prev_deg:
				z_back = minf(m.SEAM_OVERLAP, prev_len - 0.5)
			elif angle_deg > prev_deg:
				z_skip = _convex_skip(angle_deg - prev_deg)
			wall_back = m.WALL_OVERLAP
		if k < plan.size() - 1:
			var nxt_deg: float = plan[k + 1]["deg"]
			var nxt_drop: float = plan[k + 1]["drop"]
			var nxt_len: float = plan[k + 1]["len"]
			if nxt_drop > 0.0:
				pass
			elif nxt_deg > angle_deg:
				z_fwd = _convex_skip(nxt_deg - angle_deg) + SEAM_MARGIN
			elif nxt_deg < angle_deg:
				z_fwd = minf(m.SEAM_OVERLAP, nxt_len - 0.5)
		var z0 := z_back - z_skip
		var z1 := -(length + z_fwd)
		# o desenho do chao vai certinho de emenda a emenda; a colisao e que sobra
		Shapes.box(body, Vector3(w, 1.0, length), Vector3(0.0, -0.5, -length / 2.0), floor_col, false)
		_col_box(body, Vector3(w, 1.0, z0 - z1), Vector3(0.0, -0.5, (z0 + z1) / 2.0), Vector3.ZERO)
		for side in [-1.0, 1.0]:
			var sf: float = side
			# A parede abre uns centimetros pra fora na ponta de tras, pelo mesmo motivo:
			# a quina de tras fica escondida atras da parede do trecho anterior.
			var wall_len := length + wall_back
			var fan := sf * atan(WALL_FAN / wall_len)
			var wall_pos := Vector3(sf * (w / 2.0 + WALL_THICK / 2.0 + WALL_FAN / 2.0), WALL_H / 2.0, -length / 2.0 + wall_back / 2.0)
			Shapes.box(body, Vector3(WALL_THICK, WALL_H, length + 0.3), Vector3(sf * (w / 2.0 + WALL_THICK / 2.0), WALL_H / 2.0, -length / 2.0), COL_WALL, false)
			_col_box(body, Vector3(WALL_THICK, WALL_H, wall_len), wall_pos, Vector3(0.0, fan, 0.0))
		# Faixas no chao, pra dar nocao de velocidade
		var d := 2.5
		while d < length:
			Shapes.box(body, Vector3(w, 0.02, 0.4), Vector3(0.0, 0.011, -d), COL_WHITE, false)
			d += 5.0
		# Borda amarela na ponta da rampa de salto
		if k < plan.size() - 1:
			var next_drop: float = plan[k + 1]["drop"]
			if next_drop > 0.0:
				Shapes.box(body, Vector3(w, 0.03, 1.0), Vector3(0.0, 0.017, -length + 0.5), Color(1.0, 0.85, 0.1), false)

		# Placas de distancia na lateral
		while next_sign < total_len + length:
			_distance_sign(body, next_sign - total_len, w, int(next_sign))
			next_sign += SIGN_EVERY

		if i >= 0:
			var theme := seg_theme(seg_list[i])
			if k == 0:
				# parede atras da largada
				Shapes.box(body, Vector3(w + 1.2, 3.0, 0.6), Vector3(0.0, 1.5, 0.3), COL_WALL)
			else:
				_arch(body, w, i)
			if k == plan.size() - 1:
				_build_finish(body, length, w)
				m.finish_z = (body.global_transform * Vector3(0.0, 0.0, -10.0)).z
			else:
				_build_theme(theme, body, length, w)

		m.segs.append({"start": start, "end": end_pt})
		if i >= 0:
			m.main_segs[i] = {"start": start, "end": end_pt}
		total_len += length


# Emenda convexa: distancia ao longo do proximo trecho ate a quina dele ficar
# SEAM_DEPTH abaixo do plano do chao anterior.
func _convex_skip(diff_deg: float) -> float:
	return clampf(SEAM_DEPTH / maxf(sin(deg_to_rad(diff_deg)), 0.001), 0.2, SEAM_MAX_SKIP)


# Caixa so de colisao (sem desenho).
func _col_box(body: StaticBody3D, size: Vector3, pos: Vector3, rot: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	cs.position = pos
	cs.rotation = rot
	body.add_child(cs)


func _build_theme(theme: String, body: StaticBody3D, length: float, w: float) -> void:
	match theme:
		"mix":
			_theme_mix(body, length, w)
		"cones":
			_theme_cones(body, length)
		"pinos":
			_theme_pins(body, length)
		"chicane":
			_theme_chicane(body, length, w)
		"lombadas":
			_theme_bumps(body, length, w)
		"paredao":
			_theme_big_wall(body, length, w)
		"tunel":
			_theme_tunnel(body, length, w)
		"bolas":
			_theme_ball_rain(body, length, w)
		_:
			pass  # trecho limpo


# Degrau do salto: a rampa acaba no ar e a pista continua "drop" metros abaixo.
func _build_cliff(lip: Vector3, drop: float, w: float) -> void:
	var body := StaticBody3D.new()
	m.add_child(body)
	body.global_position = lip
	# O topo fica dentro da laje da rampa (0.6 abaixo da ponta), pra nao virar quina no chao dela
	Shapes.box(body, Vector3(w + 1.2, drop + 0.6, 0.8), Vector3(0.0, -0.6 - (drop + 0.6) / 2.0, 0.45), Color(0.3, 0.3, 0.34))


func _build_finish(body: StaticBody3D, length: float, w: float) -> void:
	for side in [-1.0, 1.0]:
		var sf: float = side
		Estilo.prop(Shapes.cyl(body, 0.3, 6.0, Vector3(sf * (w / 2.0 - 0.3), 3.0, -10.0), Color(0.1, 0.1, 0.1)), Estilo.W_BIG)
	Estilo.outline(Shapes.box(body, Vector3(w, 1.0, 0.3), Vector3(0.0, 6.0, -10.0), Color(0.1, 0.1, 0.1), false), Estilo.W_BIG)
	# Quadriculado no chao
	for ix in int(w):
		for iz in 2:
			var c := Color(0.05, 0.05, 0.05) if (ix + iz) % 2 == 0 else Color(1.0, 1.0, 1.0)
			Shapes.box(body, Vector3(1.0, 0.03, 1.0), Vector3(-w / 2.0 + 0.5 + float(ix), 0.016, -10.0 - float(iz)), c, false)
	# Parede no fim, pra ninguem sair voando
	Shapes.box(body, Vector3(w + 1.2, 3.0, 0.6), Vector3(0.0, 1.5, -length - 0.3), COL_WALL)


# ---------------------------------------------------------------- objetos soltos

# Cria um corpo solto na posicao local do trecho; devolve null se estourou o teto.
func _loose(body: StaticBody3D, local: Vector3, mass: float, upright: bool = false) -> RigidBody3D:
	if m.dyn.size() >= MAX_DYN:
		dyn_dropped += 1
		return null
	var basis_ := Basis.IDENTITY if upright else body.global_transform.basis
	return m._dynamic(body.global_transform * local, basis_, mass)


func _giant_ball(body: StaticBody3D, x: float, d: float, col: Color, radius: float = 1.0, mass: float = 8.0) -> void:
	var rb := _loose(body, Vector3(x, radius + 0.1, -d), mass, true)
	if rb == null:
		return
	Estilo.prop(Shapes.ball(rb, radius, Vector3.ZERO, col), Estilo.W_BIG)
	ball_ids.append(m.dyn.size() - 1)
	ball_timer.append(0.0)


func _cone(body: StaticBody3D, x: float, d: float) -> void:
	var rb := _loose(body, Vector3(x, 0.37, -d), 0.5)
	if rb == null:
		return
	Estilo.prop(Shapes.cyl(rb, 0.22, 0.7, Vector3.ZERO, Color(1.0, 0.45, 0.05)), Estilo.W_PROP)
	Shapes.cyl(rb, 0.225, 0.14, Vector3(0.0, 0.1, 0.0), COL_WHITE, false)


func _pin(body: StaticBody3D, x: float, d: float) -> void:
	var rb := _loose(body, Vector3(x, 0.47, -d), 0.7)
	if rb == null:
		return
	Estilo.prop(Shapes.cyl(rb, 0.16, 0.9, Vector3.ZERO, COL_WHITE), Estilo.W_PROP)
	Shapes.cyl(rb, 0.165, 0.1, Vector3(0.0, 0.22, 0.0), COL_WARN, false)
	Estilo.prop(Shapes.ball(rb, 0.15, Vector3(0.0, 0.5, 0.0), COL_WHITE, false), Estilo.W_PROP)


func _box_stack(body: StaticBody3D, x: float, d: float) -> void:
	for row in 3:
		for col in 3 - row:
			var bx := x + (float(col) - float(2 - row) / 2.0) * 0.85
			var rb := _loose(body, Vector3(bx, 0.42 + float(row) * 0.82, -d), 1.2)
			if rb != null:
				Estilo.outline(Shapes.box(rb, Vector3(0.8, 0.8, 0.8), Vector3.ZERO, Color(0.72, 0.55, 0.35)), Estilo.W_PROP)


# ---------------------------------------------------------------- temas

# Mistura classica: pilar, caixas, rampinha, bola gigante ou trio de cones.
func _theme_mix(body: StaticBody3D, length: float, w: float) -> void:
	var d := 6.0
	while d < length - 4.0:
		var x := rng.randf_range(-w / 2.0 + 2.0, w / 2.0 - 2.0)
		var kind := rng.randi() % 5
		if kind == 0:
			Estilo.outline(Shapes.box(body, Vector3(1.2, 2.6, 1.2), Vector3(x, 1.3, -d), Color(0.95, 0.8, 0.1)), Estilo.W_BIG)
		elif kind == 1:
			_box_stack(body, x, d)
		elif kind == 2:
			# Rampinha
			Estilo.outline(Shapes.box(body, Vector3(3.5, 0.3, 3.5), Vector3(x, 0.45, -d), Color(0.2, 0.7, 0.9), true, Vector3(0.3, 0.0, 0.0)), Estilo.W_BIG)
		elif kind == 3:
			_giant_ball(body, x, d, Color(0.9, 0.25, 0.4))
		else:
			for c in 3:
				_cone(body, x + (float(c) - 1.0) * 1.1, d)
		d += rng.randf_range(5.5, 8.5)


# Slalom de cones: fileiras que alternam de lado.
func _theme_cones(body: StaticBody3D, length: float) -> void:
	var d := 5.0
	var side := 1.0
	while d < length - 3.0:
		for c in 3:
			_cone(body, side * 3.5 + (float(c) - 1.0) * 1.3, d)
		side = -side
		d += 6.0


# Boliche: bola no alto do trecho e 10 pinos em triangulo mais abaixo.
func _theme_pins(body: StaticBody3D, length: float) -> void:
	var x := rng.randf_range(-3.5, 3.5)
	_giant_ball(body, x, 3.0, Color(0.15, 0.2, 0.6), 0.9, 10.0)
	var d0 := length * 0.55
	for row in 4:
		for c in row + 1:
			_pin(body, x + (float(c) - float(row) / 2.0) * 0.7, d0 + float(row) * 0.65)


# Barreira inclinada: uma ponta encostada do lado "from_x" e a outra em "to_x", esta
# sempre mais pra baixo na pista. Quem bate nela escorrega na direcao da passagem em vez
# de ficar preso no canto.
func _slanted_barrier(body: StaticBody3D, from_x: float, to_x: float, d: float, height: float) -> Vector3:
	var span := absf(to_x - from_x)
	var slant := span * tan(BARRIER_SLANT)
	var a := Vector3(from_x, 0.0, -(d - slant / 2.0))
	var b := Vector3(to_x, 0.0, -(d + slant / 2.0))
	var mid := (a + b) / 2.0
	var along := (b - a).normalized()
	var yaw := atan2(-along.z, along.x)
	var blen := a.distance_to(b) + 0.4
	Estilo.outline(Shapes.box(body, Vector3(blen, height, 0.8), mid + Vector3(0.0, height / 2.0, 0.0), COL_WARN, true, Vector3(0.0, yaw, 0.0)), Estilo.W_BIG)
	# listras brancas so de enfeite, na face de cima (a que a camera ve)
	var n := 4
	for s in n:
		var off := (float(s) + 0.5) / float(n) - 0.5
		Shapes.box(body, Vector3(blen / float(n) * 0.5, 0.04, 0.82), mid + along * (off * blen) + Vector3(0.0, height + 0.01, 0.0), COL_WHITE, false, Vector3(0.0, yaw, 0.0))
	return b


# Chicane: barreiras fixas que saem de um lado e do outro, deixando passagem.
func _theme_chicane(body: StaticBody3D, length: float, w: float) -> void:
	var bw := w * CHICANE_FILL
	var d := 10.0
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	while d < length - 7.0:
		_slanted_barrier(body, side * (w / 2.0 + 0.2), side * (w / 2.0 - bw), d, 1.3)
		side = -side
		d += 12.0


# Lombadas: cunhas baixas que dao um pulinho; cada uma cobre parte da largura.
func _theme_bumps(body: StaticBody3D, length: float, w: float) -> void:
	var bw := w * 0.6
	var d := 6.0
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	while d < length - 4.0:
		var cx := side * (w / 2.0 - bw / 2.0)
		Estilo.outline(Shapes.box(body, Vector3(bw, 0.3, 2.4), Vector3(cx, 0.05, -d), Color(0.95, 0.8, 0.1), true, Vector3(0.18, 0.0, 0.0)), Estilo.W_BIG)
		side = -side
		d += 8.0


# Paredao atravessando a pista com uma abertura so; as duas metades formam um funil.
func _theme_big_wall(body: StaticBody3D, length: float, w: float) -> void:
	var d := length * 0.5
	var gap_x := rng.randf_range(-w / 2.0 + WALL_GAP / 2.0 + 2.0, w / 2.0 - WALL_GAP / 2.0 - 2.0)
	var ends: Array[Vector3] = []
	ends.append(_slanted_barrier(body, -w / 2.0 - 0.2, gap_x - WALL_GAP / 2.0, d, 2.4))
	ends.append(_slanted_barrier(body, w / 2.0 + 0.2, gap_x + WALL_GAP / 2.0, d, 2.4))
	# moldura verde na abertura, pra dar pra ver de longe por onde passa
	for e in ends:
		Estilo.outline(Shapes.box(body, Vector3(0.3, 3.4, 0.9), e + Vector3(0.0, 1.7, 0.0), Color(0.2, 0.85, 0.3), false), Estilo.W_BIG)
	Estilo.outline(Shapes.box(body, Vector3(WALL_GAP + 0.6, 0.3, 0.9), Vector3(gap_x, 3.4, (ends[0].z + ends[1].z) / 2.0), Color(0.2, 0.85, 0.3), false), Estilo.W_BIG)


# Tunel: portais com pilares dentro da pista (a trave de cima e so visual).
func _theme_tunnel(body: StaticBody3D, length: float, w: float) -> void:
	var d := 5.0
	var wide := true
	while d < length - 3.0:
		var px := 5.5 if wide else 2.8
		for s in [-1.0, 1.0]:
			var sf: float = s
			Estilo.outline(Shapes.box(body, Vector3(0.9, 3.6, 0.9), Vector3(sf * px, 1.8, -d), Color(0.35, 0.3, 0.6)), Estilo.W_BIG)
		Estilo.outline(Shapes.box(body, Vector3(w + 1.2, 0.5, 0.9), Vector3(0.0, 3.85, -d), Color(0.5, 0.45, 0.8), false), Estilo.W_BIG)
		wide = not wide
		d += 8.0


# Chuva de bolas: varias bolas gigantes no alto do trecho, mais dois pilares pra desviar.
func _theme_ball_rain(body: StaticBody3D, length: float, w: float) -> void:
	var lanes := [-6.0, -3.0, 0.0, 3.0, 6.0]
	for j in lanes.size():
		var pick := rng.randi_range(j, lanes.size() - 1)
		var tmp: float = lanes[j]
		lanes[j] = lanes[pick]
		lanes[pick] = tmp
	for j in lanes.size():
		var lx: float = lanes[j]
		_giant_ball(body, lx, 3.0 + float(j) * 3.0, Color(0.9, 0.25, 0.4))
	for j in 2:
		var x := rng.randf_range(-w / 2.0 + 2.0, w / 2.0 - 2.0)
		Estilo.outline(Shapes.box(body, Vector3(1.2, 2.6, 1.2), Vector3(x, 1.3, -length * (0.5 + 0.3 * float(j))), Color(0.95, 0.8, 0.1)), Estilo.W_BIG)


# ---------------------------------------------------------------- decoracao (sem colisao)

# Arco colorido no comeco de cada trecho, por fora das paredes.
func _arch(body: StaticBody3D, w: float, index: int) -> void:
	var col := Color.from_hsv(fmod(float(index) * 0.13, 1.0), 0.7, 0.95)
	for s in [-1.0, 1.0]:
		var sf: float = s
		Estilo.outline(Shapes.box(body, Vector3(0.4, 6.0, 0.4), Vector3(sf * (w / 2.0 + 1.0), 3.0, 0.0), col, false), Estilo.W_BIG)
	Estilo.outline(Shapes.box(body, Vector3(w + 2.4, 0.4, 0.4), Vector3(0.0, 6.0, 0.0), col, false), Estilo.W_BIG)


func _distance_sign(body: StaticBody3D, d: float, w: float, meters: int) -> void:
	var x := w / 2.0 + 1.6
	Shapes.box(body, Vector3(0.15, 3.0, 0.15), Vector3(x, 1.5, -d), Color(0.3, 0.3, 0.3), false)
	Estilo.outline(Shapes.box(body, Vector3(2.2, 1.0, 0.1), Vector3(x, 3.3, -d), Color(0.1, 0.3, 0.75), false), Estilo.W_BIG)
	var lbl := Label3D.new()
	lbl.text = "%d m" % meters
	lbl.font_size = 96
	lbl.pixel_size = 0.007
	lbl.outline_size = 16
	lbl.position = Vector3(x, 3.3, -d + 0.07)
	body.add_child(lbl)


# ---------------------------------------------------------------- bolas que voltam

func _physics_process(delta: float) -> void:
	if m == null or m.net_mode == "client" or m.state != m.RACE:
		return
	for j in ball_ids.size():
		var i := ball_ids[j]
		var b: RigidBody3D = m.dyn[i]
		var home: Transform3D = m.dyn_home[i]
		var pos := b.global_position
		var ground: Vector3 = m._track_point(pos.z)
		var lost := pos.y < ground.y - 15.0
		if b.linear_velocity.length() < BALL_STILL_SPEED and pos.distance_to(home.origin) > BALL_MIN_DIST:
			ball_timer[j] += delta
		else:
			ball_timer[j] = 0.0
		if lost or ball_timer[j] > BALL_STILL_TIME:
			# parou no fundo de um vale (ou caiu da pista): volta pro alto e desce de novo
			ball_timer[j] = 0.0
			b.global_transform = home
			b.linear_velocity = Vector3.ZERO
			b.angular_velocity = Vector3.ZERO
			b.sleeping = false


func _process(_delta: float) -> void:
	# No cliente a bola reciclada pula direto pro lugar novo, em vez de riscar a pista toda.
	if m == null or m.net_mode != "client":
		return
	for i in ball_ids:
		var target: Transform3D = m.dyn_target[i]
		if m.dyn[i].global_position.distance_to(target.origin) > BALL_SNAP_DIST:
			m.dyn[i].global_transform = target
