extends Node3D
# Voluntario do RECADASTRAMENTO FACIAL: o boneco de macacao com uma camera pendurada no peito.
#
# A entrada e separada da simulacao: alguem (teclado, robo ou rede) preenche `cmd` e chama
# step(delta). No cliente os outros bonecos sao marionetes (net_apply + puppet_step) e o seu
# proprio e PREVISTO com o mesmo step(), porque em primeira pessoa nao da pra esperar a rede
# pra andar; reconcile() puxa a previsao pro que o host decidiu.
#
# `pos` e a posicao da simulacao (60 por segundo). `position` (o que aparece na tela) e a
# mistura dos dois ultimos passos, feita em _process: sem isso a 144 Hz a sala inteira treme.

const Voluntario = preload("res://voluntario.gd")
const Estilo = preload("res://estilo.gd")

# ---- numeros de movimento (a sensacao que se quer: resposta na hora, embalo que se guarda) ----
const R := 0.34                # raio do corpo
const EYE := 1.74               # o centro da cabeca do boneco (ele e alto)
const EYE_LOW := 0.9           # agachado ou deslizando
const RUN := 6.5
const CROUCH_SPEED := 2.7
const COVER_SPEED := 3.4       # tampando o rosto
const ACCEL := 11.0            # no chao: chega na velocidade em ~0,1 s
const FRICTION := 8.0
const STOP_SPEED := 2.0        # abaixo disso o atrito freia como se estivesse a essa velocidade (para seco)
const AIR_ACCEL := 16.0        # no ar so da pra ajeitar o rumo; a velocidade que tinha, fica
const AIR_CAP := 1.4
const GRAVITY := 19.0
const JUMP := 6.9              # sobe ~1,25 m: da pra subir no balcao (1,0)
const SLIDE_MIN := 4.6         # precisa estar correndo pra deslizar
const SLIDE_BOOST := 2.8
const SLIDE_FRICTION := 1.15
const SLIDE_END := 2.4
const SLIDE_CD := 0.45
const MAX_SPEED := 11.5
# ---- camera e rosto ----
const SHOT_CD := 1.8           # flash recarregando
const COVER_MAX := 2.6         # segundos com o formulario na cara
const COVER_REGEN := 5.0       # segundos pra encher de novo
const COVER_WAIT := 0.5
const COVER_UNLOCK := 0.35     # esvaziou: so volta a tampar com isso de folego
const PSIU_CD := 3.0
const TAP_CD := 3.0             # cutucao no ombro
const TAP_REACH := 1.8

var sala
var idx := 0
var nome := ""
var human := false
var cfg := {}
var vol: Node3D
var cam_prop: Node3D
var paper: MeshInstance3D
var tag: Label3D
var star: Label3D

var cmd := {}
var events: Array = []
var pos := Vector3.ZERO
var prev_pos := Vector3.ZERO
var vel := Vector3.ZERO
var yaw := 0.0
var pitch := 0.0
var on_floor := true
var sliding := false
var crouching := false
var slide_cd := 0.0
var covering := false
var cover_m := 1.0
var cover_wait := 0.0
var cover_lock := false
var cd := 0.0
var blind_t := 0.0
var psiu_cd := 0.0
var tap_cd := 0.0
var armed := false             # a rodada ja comecou (camera liberada)
var score := 0
var taken := 0                 # quantas vezes foi fotografado
var last_target := -1          # ultimo cadastrado (nao vale repetir em seguida)
var shot_t := 9.0              # tempo desde o ultimo clique (pose e flash)
var land_t := 9.0              # tempo desde o ultimo pouso (camera afunda)
var land_v := 0.0
var end_pose := ""
var low := 0.0                 # 0 em pe .. 1 abaixado (suave, pro olho e pro boneco)
var is_view := false           # e o boneco de quem a camera esta dentro
var ack := 0                   # host: numero do ultimo comando usado
var emote := ""
var emote_t := 0.0
var n_shots := 0               # contagem pros testes

# marionete (cliente)
var puppet := false
var net_pos := Vector3.ZERO
var net_vel := Vector3.ZERO
var net_yaw := 0.0
var net_pitch := 0.0
var net_fresh := true
var hist: Array = []           # previsao: posicao depois de cada comando (anel de 64)
var err_max := 0.0             # maior correcao que o host ja pediu (teste)
var err_sum := 0.0
var err_n := 0


func setup(room, i: int, c: Dictionary, spawn: Array) -> void:
	sala = room
	idx = i
	cfg = c
	nome = str(c.get("name", "?"))
	vol = Voluntario.new()
	add_child(vol)
	vol.build(c)
	# camera fotografica pendurada no peito (o corpo balanca, ela vai junto)
	cam_prop = Node3D.new()
	cam_prop.position = Vector3(0.0, 0.42, 0.23)
	vol.body.add_child(cam_prop)
	_part(cam_prop, Vector3(0.24, 0.16, 0.1), Vector3.ZERO, Color(0.16, 0.17, 0.2), true)
	var lens := MeshInstance3D.new()
	var lm := CylinderMesh.new()
	lm.top_radius = 0.055
	lm.bottom_radius = 0.065
	lm.height = 0.09
	lens.mesh = lm
	lens.rotation.x = PI * 0.5
	lens.position = Vector3(0.0, 0.0, 0.09)
	lens.material_override = Estilo.toon(Color(0.35, 0.37, 0.42), false)
	Estilo.outline(lens, Estilo.W_FINE)
	cam_prop.add_child(lens)
	_part(cam_prop, Vector3(0.1, 0.06, 0.06), Vector3(0.05, 0.11, 0.0), Color(0.9, 0.9, 0.86), true)
	# formulario na frente do rosto (so aparece tampando)
	paper = _part(vol.head, Vector3(0.36, 0.44, 0.012), Vector3(0.0, 0.0, 0.27), Color(0.97, 0.96, 0.93), true)
	paper.visible = false
	for k in 4:
		var ln := _part(paper, Vector3(0.26, 0.018, 0.004), Vector3(0.0, 0.12 - float(k) * 0.08, 0.008), Color(0.2, 0.2, 0.22), false)
		ln.set_meta("sem_contorno", true)
	tag = Label3D.new()
	tag.text = nome
	tag.font_size = 40
	tag.pixel_size = 0.0036
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.outline_size = 10
	tag.modulate = Color(0.97, 0.96, 0.93)
	tag.position.y = 2.1
	add_child(tag)
	star = Label3D.new()
	star.text = "PRIORITARIO  x2"
	star.font_size = 36
	star.pixel_size = 0.0036
	star.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	star.outline_size = 10
	star.modulate = Color(0.95, 0.76, 0.11)
	star.position.y = 2.28
	star.visible = false
	add_child(star)
	pos = spawn[0]
	prev_pos = pos
	position = pos
	yaw = float(spawn[1])
	net_pos = pos
	net_yaw = yaw
	cmd = blank()
	cmd["yaw"] = yaw
	hist.resize(64)
	for k in 64:
		hist[k] = pos


func _part(parent: Node3D, size: Vector3, at: Vector3, col: Color, line: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.position = at
	mi.material_override = Estilo.toon(col, false)
	if line:
		Estilo.outline(mi, Estilo.W_FINE)
	parent.add_child(mi)
	return mi


static func blank() -> Dictionary:
	return {"move": Vector2.ZERO, "jump": false, "duck": false, "cover": false, "shoot": false, "psiu": false, "tap": false, "yaw": 0.0, "pitch": 0.0}


func set_view(on: bool) -> void:
	if is_view == on:
		return
	is_view = on
	vol.set_first_person(on)
	# a camera do peito e o papel sao pecas minhas: somem junto (continuam fazendo sombra)
	_ghost(cam_prop, on)
	_ghost(paper, on)
	tag.visible = not on


func _ghost(n: Node, on: bool) -> void:
	if n is GeometryInstance3D:
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if on else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for c in n.get_children():
		_ghost(c, on)


# ---------------------------------------------------------------- consultas

func forward() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


func view_dir() -> Vector3:
	var cp := cos(pitch)
	return Vector3(-sin(yaw) * cp, sin(pitch), -cos(yaw) * cp)


func eye_h() -> float:
	return lerpf(EYE, EYE_LOW, low)


func eye() -> Vector3:
	return pos + Vector3(0.0, eye_h(), 0.0)


# Centro do rosto (o que a foto precisa enquadrar).
func face() -> Vector3:
	return pos + Vector3(0.0, eye_h(), 0.0)


func flat_speed() -> float:
	return Vector2(vel.x, vel.z).length()


# ---------------------------------------------------------------- simulacao

func step(delta: float) -> void:
	prev_pos = pos
	yaw = float(cmd["yaw"])
	pitch = clampf(float(cmd["pitch"]), -1.45, 1.45)
	cd = maxf(0.0, cd - delta)
	blind_t = maxf(0.0, blind_t - delta)
	psiu_cd = maxf(0.0, psiu_cd - delta)
	tap_cd = maxf(0.0, tap_cd - delta)
	slide_cd = maxf(0.0, slide_cd - delta)
	shot_t += delta
	land_t += delta
	_step_cover(delta)
	_step_move(delta)
	low = move_toward(low, 1.0 if (sliding or crouching) else 0.0, delta * 9.0)
	if armed:
		if bool(cmd["shoot"]) and cd <= 0.0 and not covering:
			cd = SHOT_CD
			shot_t = 0.0
			events.append("foto")
		if bool(cmd["psiu"]) and psiu_cd <= 0.0:
			psiu_cd = PSIU_CD
			events.append("psiu")
		if bool(cmd["tap"]) and tap_cd <= 0.0 and not covering:
			tap_cd = 0.4           # no vazio quase nao custa; se pegar em alguem o jogo poe TAP_CD
			events.append("cutuca")


func _step_cover(delta: float) -> void:
	if cover_lock and cover_m >= COVER_UNLOCK:
		cover_lock = false
	var want: bool = bool(cmd["cover"]) and not cover_lock and cover_m > 0.0
	if want:
		covering = true
		cover_wait = COVER_WAIT
		cover_m = maxf(0.0, cover_m - delta / COVER_MAX)
		if cover_m <= 0.0:
			cover_lock = true
			covering = false
	else:
		covering = false
		cover_wait = maxf(0.0, cover_wait - delta)
		if cover_wait <= 0.0:
			cover_m = minf(1.0, cover_m + delta / COVER_REGEN)


func _step_move(delta: float) -> void:
	var mv: Vector2 = cmd["move"]
	mv = mv.limit_length(1.0)
	var wish := Vector3(mv.x, 0.0, mv.y)
	var duck: bool = bool(cmd["duck"])
	var flat := Vector3(vel.x, 0.0, vel.z)
	var speed := flat.length()
	if on_floor:
		# comeca a deslizar: so correndo, e ganha um empurrao na direcao em que ja ia
		if duck and not sliding and not crouching and speed > SLIDE_MIN and slide_cd <= 0.0:
			sliding = true
			flat = flat.normalized() * minf(speed + SLIDE_BOOST, MAX_SPEED)
			events.append("desliza")
		elif sliding and (not duck or speed < SLIDE_END):
			sliding = false
			slide_cd = SLIDE_CD
		crouching = duck and not sliding
		if bool(cmd["jump"]):
			# pulo sai do deslize e do agachado levando a velocidade (o "embalo")
			vel.y = JUMP
			on_floor = false
			if sliding:
				sliding = false
				slide_cd = SLIDE_CD
			events.append("pulo")
		else:
			var fr := SLIDE_FRICTION if sliding else FRICTION
			var drop := maxf(speed, STOP_SPEED if not sliding else 0.0) * fr * delta
			if speed > 0.0001:
				flat *= maxf(speed - drop, 0.0) / speed
			var top := RUN
			if crouching:
				top = CROUCH_SPEED
			elif covering:
				top = COVER_SPEED
			if sliding:
				# deslizando da pra entortar um pouco o rumo, nao pra acelerar
				flat = _accel(flat, wish, 1.2, 6.0, delta)
			else:
				flat = _accel(flat, wish, top, ACCEL, delta)
	if not on_floor:
		flat = _accel(flat, wish, AIR_CAP, AIR_ACCEL, delta)
		vel.y -= GRAVITY * delta
	if flat.length() > MAX_SPEED:
		flat = flat.normalized() * MAX_SPEED
	vel.x = flat.x
	vel.z = flat.z
	var p := pos + vel * delta
	var before := p
	p = sala.push_out(p, R, maxf(p.y, prev_pos.y))
	# bateu de lado: perde so a parte da velocidade que ia contra o obstaculo (escorrega nele)
	var push := Vector3(p.x - before.x, 0.0, p.z - before.z)
	if push.length_squared() > 0.0000001:
		var n := push.normalized()
		var vn := vel.x * n.x + vel.z * n.z
		if vn < 0.0:
			vel.x -= n.x * vn
			vel.z -= n.z * vn
	var g: float = sala.ground(p.x, p.z, maxf(p.y, prev_pos.y), R)
	if p.y <= g and vel.y <= 0.0:
		if not on_floor:
			land_t = 0.0
			land_v = -vel.y
			events.append("pouso")
		p.y = g
		vel.y = 0.0
		on_floor = true
	elif p.y > g + 0.02:
		if on_floor and vel.y <= 0.0 and p.y - g < 0.3 and g > 0.0:
			p.y = g                # degrauzinho: gruda em vez de dar um pulinho
		else:
			on_floor = false
			sliding = false
	pos = p


# Aceleracao a la Quake: empurra na direcao pedida ate a velocidade NESSA direcao chegar em top.
# E isso que deixa a virada instantanea no chao e guarda o embalo no ar.
func _accel(flat: Vector3, wish: Vector3, top: float, accel: float, delta: float) -> Vector3:
	var wl := wish.length()
	if wl < 0.01:
		return flat
	var dir := wish / wl
	var cur := flat.dot(dir)
	var add := top * wl - cur
	if add <= 0.0:
		return flat
	return flat + dir * minf(accel * top * delta, add)


# ---------------------------------------------------------------- rede (cliente)

# flags: 1 chao, 2 deslizando, 4 agachado, 8 tampando, 16 foi gente no ultimo passo
func net_apply(flags: int, p: Vector3, new_yaw: float, new_pitch: float, dt: float) -> void:
	on_floor = (flags & 1) != 0
	sliding = (flags & 2) != 0
	crouching = (flags & 4) != 0
	covering = (flags & 8) != 0
	human = (flags & 16) != 0
	var v := (p - net_pos) / maxf(dt, 0.001)
	if v.length() > 20.0:
		v = Vector3.ZERO
	net_vel = net_vel.lerp(v, 0.6)
	net_pos = p
	net_yaw = new_yaw
	net_pitch = new_pitch


func puppet_step(delta: float) -> void:
	prev_pos = pos
	shot_t += delta
	land_t += delta
	blind_t = maxf(0.0, blind_t - delta)
	if net_fresh or pos.distance_to(net_pos) > 3.0:
		pos = net_pos
		prev_pos = pos
		net_fresh = false
	else:
		# persegue o retrato um tiquinho adiantado (meio intervalo de retrato)
		pos = pos.lerp(net_pos + net_vel * 0.016, 1.0 - exp(-delta * 20.0))
	vel = net_vel
	yaw = lerp_angle(yaw, net_yaw, 1.0 - exp(-delta * 22.0))
	pitch = lerpf(pitch, net_pitch, 1.0 - exp(-delta * 22.0))
	low = move_toward(low, 1.0 if (sliding or crouching) else 0.0, delta * 9.0)


func remember(seq: int) -> void:
	hist[seq & 63] = pos


# O host diz onde eu estava depois do comando `seq`. Erro pequeno e corrigido aos poucos
# (nao da tranco na camera); erro grande (empurrao, teleporte) e na hora.
func reconcile(host_pos: Vector3, seq: int) -> void:
	var was: Vector3 = hist[seq & 63]
	var err := host_pos - was
	var d := err.length()
	err_max = maxf(err_max, d)
	err_sum += d
	err_n += 1
	if d < 0.015:
		return
	var fix := err if d > 1.6 else err * 0.18
	pos += fix
	prev_pos += fix
	for k in 64:
		hist[k] += fix


# ---------------------------------------------------------------- desenho

func _process(delta: float) -> void:
	position = prev_pos.lerp(pos, clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0))
	rotation.y = yaw + PI
	var st := "parado"
	var p := 0.0
	var sp := flat_speed()
	emote_t -= delta
	if emote_t <= 0.0 or sp > 1.0 or shot_t < 0.3 or blind_t > 0.0 or covering:
		emote = ""
	if end_pose != "":
		st = end_pose
	elif emote != "":
		st = emote
	elif covering:
		st = "parry"       # antebracos na frente do rosto, segurando o formulario
	elif blind_t > 0.0:
		st = "atordoado"
	elif sliding:
		st = "rasteira"
		p = 0.5
	elif not on_floor:
		st = "pulo"
	elif sp > 0.6:
		st = "andando"
	vol.animate(delta, st, p, sp)
	# agachado: o boneco achata (leitura clara de longe: "esse ai esta escondendo a cara")
	var sq := 1.0 - 0.48 * low if not sliding else 1.0
	vol.scale = vol.scale.lerp(Vector3(1.0 + (1.0 - sq) * 0.3, sq, 1.0 + (1.0 - sq) * 0.3), clampf(delta * 14.0, 0.0, 1.0))
	paper.visible = covering and end_pose == ""
	tag.position.y = 2.1 * vol.scale.y
	star.position.y = tag.position.y + 0.18
