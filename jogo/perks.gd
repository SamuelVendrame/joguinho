extends Node3D
# Perks (power-ups) da pista. Este no e filho de Main com o nome fixo "Perks".
# O host decide quem pegou o que; o cliente so mostra.
# As funcoes "static" sao chamadas pelo player.gd e mexem na fisica do jogador.

const Shapes = preload("res://shapes.gd")
const Estilo = preload("res://estilo.gd")

# ---- Tipos ----
const NONE := 0
const SHIELD := 1    # super resistencia
const SLIDE := 2     # deslize
const BOOST := 3     # boost
const JUMP := 4      # super pulo
const TRACTOR := 5   # trator
const FIREWORK := 6  # foguete: dashzao pra cima
const TYPE_COUNT := 6
const NAMES := ["", "SUPER RESISTENCIA", "DESLIZE", "BOOST", "SUPER PULO", "TRATOR", "FOGUETE"]
const TIPS := ["", "nada te derruba  |  pernada vira DASH", "a cadeira desliza sem atrito", "extintor turbinado e tanque infinito", "gravidade fraca: voe por cima de tudo", "pesadao: sai empurrando tudo", "levantada pra cima: la no alto voce controla normal"]
const COLORS := [Color(1, 1, 1), Color(0.25, 0.55, 1.0), Color(0.3, 0.95, 0.95), Color(1.0, 0.5, 0.1), Color(0.35, 0.9, 0.3), Color(0.7, 0.35, 0.95), Color(1.0, 0.25, 0.4)]

# ---- Numeros para brincar ----
const SHIELD_TIME := 5.0         # duracao da super resistencia (s)
const SHIELD_UPRIGHT_K := 1800.0 # forca que segura a cadeira em pe durante o perk
const SHIELD_UPRIGHT_DAMP := 140.0
const SHIELD_SNAP := 0.75        # mais tombada que isso: endireita na hora
const SHIELD_BLAST_PUSH := 120.0 # tiro de escopeta so empurra
const DASH_PUSH := 260.0         # forca do dash (pernada durante a super resistencia)
const DASH_LIFT := 15.0
const DASH_COOLDOWN := 0.35      # tempo entre dashes (s)
const SLIDE_TIME := 6.0          # duracao do deslize (s)
const SLIDE_FRICTION := 0.0      # atrito durante o deslize
const SLIDE_DAMP := 0.0          # amortecimento durante o deslize (substitui o padrao do motor)
const BOOST_TIME := 4.0          # duracao do extintor turbinado (s)
const BOOST_KICK := 220.0        # tranco imediato pra frente
const BOOST_THRUST := 1.5        # multiplicador do extintor
const JUMP_TIME := 4.0           # duracao da gravidade fraca (s)
const JUMP_UP := 220.0           # impulso pra cima
const JUMP_FWD := 80.0           # impulso pra frente
const JUMP_GRAVITY := 0.5        # fracao da gravidade durante o perk
const TRACTOR_TIME := 6.0        # duracao do trator (s)
const TRACTOR_MASS := 4.0        # quantas vezes mais pesado
const FIRE_TIME := 1.2           # so o tempo do rastro de faisca (s); o foguete nao muda mais nada
const FIRE_UP := 300.0           # levantada pra cima (300 = uns 8 m de altura)
const PERK_SPACING := 35.0       # um perk a cada tantos metros de pista
const PERK_SKIP_START := 15.0    # sem perk nos primeiros metros
const PERK_SKIP_END := 25.0      # nem nos ultimos
const PERK_LANE := 6.5           # ate onde o perk pode ficar pro lado
const PERK_RADIUS := 2.0         # distancia pra pegar
const PERK_RESPAWN := 10.0       # tempo pro perk reaparecer (s)
const PERK_SEED := 4242
const ICON_SCALE := 1.25         # tamanho dos icones dos perks na pista
const ICON_GLOW := 0.45          # brilho proprio dos icones (0 = so a luz do sol; 1.2 = como era antes, sem sombra)
const ICON_OUTLINE := 0.035      # espessura do contorno preto dos icones (m)
const MAX_SPOTS := 60            # limite da mascara de rede

var main
var spots: Array = []            # {node, type, active, timer}
var hud: Label
var ding: AudioStreamPlayer
var send_t := 0.0
var last_mask := -1
var heard_perk := 0
var heard_time := 0.0
var fw_prev := {}                # jogador -> estava voando de foguete


# ================================================================ efeitos no jogador
# (p e um no do player.gd)

static func duration(type: int) -> float:
	match type:
		SHIELD:
			return SHIELD_TIME
		SLIDE:
			return SLIDE_TIME
		BOOST:
			return BOOST_TIME
		JUMP:
			return JUMP_TIME
		TRACTOR:
			return TRACTOR_TIME
		FIREWORK:
			return FIRE_TIME
	return 0.0


# Tira qualquer perk e devolve a fisica normal da cadeira.
static func clear(p) -> void:
	p.perk = NONE
	p.perk_time = 0.0
	if p.chair == null:
		return
	p.chair.physics_material_override.friction = p.CHAIR_FRICTION
	p.chair.gravity_scale = 1.0
	p.chair.mass = 20.0
	p.chair.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	if p.seated:
		p.chair.linear_damp = p.CHAIR_DAMP


# Da um perk pro jogador (substitui o que ele tinha).
static func apply(p, type: int) -> void:
	clear(p)
	p.perk = type
	p.perk_time = duration(type)
	var fwd: Vector3 = -p.chair.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.05:
		fwd = Vector3(0.0, 0.0, -1.0)
	fwd = fwd.normalized()
	match type:
		SLIDE:
			p.chair.physics_material_override.friction = SLIDE_FRICTION
			# REPLACE tira tambem o amortecimento padrao do motor (0.1), senao ainda freia
			p.chair.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
			p.chair.linear_damp = SLIDE_DAMP
		BOOST:
			p.fuel = 100.0
			p.chair.apply_central_impulse(fwd * BOOST_KICK)
			p.grace = maxf(p.grace, 0.4)
		JUMP:
			p.chair.gravity_scale = JUMP_GRAVITY
			p.chair.apply_central_impulse(Vector3.UP * JUMP_UP + fwd * JUMP_FWD)
			p.grace = maxf(p.grace, 0.5)
		TRACTOR:
			p.chair.mass = 20.0 * TRACTOR_MASS
		FIREWORK:
			# So uma levantada: sobe e pronto. Gravidade, velocidade pra frente e controles
			# ficam exatamente como estavam, entao da pra pilotar normal la em cima.
			p.chair.apply_central_impulse(Vector3.UP * FIRE_UP)
			p.grace = maxf(p.grace, 0.6)
			p.ext_impulse = 0.5


# Roda todo tick de fisica no host/local.
static func tick(p, delta: float) -> void:
	if p.perk == NONE:
		return
	p.perk_time -= delta
	if p.perk_time <= 0.0:
		clear(p)
		return
	if not p.seated:
		return
	if p.perk == SLIDE:
		p.chair.linear_damp = SLIDE_DAMP  # reseat() devolve o valor normal; aqui volta o do perk
	elif p.perk == SHIELD:
		_hold_upright(p)


# Super resistencia: cadeira sempre em pe, alinhada ao chao.
static func _hold_upright(p) -> void:
	var chair: RigidBody3D = p.chair
	var target_up := Vector3.UP
	var from := chair.global_position + Vector3.UP * 0.5
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 3.0)
	q.exclude = [chair.get_rid()]
	var hit := chair.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var n: Vector3 = hit["normal"]
		if n.y > 0.6:
			target_up = n
	var up := chair.global_transform.basis.y
	if up.dot(target_up) < SHIELD_SNAP:
		# tombou demais: endireita na hora, mantendo pra onde estava virada
		var fwd := -chair.global_transform.basis.z
		fwd = fwd - target_up * fwd.dot(target_up)
		if fwd.length() < 0.05:
			fwd = Vector3(0.0, 0.0, -1.0) - target_up * Vector3(0.0, 0.0, -1.0).dot(target_up)
		fwd = fwd.normalized()
		var right := fwd.cross(target_up).normalized()
		chair.global_transform = Transform3D(Basis(right, target_up, -fwd), chair.global_position + Vector3.UP * 0.15)
		var w0 := chair.angular_velocity
		chair.angular_velocity = target_up * w0.dot(target_up)
		p.tipped_time = 0.0
		return
	var w := chair.angular_velocity
	var w_tilt := w - up * w.dot(up)
	chair.apply_torque(up.cross(target_up) * SHIELD_UPRIGHT_K - w_tilt * SHIELD_UPRIGHT_DAMP)


# Com super resistencia nada ejeta o boneco.
static func immune(p) -> bool:
	return p.perk == SHIELD


# Tiro de escopeta em quem tem super resistencia: so empurra. Devolve true se absorveu.
static func absorb_blast(p, dir: Vector3) -> bool:
	if p.perk != SHIELD or not p.seated:
		return false
	p.chair.apply_central_impulse(dir * SHIELD_BLAST_PUSH)
	p.grace = maxf(p.grace, 0.4)
	return true


# Pernada durante a super resistencia vira dash. Devolve true se fez o dash.
static func dash(p) -> bool:
	if p.perk != SHIELD:
		return false
	p.kick_cd = DASH_COOLDOWN
	p.kick_anim = p.KICK_ANIM
	var fwd: Vector3 = -p.chair.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.05:
		fwd = Vector3(0.0, 0.0, -1.0)
	p.chair.apply_central_impulse(fwd.normalized() * DASH_PUSH + Vector3.UP * DASH_LIFT)
	p.grace = maxf(p.grace, 0.3)
	return true


static func thrust_mult(p) -> float:
	if p.perk == BOOST:
		return BOOST_THRUST
	if p.perk == TRACTOR:
		return TRACTOR_MASS  # mais pesado, mas acelera igual
	return 1.0


static func fuel_mult(p) -> float:
	return 0.0 if p.perk == BOOST else 1.0


# ================================================================ pickups na pista

func _ready() -> void:
	main = get_parent()
	_build_spots()
	_build_hud()
	_build_sound()


# Espalha os perks pela distancia ao longo da pista (nao depende de quantos trechos ela tem).
func _build_spots() -> void:
	var segs: Array = main.segs
	if segs.is_empty():
		return
	var total := 0.0
	for s in segs:
		var a: Vector3 = s["start"]
		var b: Vector3 = s["end"]
		total += a.distance_to(b)
	var rng := RandomNumberGenerator.new()
	rng.seed = PERK_SEED
	var order: Array = [SHIELD, BOOST, FIREWORK, SLIDE, JUMP, TRACTOR]
	var dist := PERK_SKIP_START
	var n := 0
	while dist < total - PERK_SKIP_END and spots.size() < MAX_SPOTS:
		var type: int = order[n % TYPE_COUNT]
		var x := rng.randf_range(-PERK_LANE, PERK_LANE)
		var node := Node3D.new()
		add_child(node)
		node.global_position = _point_at(dist) + Vector3(x, 1.1, 0.0)
		_pickup_model(node, type)
		spots.append({"node": node, "type": type, "active": true, "timer": 0.0})
		n += 1
		if n % TYPE_COUNT == 0:
			# embaralha a ordem a cada rodada, com a mesma semente em todo mundo
			for i in range(order.size() - 1, 0, -1):
				var j := rng.randi_range(0, i)
				var tmp = order[i]
				order[i] = order[j]
				order[j] = tmp
		dist += PERK_SPACING


func _point_at(dist: float) -> Vector3:
	var left := dist
	for s in main.segs:
		var a: Vector3 = s["start"]
		var b: Vector3 = s["end"]
		var length := a.distance_to(b)
		if left <= length:
			return a.lerp(b, left / maxf(length, 0.001))
		left -= length
	var last: Vector3 = main.segs[main.segs.size() - 1]["end"]
	return last


# Cor de desenho animado com um pouco de brilho proprio (estilo.gd).
func _glow(col: Color) -> StandardMaterial3D:
	return Estilo.toon_glow(col, ICON_GLOW)


func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, col: Color, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _glow(col)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	Estilo.outline(mi, ICON_OUTLINE)
	return mi


# Cada tipo tem cor e forma proprias; o disco embaixo e branco (o da escopeta e amarelo).
func _pickup_model(node: Node3D, type: int) -> void:
	var col: Color = COLORS[type]
	var disc := CylinderMesh.new()
	disc.top_radius = 0.9
	disc.bottom_radius = 0.9
	disc.height = 0.05
	var base := Estilo.no_outline(_mesh(node, disc, Vector3(0.0, -0.9, 0.0), Color(0.95, 0.95, 1.0)))
	base.material_override.disable_receive_shadows = false  # o disco do chao mostra a sombra do icone
	var ring := TorusMesh.new()
	ring.inner_radius = 0.8
	ring.outer_radius = 0.95
	ring.rings = 40
	ring.ring_segments = 8
	_mesh(node, ring, Vector3(0.0, -0.85, 0.0), col)
	var icon := Node3D.new()
	icon.scale = Vector3.ONE * ICON_SCALE
	node.add_child(icon)
	var white := Color(1.0, 1.0, 1.0)
	var dark := Color(0.12, 0.12, 0.16)
	match type:
		SHIELD:
			# escudo de verdade: disco azul de frente, borda branca e uma cruz no meio
			_cyl(icon, 0.58, 0.58, 0.1, Vector3.ZERO, white, Vector3(PI / 2.0, 0.0, 0.0))
			_cyl(icon, 0.5, 0.5, 0.14, Vector3.ZERO, col, Vector3(PI / 2.0, 0.0, 0.0))
			for side in [-1.0, 1.0]:
				var sf: float = side
				# a cruz fica colada no disco: contorno em placa colada vira risco solto, entao sem
				Estilo.no_outline(_box(icon, Vector3(0.16, 0.6, 0.05), Vector3(0.0, 0.0, 0.08 * sf), white))
				Estilo.no_outline(_box(icon, Vector3(0.6, 0.16, 0.05), Vector3(0.0, 0.0, 0.08 * sf), white))
		SLIDE:
			# casca de banana: o simbolo universal de escorregar
			var yellow := Color(1.0, 0.88, 0.2)
			_cyl(icon, 0.07, 0.11, 0.28, Vector3(0.0, 0.32, 0.0), Color(0.45, 0.32, 0.12))
			_ball(icon, 0.2, Vector3(0.0, 0.12, 0.0), yellow)
			for k in 4:
				var a := float(k) * TAU / 4.0 + 0.4
				var petal := _box(icon, Vector3(0.24, 0.07, 0.62), Vector3(sin(a) * 0.3, -0.12, cos(a) * 0.3), yellow, Vector3(0.75, a, 0.0))
				Estilo.no_outline(_box(petal, Vector3(0.16, 0.02, 0.5), Vector3(0.0, 0.045, 0.0), Color(1.0, 0.97, 0.75)))
		BOOST:
			# raio: tres pedacos em ziguezague
			var bolt := Color(1.0, 0.8, 0.1)
			_box(icon, Vector3(0.3, 0.55, 0.14), Vector3(0.12, 0.4, 0.0), bolt, Vector3(0.0, 0.0, -0.45))
			_box(icon, Vector3(0.62, 0.2, 0.14), Vector3(0.0, 0.04, 0.0), bolt, Vector3(0.0, 0.0, 0.25))
			_box(icon, Vector3(0.3, 0.6, 0.14), Vector3(-0.12, -0.36, 0.0), bolt, Vector3(0.0, 0.0, -0.45))
			_cyl(icon, 0.0, 0.2, 0.3, Vector3(-0.27, -0.72, 0.0), col, Vector3(0.0, 0.0, PI - 0.45))
		JUMP:
			# mola entre duas placas, com uma seta apontando pra cima
			_cyl(icon, 0.45, 0.45, 0.08, Vector3(0.0, -0.55, 0.0), dark)
			for k in 4:
				var t := TorusMesh.new()
				t.inner_radius = 0.2
				t.outer_radius = 0.36
				t.rings = 24
				t.ring_segments = 10
				_mesh(icon, t, Vector3(0.0, -0.42 + float(k) * 0.2, 0.0), col, Vector3(0.12 if k % 2 == 0 else -0.12, 0.0, 0.0))
			_cyl(icon, 0.4, 0.4, 0.08, Vector3(0.0, 0.34, 0.0), dark)
			_cyl(icon, 0.0, 0.26, 0.34, Vector3(0.0, 0.62, 0.0), white)
		TRACTOR:
			# peso de academia: bloco que afina pra cima, alca e etiqueta
			_cyl(icon, 0.34, 0.56, 0.75, Vector3(0.0, -0.15, 0.0), col.darkened(0.25))
			var handle := TorusMesh.new()
			handle.inner_radius = 0.16
			handle.outer_radius = 0.26
			handle.rings = 20
			handle.ring_segments = 10
			_mesh(icon, handle, Vector3(0.0, 0.36, 0.0), dark, Vector3(PI / 2.0, 0.0, 0.0))
			for side in [-1.0, 1.0]:
				var sf2: float = side
				_box(icon, Vector3(0.46, 0.2, 0.04), Vector3(0.0, -0.12, 0.47 * sf2), white, Vector3(-0.28 * sf2, 0.0, 0.0))
		FIREWORK:
			# rojao: tubo, ponta, aletas, vareta e a faisca do pavio
			_cyl(icon, 0.2, 0.2, 0.75, Vector3(0.0, 0.1, 0.0), col)
			_cyl(icon, 0.21, 0.21, 0.12, Vector3(0.0, 0.2, 0.0), white)
			_cyl(icon, 0.0, 0.25, 0.4, Vector3(0.0, 0.67, 0.0), Color(1.0, 0.85, 0.15))
			for k in 3:
				var fa := float(k) * TAU / 3.0
				_box(icon, Vector3(0.04, 0.3, 0.22), Vector3(sin(fa) * 0.27, -0.2, cos(fa) * 0.27), dark, Vector3(0.0, fa, 0.0))
			_box(icon, Vector3(0.04, 0.8, 0.04), Vector3(0.14, -0.62, 0.0), Color(0.6, 0.45, 0.25))
			_ball(icon, 0.09, Vector3(0.0, -0.36, 0.0), Color(1.0, 0.6, 0.1))


func _cyl(parent: Node3D, r_top: float, r_bottom: float, h: float, pos: Vector3, col: Color, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bottom
	c.height = h
	c.radial_segments = 20
	c.rings = 1
	return _mesh(parent, c, pos, col, rot)


func _box(parent: Node3D, size: Vector3, pos: Vector3, col: Color, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _mesh(parent, b, pos, col, rot)


func _ball(parent: Node3D, r: float, pos: Vector3, col: Color) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 16
	s.rings = 8
	return _mesh(parent, s, pos, col)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.anchor_left = 0.0
	hud.anchor_right = 1.0
	hud.anchor_top = 1.0
	hud.anchor_bottom = 1.0
	hud.offset_top = -140.0
	hud.offset_bottom = -100.0
	hud.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_theme_font_size_override("font_size", 26)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 8)
	layer.add_child(hud)


# Som de pegar perk, gerado por codigo: duas notas subindo.
func _build_sound() -> void:
	var rate := 22050
	var n := rate * 30 / 100
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / float(rate)
		var f := 660.0 if t < 0.1 else 990.0
		var s := sin(t * TAU * f) * 0.5 * exp(-t * 7.0)
		data.encode_s16(i * 2, int(s * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	ding = AudioStreamPlayer.new()
	ding.stream = wav
	add_child(ding)


# R (reiniciar) ou sair do online: tudo volta ao comeco.
func reset() -> void:
	for sp in spots:
		sp["active"] = true
		sp["timer"] = 0.0
		var node: Node3D = sp["node"]
		node.visible = true
	for p in main.players:
		if is_instance_valid(p):
			clear(p)
	last_mask = -1
	heard_perk = 0
	heard_time = 0.0


func _process(delta: float) -> void:
	var is_client: bool = main.net_mode == "client"
	for sp in spots:
		var node: Node3D = sp["node"]
		node.rotate_y(delta * 2.5)
		if is_client:
			continue
		if not sp["active"]:
			sp["timer"] -= delta
			if sp["timer"] <= 0.0:
				sp["active"] = true
		elif main.state == main.RACE:
			for p in main.players:
				if p.gone or not p.seated or not p.active:
					continue
				var cp: Vector3 = p.chair.global_position
				if cp.distance_to(node.global_position) < PERK_RADIUS:
					apply(p, sp["type"])
					sp["active"] = false
					sp["timer"] = PERK_RESPAWN
					break
		node.visible = sp["active"]

	if main.net_mode == "host":
		_send_mask(delta)
	_update_auras()
	_update_fireworks()
	_update_hud()


# Foguete: rastro de faisca enquanto voa e estouro colorido quando acaba (em todas as maquinas).
func _update_fireworks() -> void:
	for p in main.players:
		if not is_instance_valid(p) or p.chair == null:
			continue
		var flying: bool = p.perk == FIREWORK and p.seated
		var was: bool = fw_prev.get(p, false)
		var trail: CPUParticles3D = null
		if p.chair.has_meta("fw_trail"):
			trail = p.chair.get_meta("fw_trail")
		if flying and trail == null:
			trail = _sparks(60, 0.5, Color(1.0, 0.8, 0.3))
			trail.one_shot = false
			trail.explosiveness = 0.0
			trail.direction = Vector3.DOWN
			trail.spread = 25.0
			trail.initial_velocity_min = 4.0
			trail.initial_velocity_max = 9.0
			p.chair.add_child(trail)
			trail.position = Vector3(0.0, 0.1, 0.0)
			p.chair.set_meta("fw_trail", trail)
		if trail != null:
			trail.emitting = flying
		if flying and not was and main.sounds != null:
			main.sounds.play("foguete", p.chair.global_position)
		if was and not flying:
			burst(p.chair.global_position + Vector3.UP)
		fw_prev[p] = flying


func _sparks(amount: int, life: float, col: Color) -> CPUParticles3D:
	var fx := CPUParticles3D.new()
	fx.amount = amount
	fx.lifetime = life
	fx.local_coords = false
	fx.gravity = Vector3(0.0, -6.0, 0.0)
	var m := SphereMesh.new()
	m.radius = 0.08
	m.height = 0.16
	m.radial_segments = 6
	m.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	m.material = mat
	fx.mesh = m
	return fx


# Estouro de fogos: tres cores, pra todo lado.
func burst(pos: Vector3) -> void:
	for col in [Color(1.0, 0.3, 0.4), Color(1.0, 0.9, 0.3), Color(0.3, 0.8, 1.0)]:
		var c: Color = col
		var fx := _sparks(70, 1.1, c)
		fx.one_shot = true
		fx.explosiveness = 1.0
		fx.direction = Vector3.UP
		fx.spread = 180.0
		fx.initial_velocity_min = 6.0
		fx.initial_velocity_max = 15.0
		add_child(fx)
		fx.global_position = pos
		fx.emitting = true
		get_tree().create_timer(2.0).timeout.connect(fx.queue_free)
	if main.sounds != null:
		main.sounds.play("estouro", pos)


func _mask() -> int:
	var m := 0
	for i in spots.size():
		if spots[i]["active"]:
			m |= 1 << i
	return m


# Host: avisa quais perks estao na pista (na hora que muda, e de tempos em tempos por garantia).
func _send_mask(delta: float) -> void:
	if multiplayer.get_peers().is_empty():
		return
	var m := _mask()
	send_t -= delta
	if m != last_mask:
		last_mask = m
		send_t = 1.0
		rpc("net_perk_mask", m)
	elif send_t <= 0.0:
		send_t = 1.0
		rpc("net_perk_mask", m)


@rpc("authority", "call_remote", "reliable")
func net_perk_mask(m: int) -> void:
	if main.net_mode != "client":
		return
	for i in spots.size():
		var on := (m & (1 << i)) != 0
		spots[i]["active"] = on
		var node: Node3D = spots[i]["node"]
		node.visible = on


# Aura colorida em volta da cadeira de quem esta com perk (aparece pra todo mundo).
func _update_auras() -> void:
	for p in main.players:
		if not is_instance_valid(p) or p.chair == null:
			continue
		var aura: MeshInstance3D = null
		if p.chair.has_meta("perk_aura"):
			aura = p.chair.get_meta("perk_aura")
		var show: bool = p.perk != NONE and p.seated and not p.gone
		if not show:
			if aura != null:
				aura.visible = false
			continue
		if aura == null:
			aura = MeshInstance3D.new()
			var s := SphereMesh.new()
			s.radius = 1.15
			s.height = 2.3
			s.radial_segments = 16
			s.rings = 8
			aura.mesh = s
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			aura.material_override = m
			aura.position = Vector3(0.0, 0.85, 0.0)
			p.chair.add_child(aura)
			p.chair.set_meta("perk_aura", aura)
		var col: Color = COLORS[clampi(p.perk, 0, TYPE_COUNT)]
		# pisca no ultimo segundo
		var blink: bool = p.perk_time < 1.0 and fmod(p.perk_time, 0.2) < 0.1
		col.a = 0.08 if blink else 0.28
		var mat: StandardMaterial3D = aura.material_override
		mat.albedo_color = col
		aura.visible = true


func _update_hud() -> void:
	var mp = main._mouse_player()
	if mp == null or not is_instance_valid(mp) or mp.perk == NONE or main.state != main.RACE:
		hud.text = ""
		if mp == null or not is_instance_valid(mp) or mp.perk == NONE:
			heard_perk = 0
			heard_time = 0.0
		return
	var t: int = clampi(mp.perk, 0, TYPE_COUNT)
	# o painel do jogador (hud.gd) ja mostra nome e tempo do perk; aqui fica so a dica, pequena
	hud.text = TIPS[t] if main.get("hud") != null else "%s  %.1fs  |  %s" % [NAMES[t], maxf(mp.perk_time, 0.0), TIPS[t]]
	if main.get("hud") != null:
		hud.add_theme_font_size_override("font_size", 16)
	hud.add_theme_color_override("font_color", COLORS[t])
	# som quando o seu jogador pega um perk (tipo novo, ou o tempo voltou a subir)
	if mp.perk != heard_perk or mp.perk_time > heard_time + 0.5:
		ding.play()
	heard_perk = mp.perk
	heard_time = mp.perk_time
