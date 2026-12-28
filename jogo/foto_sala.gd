extends Node3D
# Sala do RECADASTRAMENTO FACIAL (PROPOSTA 0842): um posto de atendimento com biombos, balcoes,
# pilares, arquivos e cabines de foto. Tudo sai de uma semente, entao host e clientes montam a
# mesma sala so com (semente, numero de lugares).
#
# A sala tambem e a "fisica" do minigame: as pecas sao caixas retas (x0, z0, x1, z1, altura) e
# os bonecos sao circulos. Fazer a colisao na mao (em vez de CharacterBody3D) deixa o passo
# identico no host, nos robos e na previsao do cliente, e custa quase nada com 16 bonecos.
# So a linha de visao usa o raio da fisica do Godot (em C++), porque os robos perguntam "da
# pra ver?" milhares de vezes por segundo.

const Estilo = preload("res://estilo.gd")

const WALL_H := 3.4
const CELL := 0.5              # grade de caminho dos robos
const BUCKET := 2.0            # grade de busca das caixas (colisao)
const BIOMBO_H := 2.1
const BALCAO_H := 1.0
const ARQ_H := 1.35
const BANCO_H := 0.45
const TOP_EPS := 0.05          # folga pra contar que o pe ja esta em cima da caixa
const SIGNS := ["SORRIA: E PROIBIDO", "FOTO SEM BONE, SEM OCULOS, SEM ESPERANCA", "GUICHE 3 - FECHADO PARA ALMOCO",
	"MANTENHA O ROSTO VISIVEL", "SENHA 0001 - AGUARDE", "NAO PISQUE", "CADASTRO OBRIGATORIO E VOLUNTARIO", "FILA UNICA (NAO HA FILA)"]

var half := 12.0               # meia largura da sala (quadrada)
var seed_n := 0
var bx0 := PackedFloat32Array()
var bz0 := PackedFloat32Array()
var bx1 := PackedFloat32Array()
var bz1 := PackedFloat32Array()
var bh := PackedFloat32Array()
var nb := 0
var buckets := {}              # Vector2i -> PackedInt32Array (indices de caixa)
var spawns: Array = []         # [Vector3 pos, float yaw]
var grid: AStarGrid2D
var gw := 0
var body: StaticBody3D
var _rng := RandomNumberGenerator.new()
var _mats := {}
var _q: PhysicsRayQueryParameters3D
var _pieces: Array = []        # Rect2 de cada peca (pra nao encavalar)


static func half_for(n: int) -> float:
	# 4 lugares: sala de 21 m; 16 lugares: 31 m. Area por pessoa cai devagar: com mais gente fica mais muvuca.
	return 8.6 + float(clampi(n, 2, 16)) * 0.44


func build(n: int, seed_value: int) -> void:
	seed_n = seed_value
	_rng.seed = seed_value
	half = half_for(n)
	body = StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	_build_shell()
	_place_pieces()
	_build_buckets()
	_build_grid()
	_make_spawns(n)


# Resumo da sala, pra conferir nos testes que todas as maquinas montaram a mesma.
func layout_hash() -> String:
	var s := 0
	for i in nb:
		s = (s * 31 + int(bx0[i] * 100.0) * 7 + int(bz0[i] * 100.0) * 13 + int(bh[i] * 100.0)) & 0x7FFFFFFF
	return "%d/%d" % [nb, s]


# ---------------------------------------------------------------- montagem

func _mat(col: Color) -> StandardMaterial3D:
	var key := col.to_html()
	if not _mats.has(key):
		_mats[key] = Estilo.toon(col)
	return _mats[key]


func _vbox(size: Vector3, pos: Vector3, col: Color, w: float = 0.0, shadows: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.position = pos
	mi.material_override = _mat(col)
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if w > 0.0:
		Estilo.outline(mi, w)
	add_child(mi)
	return mi


# Caixa que barra passagem e visao (e tambem entra na conta de colisao feita na mao).
func _solid(x0: float, z0: float, x1: float, z1: float, h: float) -> void:
	bx0.append(x0)
	bz0.append(z0)
	bx1.append(x1)
	bz1.append(z1)
	bh.append(h)
	nb += 1
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(x1 - x0, h, z1 - z0)
	cs.shape = sh
	cs.position = Vector3((x0 + x1) * 0.5, h * 0.5, (z0 + z1) * 0.5)
	body.add_child(cs)


func _sign(text: String, pos: Vector3, yaw: float, px: int, col: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = px
	l.pixel_size = 0.004
	l.modulate = col
	l.outline_size = 0
	l.position = pos
	l.rotation.y = yaw
	l.shaded = false
	add_child(l)


func _build_shell() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-64.0, -28.0, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 34.0
	sun.light_energy = 0.85
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.07, 0.08, 0.1)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.88, 0.9, 0.94)
	env.ambient_light_energy = 0.46
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var d := half * 2.0
	_vbox(Vector3(d, 0.2, d), Vector3(0.0, -0.1, 0.0), Color(0.62, 0.63, 0.6))
	# piso em xadrez largo: da nocao de velocidade na primeira pessoa
	var tiles := int(ceil(d / 3.0))
	var tw := d / float(tiles)
	for i in tiles:
		for j in tiles:
			if (i + j) % 2 == 0:
				_vbox(Vector3(tw, 0.01, tw), Vector3(-half + (float(i) + 0.5) * tw, 0.004, -half + (float(j) + 0.5) * tw), Color(0.54, 0.56, 0.55), 0.0, false)
	# chao e paredes pra linha de visao (o raio nao pode vazar da sala)
	var floor_cs := CollisionShape3D.new()
	var fsh := BoxShape3D.new()
	fsh.size = Vector3(d + 2.0, 1.0, d + 2.0)
	floor_cs.shape = fsh
	floor_cs.position = Vector3(0.0, -0.5, 0.0)
	body.add_child(floor_cs)
	var lo := Color(0.26, 0.4, 0.55)
	var hi := Color(0.86, 0.85, 0.79)
	var walls := [
		[Vector3(d + 0.6, WALL_H, 0.3), Vector3(0.0, WALL_H * 0.5, -half - 0.15)],
		[Vector3(d + 0.6, WALL_H, 0.3), Vector3(0.0, WALL_H * 0.5, half + 0.15)],
		[Vector3(0.3, WALL_H, d), Vector3(-half - 0.15, WALL_H * 0.5, 0.0)],
		[Vector3(0.3, WALL_H, d), Vector3(half + 0.15, WALL_H * 0.5, 0.0)],
	]
	for w in walls:
		var sz: Vector3 = w[0]
		var ps: Vector3 = w[1]
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = sz
		cs.shape = sh
		cs.position = ps
		body.add_child(cs)
		_vbox(Vector3(sz.x, WALL_H - 1.0, sz.z), Vector3(ps.x, 1.0 + (WALL_H - 1.0) * 0.5, ps.z), hi, 0.0, false)
		_vbox(Vector3(sz.x + 0.02, 1.0, sz.z + 0.02), Vector3(ps.x, 0.5, ps.z), lo, 0.0, false)
		# faixa amarela de "nao encoste"
		_vbox(Vector3(sz.x + 0.04, 0.08, sz.z + 0.04), Vector3(ps.x, 1.03, ps.z), Color(0.95, 0.76, 0.11), 0.0, false)
	_vbox(Vector3(d + 0.6, 0.2, d + 0.6), Vector3(0.0, WALL_H + 0.1, 0.0), Color(0.8, 0.8, 0.78), 0.0, false)
	# luminarias de reparticao (so desenho: a luz de verdade e o "sol" que atravessa o teto)
	var lamp := StandardMaterial3D.new()
	lamp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lamp.albedo_color = Color(1.0, 0.98, 0.9)
	var nl := int(d / 7.0)
	for i in nl:
		for j in nl:
			var mi := MeshInstance3D.new()
			var m := BoxMesh.new()
			m.size = Vector3(2.4, 0.06, 0.5)
			mi.mesh = m
			mi.material_override = lamp
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.position = Vector3(-half + (float(i) + 0.5) * d / float(nl), WALL_H - 0.03, -half + (float(j) + 0.5) * d / float(nl))
			add_child(mi)
	# placas nas quatro paredes
	var ink := Color(0.11, 0.115, 0.125)
	_sign("POSTO DE RECADASTRAMENTO FACIAL", Vector3(0.0, 2.75, -half + 0.02), 0.0, 150, ink)
	_sign("PROPOSTA 0842  -  EM HOMOLOGACAO", Vector3(0.0, 2.3, -half + 0.02), 0.0, 64, Color(0.85, 0.14, 0.1))
	_sign(SIGNS[_rng.randi() % SIGNS.size()], Vector3(0.0, 2.5, half - 0.02), PI, 110, ink)
	_sign(SIGNS[_rng.randi() % SIGNS.size()], Vector3(-half + 0.02, 2.5, 0.0), PI * 0.5, 110, ink)
	_sign(SIGNS[_rng.randi() % SIGNS.size()], Vector3(half - 0.02, 2.5, 0.0), -PI * 0.5, 110, ink)


func _free_rect(r: Rect2, margin: float) -> bool:
	var g := r.grow(margin)
	if g.position.x < -half + 1.3 or g.end.x > half - 1.3 or g.position.y < -half + 1.3 or g.end.y > half - 1.3:
		return false
	for p in _pieces:
		var q: Rect2 = p
		if q.intersects(g):
			return false
	return true


# Sorteia as pecas numa grade de 4 m e espelha cada uma pelo centro (x, z) -> (-x, -z):
# ninguem nasce do lado "bom" da sala.
func _place_pieces() -> void:
	var step := 4.0
	var n := int(floor((half - 1.6) / step))
	var kinds := ["biombo", "biombo", "biombo", "balcao", "balcao", "pilar", "arquivo", "cabine", "bancos", "vazio"]
	for iz in range(0, n + 1):
		for ix in range(-n, n + 1):
			if iz == 0 and ix <= 0:
				continue      # metade de la vem do espelho; o centro fica livre (pracinha)
			var kind: String = kinds[_rng.randi() % kinds.size()]
			var c := Vector2(float(ix) * step + _rng.randf_range(-0.45, 0.45), float(iz) * step + _rng.randf_range(-0.45, 0.45))
			var turn := _rng.randi() % 4
			if kind == "vazio":
				continue
			var ext := _extent(kind, turn)
			var r := Rect2(c - ext * 0.5, ext)
			var r2 := Rect2(-c - ext * 0.5, ext)
			if not _free_rect(r, 1.15) or not _free_rect(r2, 1.15) or r.grow(1.15).intersects(r2):
				continue
			_pieces.append(r)
			_pieces.append(r2)
			_piece(kind, c, turn)
			_piece(kind, -c, (turn + 2) % 4)


func _extent(kind: String, turn: int) -> Vector2:
	var e := Vector2(1.0, 1.0)
	match kind:
		"biombo":
			e = Vector2(2.8, 0.16)
		"balcao":
			e = Vector2(2.4, 0.8)
		"pilar":
			e = Vector2(0.7, 0.7)
		"arquivo":
			e = Vector2(1.3, 0.55)
		"cabine":
			e = Vector2(1.7, 1.7)
		"bancos":
			e = Vector2(2.2, 0.5)
	return Vector2(e.y, e.x) if turn % 2 == 1 else e


func _piece(kind: String, c: Vector2, turn: int) -> void:
	var e := _extent(kind, turn)
	var x0 := c.x - e.x * 0.5
	var z0 := c.y - e.y * 0.5
	var x1 := c.x + e.x * 0.5
	var z1 := c.y + e.y * 0.5
	var along_x := turn % 2 == 0
	match kind:
		"biombo":
			_solid(x0, z0, x1, z1, BIOMBO_H)
			_vbox(Vector3(e.x, BIOMBO_H - 0.12, e.y), Vector3(c.x, 0.12 + (BIOMBO_H - 0.12) * 0.5, c.y), Color(0.55, 0.62, 0.66), Estilo.W_PROP)
			# pezinhos e moldura: sem isso o biombo parece uma parede solta
			for s in [-1.0, 1.0]:
				var off: float = (e.x if along_x else e.y) * 0.5 - 0.2
				var fp := Vector3(c.x + (off * s if along_x else 0.0), 0.06, c.y + (0.0 if along_x else off * s))
				_vbox(Vector3(0.14 if along_x else 0.6, 0.12, 0.6 if along_x else 0.14), fp, Color(0.2, 0.21, 0.24))
			_vbox(Vector3(e.x + 0.04, 0.1, e.y + 0.04), Vector3(c.x, BIOMBO_H + 0.02, c.y), Color(0.2, 0.21, 0.24))
		"balcao":
			_solid(x0, z0, x1, z1, BALCAO_H)
			_vbox(Vector3(e.x, BALCAO_H - 0.08, e.y), Vector3(c.x, (BALCAO_H - 0.08) * 0.5, c.y), Color(0.63, 0.46, 0.3), Estilo.W_PROP)
			_vbox(Vector3(e.x + 0.12, 0.08, e.y + 0.12), Vector3(c.x, BALCAO_H - 0.04, c.y), Color(0.87, 0.85, 0.8), Estilo.W_PROP)
		"pilar":
			_solid(x0, z0, x1, z1, WALL_H)
			_vbox(Vector3(e.x, WALL_H, e.y), Vector3(c.x, WALL_H * 0.5, c.y), Color(0.82, 0.8, 0.74), Estilo.W_BIG)
			_vbox(Vector3(e.x + 0.03, 1.0, e.y + 0.03), Vector3(c.x, 0.5, c.y), Color(0.26, 0.4, 0.55))
		"arquivo":
			_solid(x0, z0, x1, z1, ARQ_H)
			_vbox(Vector3(e.x, ARQ_H, e.y), Vector3(c.x, ARQ_H * 0.5, c.y), Color(0.45, 0.5, 0.47), Estilo.W_PROP)
			# gavetas: duas colunas de frentes claras nos dois lados compridos
			for k in 2:
				for g in 3:
					var along: float = (float(k) - 0.5) * 0.62
					for side in [-1.0, 1.0]:
						var dp := Vector3(c.x + (along if along_x else side * (e.x * 0.5 + 0.005)), 0.25 + float(g) * 0.42, c.y + (side * (e.y * 0.5 + 0.005) if along_x else along))
						var ds := Vector3(0.5 if along_x else 0.02, 0.34, 0.02 if along_x else 0.5)
						_vbox(ds, dp, Color(0.56, 0.61, 0.58), 0.0, false)
		"bancos":
			_solid(x0, z0, x1, z1, BANCO_H)
			_vbox(Vector3(e.x, 0.1, e.y), Vector3(c.x, BANCO_H - 0.05, c.y), Color(0.2, 0.36, 0.62), Estilo.W_PROP)
			for s in [-1.0, 1.0]:
				var lp := Vector3(c.x + ((e.x * 0.5 - 0.15) * s if along_x else 0.0), (BANCO_H - 0.1) * 0.5, c.y + (0.0 if along_x else (e.y * 0.5 - 0.15) * s))
				_vbox(Vector3(0.1 if along_x else 0.4, BANCO_H - 0.1, 0.4 if along_x else 0.1), lp, Color(0.2, 0.21, 0.24))
		"cabine":
			# cabine de foto: tres paredes finas em U (a boca fica pro lado `turn`), cortina e banquinho
			var t := 0.12
			var col := Color(0.78, 0.2, 0.2)
			var walls: Array = []
			if turn != 0:
				walls.append([x0, z0, x1, z0 + t])
			if turn != 2:
				walls.append([x0, z1 - t, x1, z1])
			if turn != 1:
				walls.append([x1 - t, z0, x1, z1])
			if turn != 3:
				walls.append([x0, z0, x0 + t, z1])
			for w in walls:
				_solid(w[0], w[1], w[2], w[3], BIOMBO_H)
				_vbox(Vector3(w[2] - w[0], BIOMBO_H, w[3] - w[1]), Vector3((w[0] + w[2]) * 0.5, BIOMBO_H * 0.5, (w[1] + w[3]) * 0.5), col, Estilo.W_PROP)
			_vbox(Vector3(e.x + 0.06, 0.34, e.y + 0.06), Vector3(c.x, BIOMBO_H + 0.17, c.y), Color(0.95, 0.76, 0.11), Estilo.W_PROP)
			_vbox(Vector3(0.36, 0.4, 0.36), Vector3(c.x, 0.2, c.y), Color(0.2, 0.21, 0.24), 0.0, false)
			var yaw: float = [PI, PI * 0.5, 0.0, -PI * 0.5][turn]
			var out: Vector2 = [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)][turn]
			_sign("FOTO 3X4", Vector3(c.x + out.x * (e.x * 0.5 + 0.045), BIOMBO_H + 0.17, c.y + out.y * (e.y * 0.5 + 0.045)), yaw, 70, Color(0.11, 0.115, 0.125))


func _build_buckets() -> void:
	buckets.clear()
	for i in nb:
		var ax := int(floor((bx0[i] - 0.6) / BUCKET))
		var bxn := int(floor((bx1[i] + 0.6) / BUCKET))
		var az := int(floor((bz0[i] - 0.6) / BUCKET))
		var bzn := int(floor((bz1[i] + 0.6) / BUCKET))
		for gx in range(ax, bxn + 1):
			for gz in range(az, bzn + 1):
				var key := Vector2i(gx, gz)
				if not buckets.has(key):
					buckets[key] = PackedInt32Array()
				var arr: PackedInt32Array = buckets[key]
				arr.append(i)
				buckets[key] = arr


func _build_grid() -> void:
	gw = int(ceil(half * 2.0 / CELL))
	grid = AStarGrid2D.new()
	grid.region = Rect2i(0, 0, gw, gw)
	grid.cell_size = Vector2(CELL, CELL)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	var pad := 0.42
	for gx in gw:
		for gz in gw:
			var x := -half + (float(gx) + 0.5) * CELL
			var z := -half + (float(gz) + 0.5) * CELL
			var solid := absf(x) > half - 0.45 or absf(z) > half - 0.45
			if not solid:
				var key := Vector2i(int(floor(x / BUCKET)), int(floor(z / BUCKET)))
				if buckets.has(key):
					var arr: PackedInt32Array = buckets[key]
					for i in arr:
						if x > bx0[i] - pad and x < bx1[i] + pad and z > bz0[i] - pad and z < bz1[i] + pad:
							solid = true
							break
			if solid:
				grid.set_point_solid(Vector2i(gx, gz), true)


# Nascem em roda, perto da parede e DE FRENTE PRA ELA (de costas pro meio): todo mundo comeca
# com o rosto escondido, e a rodada abre com a sala inteira virando ao mesmo tempo.
func _make_spawns(n: int) -> void:
	spawns.clear()
	var r := half - 1.5
	for i in n:
		var a := TAU * (float(i) + 0.5) / float(n)
		# na borda do quadrado, nao de um circulo: aproveita os cantos
		var dir := Vector2(cos(a), sin(a))
		var k := r / maxf(absf(dir.x), absf(dir.y))
		var p := free_near(Vector3(dir.x * k, 0.0, dir.y * k))
		var yaw := atan2(-dir.x, -dir.y)     # olhando pra fora
		spawns.append([p, yaw])


# ---------------------------------------------------------------- consultas

func cell_of(p: Vector3) -> Vector2i:
	return Vector2i(clampi(int(floor((p.x + half) / CELL)), 0, gw - 1), clampi(int(floor((p.z + half) / CELL)), 0, gw - 1))


func cell_pos(c: Vector2i) -> Vector3:
	return Vector3(-half + (float(c.x) + 0.5) * CELL, 0.0, -half + (float(c.y) + 0.5) * CELL)


func free_cell(c: Vector2i) -> Vector2i:
	if not grid.is_point_solid(c):
		return c
	for ring in range(1, 8):
		for dx in range(-ring, ring + 1):
			for dz in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dz)) != ring:
					continue
				var q := Vector2i(c.x + dx, c.y + dz)
				if q.x >= 0 and q.y >= 0 and q.x < gw and q.y < gw and not grid.is_point_solid(q):
					return q
	return c


func free_near(p: Vector3) -> Vector3:
	return cell_pos(free_cell(cell_of(p)))


func random_free(rng: RandomNumberGenerator) -> Vector3:
	for i in 30:
		var c := Vector2i(rng.randi() % gw, rng.randi() % gw)
		if not grid.is_point_solid(c):
			return cell_pos(c)
	return Vector3.ZERO


# Caminho pelo chao (lista de pontos). Vazio se nao tem.
func path(from: Vector3, to: Vector3) -> Array:
	var a := free_cell(cell_of(from))
	var b := free_cell(cell_of(to))
	var ids := grid.get_id_path(a, b)
	var out: Array = []
	for id in ids:
		out.append(cell_pos(id))
	return out


# Altura do chao embaixo do ponto: 0, ou o tampo da caixa em que o pe ja esta em cima.
func ground(x: float, z: float, feet: float, r: float) -> float:
	var g := 0.0
	var key := Vector2i(int(floor(x / BUCKET)), int(floor(z / BUCKET)))
	if buckets.has(key):
		var arr: PackedInt32Array = buckets[key]
		var e := r * 0.6
		for i in arr:
			var h := bh[i]
			if h > g and h <= feet + TOP_EPS and x > bx0[i] - e and x < bx1[i] + e and z > bz0[i] - e and z < bz1[i] + e:
				g = h
	return g


# Tira o circulo (raio r, pe na altura `feet`) de dentro das caixas mais altas que o pe e das paredes.
func push_out(p: Vector3, r: float, feet: float) -> Vector3:
	var lim := half - r
	p.x = clampf(p.x, -lim, lim)
	p.z = clampf(p.z, -lim, lim)
	var key := Vector2i(int(floor(p.x / BUCKET)), int(floor(p.z / BUCKET)))
	if not buckets.has(key):
		return p
	var arr: PackedInt32Array = buckets[key]
	for i in arr:
		if feet >= bh[i] - TOP_EPS:
			continue
		var cx := clampf(p.x, bx0[i], bx1[i])
		var cz := clampf(p.z, bz0[i], bz1[i])
		var dx := p.x - cx
		var dz := p.z - cz
		var d2 := dx * dx + dz * dz
		if d2 >= r * r:
			continue
		if d2 > 0.000001:
			var d := sqrt(d2)
			p.x = cx + dx / d * r
			p.z = cz + dz / d * r
		else:
			# o centro entrou na caixa: sai pelo lado mais perto
			var l := p.x - bx0[i]
			var rr := bx1[i] - p.x
			var n := p.z - bz0[i]
			var f := bz1[i] - p.z
			var m := minf(minf(l, rr), minf(n, f))
			if m == l:
				p.x = bx0[i] - r
			elif m == rr:
				p.x = bx1[i] + r
			elif m == n:
				p.z = bz0[i] - r
			else:
				p.z = bz1[i] + r
	return p


# Da pra ver b a partir de a? (raio da fisica: so o cenario tem corpo, os bonecos nao)
func los(a: Vector3, b: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	if space == null:
		return true
	if _q == null:
		_q = PhysicsRayQueryParameters3D.create(a, b, 1)     # um so, reaproveitado: nada de alocar por pergunta
	_q.from = a
	_q.to = b
	return space.intersect_ray(_q).is_empty()
