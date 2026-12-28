extends CharacterBody3D
# Boneco da auditoria de patrimonio (prop hunt). Serve pros dois papeis:
#   "cacador"   = auditor: anda, da soco (confere item) e usa o apito.
#   "escondido" = voluntario: anda, vira copia de um item da sala e se arrasta disfarcado.
# Igual ao lutador.gd: quem comanda (teclado ou robo) preenche `cmd` e chama step(delta).
# O boneco nao conhece a sala: ele so avisa em `events` ("soco", "usar", "apito") e a
# partida (prophunt.gd) resolve em quem o soco pegou, em que item ele vira, etc.

const VolScript = preload("res://voluntario.gd")
const Props = preload("res://prophunt_props.gd")
const Estilo = preload("res://estilo.gd")

const SPEED := 5.2
const PROP_SPEED := 2.8        # disfarcado anda devagar
const PANIC_SPEED := 6.3       # depois de apanhar: corre mais que o auditor por um tempo
const ACCEL := 55.0            # disfarcado (e o soco): liga e desliga seco, sem embalo
# A pe o movimento e o mesmo do duelo (lutador.gd): empurra na direcao pedida com forca que
# cai perto da velocidade maxima, e o que sobra pro lado ou pra tras morre num atrito separado.
const GROUND_ACCEL := 46.0
const GROUND_ACCEL_END := 14.0
const FRICTION := 7.0
const STOP_SPEED := 4.5
const OVER_FRICTION := 7.0     # acima da velocidade de corrida o chao freia devagar: o embalo dura
const OVER_TURN := 3.5         # embalado, o rumo vira pro lado pedido sem perder velocidade (rad/s)
const AIR_ACCEL := 10.0        # no ar vira o rumo aos poucos, sem ganhar velocidade
const FALL_MULT := 1.25        # desce mais rapido do que sobe
const COYOTE := 0.1            # ainda pula esse tempo depois de sair de uma beirada
const JUMP_BUFFER := 0.12      # pulo apertado um pouco antes de tocar o chao vale ao tocar
# Deslize (igual ao do duelo): segura a tecla correndo, vai pro chao com pouco atrito levando o
# embalo; soltar levanta, pular leva a velocidade junto. So a pe (item nao desliza).
const SLIDE_SPEED := 8.5
const SLIDE_BOOST := 2.5
const SLIDE_MAX := 11.0
const SLIDE_FRICTION := 6.0
const SLIDE_STOP := 2.6
const SLIDE_MIN := 0.22        # soltou a tecla, levanta
const SLIDE_RAMP := 0.12       # o arranque entra nesse tempo (empurrao), nao num passo so (estalo)
const SLIDE_TIME := 1.6
const SLIDE_CD := 1.0
const GRAV := 24.0
const JUMP := 7.0
const PROP_JUMP := 4.0
const PUNCH_WINDUP := 0.2
const PUNCH_TIME := 0.5
const HUNTER_HP := 100.0
const HIDER_HP := 3            # socos pra eliminar um escondido
const SWAPS := 3               # trocas de disfarce depois do primeiro
const WHISTLE_CD := 20.0
const WOBBLE_TIME := 1.5       # tempo tremendo depois do apito
const REVEAL_TIME := 1.1       # tempo com o boneco a mostra depois de apanhar
const PANIC_TIME := 3.5
const HIT_IMMUNE := 0.8

const L_WORLD := 1
const L_PROPS := 2
const L_CHARS := 4

var cmd := {"move": Vector2.ZERO, "jump": false, "punch": false, "use": false, "whistle": false, "aim": Vector3.ZERO, "slide": false}
var role := "escondido"
var nome := ""
var human := false
var model = null
var prop_root: Node3D
var prop_model: Node3D = null
var shape: CapsuleShape3D
var col_node: CollisionShape3D
var hp := HUNTER_HP
var state := "livre"           # livre, soco, desliza, ko
var slide_cd := 0.0
var slide_was := false
var was_air := false
var slide_push := 0.0          # quanto do arranque do deslize ainda falta entrar (m/s)
var slide_rate := 0.0
var air_t := 0.0               # tempo sem chao (coyote)
var jump_buf := 9.0            # tempo desde que pediu pulo
var jumped := false
# desenho entre dois passos de fisica (ver smooth_visual)
var vis_p0 := Vector3.ZERO
var vis_p1 := Vector3.ZERO
var vis_tick := -1
var vis_prop_y := 0.0
var st := 0.0
var facing := Vector3(0.0, 0.0, -1.0)
var frozen := false
var dead := false
var disguise := ""             # tipo do item ("" = a pe)
var disguised_once := false
var swaps := SWAPS
var whistle_cd := 0.0
var wobble_t := 0.0
var reveal_t := 0.0
var panic_t := 0.0
var immune := 0.0
var punch_done := false
var hop_phase := 0.0
var clock := 0.0
var emote := ""                # emote tocando (estado do boneco); andar, bater ou se disfarcar cancela
var emote_t := 0.0
var pose := ""                 # pose forcada no fim ("torcida", "triste")
var events: Array = []         # "soco", "usar", "apito": a partida le e limpa
# marionete (cliente da rede): nao simula, so persegue o ultimo retrato que o host mandou
var puppet := false
var net_pos := Vector3.ZERO
var net_yaw := 0.0
var net_speed := 0.0
var net_floor := true
var net_rest := false          # o host avisou que ele esta parado no chao
var net_fresh := true
var moved := 0.0               # quanto o corpo saiu do lugar no ultimo passo (m)


func setup(cfg: Dictionary, role_name: String) -> void:
	role = role_name
	nome = str(cfg.get("name", "?"))
	hp = HUNTER_HP if role == "cacador" else float(HIDER_HP)
	collision_layer = L_CHARS
	collision_mask = L_WORLD | L_PROPS | L_CHARS
	shape = CapsuleShape3D.new()
	col_node = CollisionShape3D.new()
	col_node.shape = shape
	add_child(col_node)
	_set_shape(0.32, 1.7)
	model = VolScript.new()
	add_child(model)
	model.build(cfg)
	prop_root = Node3D.new()
	prop_root.visible = false
	add_child(prop_root)
	if role == "cacador":
		_hard_hat()


# Capacete amarelo: de longe da pra saber quem e o auditor.
func _hard_hat() -> void:
	var yellow := Estilo.toon(Color(0.98, 0.8, 0.1), false)
	var dome := SphereMesh.new()
	dome.radius = 0.19
	dome.height = 0.19
	dome.is_hemisphere = true
	dome.radial_segments = 16
	dome.rings = 6
	var d := MeshInstance3D.new()
	d.mesh = dome
	d.material_override = yellow
	d.position = Vector3(0.0, 0.06, 0.0)
	model.head.add_child(d)
	Estilo.outline(d, Estilo.W_CHAR)
	var brim := CylinderMesh.new()
	brim.top_radius = 0.24
	brim.bottom_radius = 0.24
	brim.height = 0.025
	brim.radial_segments = 16
	var b := MeshInstance3D.new()
	b.mesh = brim
	b.material_override = yellow
	b.position = Vector3(0.0, 0.07, 0.04)
	model.head.add_child(b)
	Estilo.outline(b, Estilo.W_CHAR)


func _set_shape(r: float, h: float) -> void:
	shape.radius = r
	shape.height = maxf(h, r * 2.0)
	col_node.position.y = shape.height * 0.5


func speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


# Raio pra mirar nele (mesma conta do item real quando disfarcado).
func pick_r() -> float:
	return Props.pick_r(disguise) if disguise != "" else 0.32


func height() -> float:
	return Props.size(disguise).y if disguise != "" else 1.7


# Vira copia de um item. Devolve false se nao pode (sem trocas, ou ja e esse item).
func disguise_as(type: String) -> bool:
	if dead or role != "escondido" or type == disguise:
		return false
	if disguised_once:
		if swaps <= 0:
			return false
		swaps -= 1
	_set_disguise(type)
	return true


func _set_disguise(type: String) -> void:
	disguised_once = true
	disguise = type
	if prop_model != null:
		prop_model.queue_free()
	prop_model = Props.build(type)
	prop_root.add_child(prop_model)
	prop_root.position = Vector3.ZERO
	prop_root.rotation = Vector3.ZERO
	_set_shape(Props.col_r(type), Props.size(type).y)
	_show()


func undisguise() -> void:
	disguise = ""
	if prop_model != null:
		prop_model.queue_free()
		prop_model = null
	_set_shape(0.32, 1.7)
	_show()


func _show() -> void:
	var as_prop := disguise != "" and reveal_t <= 0.0 and not dead
	prop_root.visible = as_prop
	model.visible = not as_prop


func step(delta: float) -> void:
	st += delta
	clock += delta
	whistle_cd = maxf(0.0, whistle_cd - delta)
	wobble_t = maxf(0.0, wobble_t - delta)
	reveal_t = maxf(0.0, reveal_t - delta)
	panic_t = maxf(0.0, panic_t - delta)
	immune = maxf(0.0, immune - delta)
	slide_cd = maxf(0.0, slide_cd - delta)
	var floor_now := is_on_floor()
	var slide_hold: bool = cmd.get("slide", false)
	var slide_edge := slide_hold and not slide_was
	slide_was = slide_hold
	var landed := was_air and floor_now
	was_air = not floor_now
	var mv: Vector2 = cmd["move"]
	var want := Vector3(mv.x, 0.0, mv.y)
	if want.length() > 1.0:
		want = want.normalized()
	if frozen:
		want = Vector3.ZERO
	if emote != "":
		emote_t -= delta
		if emote_t <= 0.0 or dead or disguise != "" or state != "livre" or want.length() > 0.1 or cmd["jump"] or cmd["punch"] or cmd["use"]:
			emote = ""
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	# pulo: vale um pouco depois de sair da beirada (coyote) e um pouco antes de tocar o chao
	if floor_now:
		air_t = 0.0
		if velocity.y <= 0.01:
			jumped = false
	else:
		air_t += delta
	jump_buf += delta
	if cmd["jump"] and not frozen and not dead and state != "soco":
		jump_buf = 0.0
	var can_jump := floor_now or (disguise == "" and air_t <= COYOTE and not jumped and velocity.y <= 0.0)
	var want_jump := jump_buf <= JUMP_BUFFER if disguise == "" else (cmd["jump"] as bool)
	match state:
		"livre":
			var sp := SPEED
			if role == "escondido":
				if panic_t > 0.0:
					sp = PANIC_SPEED
				elif disguise != "":
					sp = PROP_SPEED
			if disguise != "":
				# item nao tem embalo nem desliza: anda devagar e para onde mandou
				hv = hv.move_toward(want * sp, ACCEL * delta)
			elif floor_now:
				hv = _ground_move(hv, want, sp, delta)
			else:
				hv = _air_move(hv, want, sp, delta)
			if want.length() > 0.1:
				facing = want.normalized()
			if not frozen and disguise == "" and floor_now and not dead and (slide_edge or (slide_hold and landed)) and (slide_cd <= 0.0 or landed) and hv.length() > sp * 0.5:
				state = "desliza"
				st = 0.0
				slide_cd = SLIDE_CD
				facing = hv.normalized()
				# o arranque vira um empurrao curto, repartido pelos primeiros passos
				var slide_to := minf(SLIDE_MAX, maxf(SLIDE_SPEED, hv.length() + SLIDE_BOOST))
				slide_push = maxf(0.0, slide_to - hv.length())
				slide_rate = slide_push / SLIDE_RAMP
			elif not frozen:
				if can_jump and want_jump and not dead:
					velocity.y = PROP_JUMP if disguise != "" else JUMP
					jumped = true
					jump_buf = 9.0
				if role == "cacador":
					if cmd["whistle"] and whistle_cd <= 0.0:
						whistle_cd = WHISTLE_CD
						events.append("apito")
					if cmd["punch"]:
						state = "soco"
						st = 0.0
						punch_done = false
						var aim: Vector3 = cmd["aim"]
						aim.y = 0.0
						if aim.length() > 0.1:
							facing = aim.normalized()
				elif cmd["use"]:
					events.append("usar")
		"desliza":
			if floor_now:
				hv = hv.move_toward(Vector3.ZERO, SLIDE_FRICTION * delta)
			if slide_push > 0.0:
				var add := minf(slide_push, slide_rate * delta)
				slide_push -= add
				hv += facing * add
			# curva um pouco pro lado que esta apertando
			if want.length() > 0.1 and hv.length() > 0.5:
				var cur_a := atan2(hv.x, hv.z)
				var diff := wrapf(atan2(want.x, want.z) - cur_a, -PI, PI)
				if absf(diff) < 1.4:
					var na := cur_a + clampf(diff, -1.7 * delta, 1.7 * delta)
					hv = Vector3(sin(na), 0.0, cos(na)) * hv.length()
			if hv.length() > 0.5:
				facing = hv.normalized()
			if can_jump and want_jump and st > 0.12:
				velocity.y = JUMP
				jumped = true
				jump_buf = 9.0
				slide_push = 0.0
				state = "livre"
				st = 0.0
			elif st >= SLIDE_TIME or (st > 0.15 and slide_push <= 0.0 and hv.length() < SLIDE_STOP) or (st >= SLIDE_MIN and not slide_hold) or dead or disguise != "":
				slide_push = 0.0
				state = "livre"
				st = 0.0
		"soco":
			hv = hv.move_toward(facing * (1.2 if st < PUNCH_WINDUP else 0.0), ACCEL * delta)
			if st >= PUNCH_WINDUP and not punch_done:
				punch_done = true
				events.append("soco")
			if st >= PUNCH_TIME:
				state = "livre"
				st = 0.0
		_:
			if floor_now:
				hv = hv.move_toward(Vector3.ZERO, 6.0 * delta)
	# Disfarcado e parado no chao: congela de vez, como um item de verdade. Sem isso o corpo
	# se "desencostava" uns centimetros quando o auditor esbarrava nele, e isso entregava.
	var before := position
	if disguise != "" and state == "livre" and floor_now and want.length() < 0.01 and hv.length() < 0.01 and velocity.y <= 0.0 and reveal_t <= 0.0:
		velocity = Vector3.ZERO
	else:
		velocity.x = hv.x
		velocity.z = hv.z
		velocity.y -= GRAV * (FALL_MULT if (velocity.y < 0.0 and disguise == "") else 1.0) * delta
		move_and_slide()
	moved = position.distance_to(before)
	# disfarcado so gira enquanto anda de verdade: parado ou empurrando parede, congela
	# (item de verdade nao termina de virar nem gira no lugar)
	if disguise == "" or dead or (want.length() > 0.1 and speed() > 0.05):
		var turn := 7.0 if disguise != "" else 14.0
		rotation.y = lerp_angle(rotation.y, atan2(facing.x, facing.z), clampf(delta * turn, 0.0, 1.0))
	# anima pela velocidade de verdade: empurrar parede nao faz o disfarce pular no lugar
	_animate(delta, floor_now, speed())


# ---------------------------------------------------------------- movimento (igual ao lutador.gd)

func _friction(v: Vector3, delta: float) -> Vector3:
	var l := v.length()
	if l < 0.0001:
		return Vector3.ZERO
	var drop := maxf(l, STOP_SPEED) * FRICTION * delta
	return v * (maxf(0.0, l - drop) / l)


func _ground_move(hv: Vector3, want: Vector3, top: float, delta: float) -> Vector3:
	var wl := want.length()
	if wl < 0.05:
		return _friction(hv, delta)
	var w := want / wl
	var target := top * minf(wl, 1.0)
	var along := hv.dot(w)
	if hv.length() > top + 0.3 and along > 0.0:
		# vindo embalado de um deslize ou pulo: nao trava, vira o rumo levando a velocidade
		var keep := maxf(target, hv.length() - OVER_FRICTION * delta)
		var cur_a := atan2(hv.x, hv.z)
		var diff := wrapf(atan2(w.x, w.z) - cur_a, -PI, PI)
		var na := cur_a + clampf(diff, -OVER_TURN * delta, OVER_TURN * delta)
		return Vector3(sin(na), 0.0, cos(na)) * keep
	var side := _friction(hv - w * along, delta)
	if along < 0.0:
		along = minf(0.0, along + maxf(-along, STOP_SPEED) * FRICTION * delta)
	if along < target:
		var k := clampf(along / target, 0.0, 1.0)
		along = minf(target, along + lerpf(GROUND_ACCEL, GROUND_ACCEL_END, k) * delta)
	else:
		along = maxf(target, along - maxf(along, STOP_SPEED) * FRICTION * delta)
	return w * along + side


func _air_move(hv: Vector3, want: Vector3, top: float, delta: float) -> Vector3:
	if want.length() < 0.05:
		return hv
	var cap := maxf(hv.length(), top)
	var out := hv + want * AIR_ACCEL * delta
	if out.length() > cap:
		out = out.normalized() * cap
	return out


# O corpo anda no passo de fisica (60 Hz) e a tela e desenhada na taxa do monitor: a partida
# chama isto a cada quadro e o desenho (boneco ou item) fica entre a posicao do passo anterior
# e a do atual. Parado, o deslocamento e zero exato: o disfarce continua igual a um item real.
# Devolve a posicao desenhada (a camera segue ela).
func smooth_visual() -> Vector3:
	var pos := global_position
	var tick := Engine.get_physics_frames()
	if vis_tick < 0 or pos.distance_to(vis_p1) > 2.0:
		vis_p0 = pos
		vis_p1 = pos
		vis_prop_y = prop_root.position.y
	elif tick != vis_tick:
		var nt := tick - vis_tick
		vis_p0 = vis_p1 if nt <= 1 else vis_p1.lerp(pos, 1.0 - 1.0 / float(nt))
		vis_p1 = pos
		vis_prop_y = prop_root.position.y     # o pulinho que o _animate acabou de por
	vis_tick = tick
	var shown := vis_p0.lerp(pos, clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0))
	# disfarcado e parado: no lugar exato ja, sem esperar o passo seguinte
	if disguise != "" and (net_rest if puppet else speed() < 0.01):
		shown = pos
	var off := (shown - pos).rotated(Vector3.UP, -rotation.y)
	model.position = off
	prop_root.position = Vector3(off.x, vis_prop_y + off.y, off.z)
	return shown


func _animate(delta: float, floor_now: bool, spd: float) -> void:
	_show()
	if prop_root.visible:
		if wobble_t > 0.0:
			# apito: treme e da pulinhos, nao tem como segurar
			var e := minf(1.0, wobble_t * 4.0)
			prop_root.rotation = Vector3(sin(clock * 23.0) * 0.13 * e, 0.0, sin(clock * 31.0) * 0.22 * e)
			prop_root.position = Vector3(0.0, absf(sin(clock * 13.0)) * 0.12 * e, 0.0)
		elif spd > 0.3 and floor_now:
			hop_phase += delta * 10.0
			prop_root.position = Vector3(0.0, absf(sin(hop_phase)) * 0.07, 0.0)
			prop_root.rotation = Vector3(sin(hop_phase * 2.0) * 0.05, 0.0, 0.0)
		else:
			# parado: exatamente igual a um item de verdade
			hop_phase = 0.0
			prop_root.position = Vector3.ZERO
			prop_root.rotation = Vector3.ZERO
		return
	if pose != "":
		model.animate(delta, pose)
	elif dead:
		model.animate(delta, "caido")
	elif reveal_t > 0.0:
		model.animate(delta, "atordoado")
	elif state == "soco":
		model.animate(delta, "soco", 0.2 if st < PUNCH_WINDUP else 0.8)
	elif state == "desliza":
		model.animate(delta, "rasteira", maxf(st, 0.001))
	elif not floor_now:
		model.animate(delta, "pulo")
	elif emote != "" and spd < 1.5:
		model.animate(delta, emote)
	elif spd > 0.6:
		model.animate(delta, "andando", 0.0, spd)
	else:
		model.animate(delta, "parado")


# Escondido levou soco do auditor. Devolve true se o soco valeu.
func receive_punch(att) -> bool:
	if dead or role != "escondido" or immune > 0.0:
		return false
	hp -= 1.0
	reveal_t = REVEAL_TIME
	immune = HIT_IMMUNE
	panic_t = PANIC_TIME
	wobble_t = 0.0
	velocity = att.facing * 4.5 + Vector3.UP * 3.5
	if hp <= 0.0:
		_die()
	return true


# Auditor perde vida ("dano ao patrimonio").
func damage(amount: float) -> void:
	if dead:
		return
	hp = maxf(0.0, hp - amount)
	if hp <= 0.0:
		_die()


func heal(amount: float) -> void:
	if not dead:
		hp = minf(HUNTER_HP, hp + amount)


func _die() -> void:
	dead = true
	state = "ko"
	st = 0.0
	# o corpo fica no chao, mas ninguem mais esbarra nele
	collision_layer = 0
	collision_mask = L_WORLD
	_set_shape(0.32, 0.7)


# ---------------------------------------------------------------- rede (cliente)

func make_puppet() -> void:
	puppet = true
	collision_mask = 0
	net_pos = position
	net_yaw = rotation.y


# Parado de verdade, do jeito que vai no retrato: no chao, sem andar, sem tremer.
func at_rest() -> bool:
	# pelo deslocamento de verdade, nao so pela velocidade: o corpo pode estar escorregando
	# devagar pra se desencostar de um item
	return is_on_floor() and moved < 0.0005 and speed() < 0.01 and wobble_t <= 0.0 and not dead


# Aplica um retrato do host. flags: 128 vivo, 64 no chao, 32 revelado, 8 parado, 0..3 estado.
func net_apply(flags: int, pos: Vector3, yaw: float, new_st: float, type: String, new_hp: float, new_swaps: int, cd: float, dt: float) -> void:
	net_rest = (flags & 8) != 0
	var flat := Vector2(pos.x - net_pos.x, pos.z - net_pos.z).length()
	net_speed = 0.0 if net_rest else lerpf(net_speed, flat / maxf(dt, 0.001), 0.5)
	net_pos = pos
	net_yaw = yaw
	net_floor = (flags & 64) != 0
	var names := ["livre", "soco", "ko", "desliza"]
	var ns: String = names[flags & 3]
	if ns != state or absf(new_st - st) > 0.25:
		st = new_st
	state = ns
	hp = new_hp
	swaps = new_swaps
	whistle_cd = cd
	reveal_t = 0.25 if (flags & 32) != 0 else 0.0
	if type != disguise:
		if type == "":
			undisguise()
		else:
			_set_disguise(type)
	if (flags & 128) == 0:
		mark_dead()


func mark_dead() -> void:
	if dead:
		return
	dead = true
	state = "ko"
	collision_layer = 0


func puppet_step(delta: float) -> void:
	st += delta
	clock += delta
	wobble_t = maxf(0.0, wobble_t - delta)
	reveal_t = maxf(0.0, reveal_t - delta)
	var spd := net_speed
	if net_fresh or position.distance_to(net_pos) > 3.0:
		position = net_pos
		rotation.y = net_yaw
		net_fresh = false
	elif net_rest:
		# o host disse que parou: chega logo no lugar exato e dai nao mexe mais nem um fio
		var d := position.distance_to(net_pos)
		if d < 0.004:
			position = net_pos
			rotation.y = net_yaw
			spd = 0.0
		else:
			position = position.move_toward(net_pos, maxf(3.0, d * 20.0) * delta)
			rotation.y = lerp_angle(rotation.y, net_yaw, clampf(delta * 20.0, 0.0, 1.0))
			spd = 0.7
	else:
		var k := 1.0 - exp(-delta * 18.0)
		position = position.lerp(net_pos, k)
		rotation.y = lerp_angle(rotation.y, net_yaw, k)
	facing = Vector3(sin(rotation.y), 0.0, cos(rotation.y))
	if emote != "":
		emote_t -= delta
		if emote_t <= 0.0 or dead or disguise != "" or state != "livre" or net_speed > 1.5:
			emote = ""
	_animate(delta, net_floor, spd)
