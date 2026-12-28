extends CharacterBody3D
# Lutador do duelo: anda a pe, da soco, apara (parry) e da rasteira.
# Quem comanda (teclado ou robo) preenche `cmd` e depois chama step(delta).
#
# Triangulo: soco ganha da rasteira (pega na recuperacao), parry ganha do soco,
# rasteira ganha do parry (nao da pra aparar). Pulo desvia da rasteira.

const VolScript = preload("res://voluntario.gd")

const SPEED := 5.2
const ACCEL := 40.0
const GRAV := 24.0
const JUMP := 8.0
const HP_MAX := 100.0
const PUNCH_WINDUP := 0.28     # braco armando: e o aviso pra quem vai aparar
const PUNCH_TIME := 0.62       # duracao total do soco
const PUNCH_RANGE := 1.5
const PUNCH_DMG := 12.0
const PUNCH_PUSH := 6.5
const PARRY_WINDOW := 0.25     # janela em que o parry funciona
const PARRY_TIME := 0.6        # depois da janela fica aberto ate aqui
const PARRY_STUN := 0.9
const SWEEP_TIME := 0.75        # tempo maximo deslizando
const SWEEP_SPEED := 9.5        # arranque do deslize
const SWEEP_BOOST := 3.5        # quem ja vinha correndo desliza mais (soma na velocidade que tinha)
const SWEEP_MAX := 11.0
const SWEEP_FRICTION := 10.0    # o chao vai freando
const SWEEP_STOP := 2.2         # abaixo disso o deslize acabou
const SWEEP_CD := 1.3
const AIR_ACCEL := 9.0          # no ar quase nao muda de rumo: leva o embalo
const SWEEP_DMG := 8.0
const SWEEP_REACH := 1.05
const RISE_TIME := 0.3         # levantando da rasteira: aberto pra soco
const DOWN_TIME := 1.1

var cmd := {"move": Vector2.ZERO, "punch": false, "parry": false, "sweep": false, "jump": false}
var foe = null
var model = null
var nome := ""
var hp := HP_MAX
var state := "livre"
var st := 0.0
var stun_dur := 0.3
var facing := Vector3(0.0, 0.0, 1.0)
var punch_done := false
var sweep_hit := false
var sweep_cd := 0.0
var parry_cd := 0.0
var immune := 0.0
var dead := false
var events: Array = []     # "soco", "bloqueio", "rasteira", "nocaute": o duelo le e limpa
# Rede: quem defende de longe ve o soco atrasado, entao o parry dele chega atrasado no host.
# Com parry_grace > 0 o soco que acertou fica "pendurado" esse tempo: se o parry chegar
# nesse meio tempo, vale como aparado. Sozinho (ou robo) fica 0 e nada muda.
var parry_grace := 0.0
var pending_att = null
var pending_t := 0.0
var pending_push := Vector3.ZERO
# No cliente o lutador e marionete: so recebe do host onde esta e o que esta fazendo.
var puppet := false
var net_pos := Vector3.ZERO
var net_yaw := 0.0
var net_floor := true
var net_speed := 0.0
var net_fresh := true


func setup(cfg: Dictionary) -> void:
	nome = str(cfg.get("name", "?"))
	var shape := CapsuleShape3D.new()
	shape.radius = 0.32
	shape.height = 1.7
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = 0.85
	add_child(cs)
	model = VolScript.new()
	add_child(model)
	model.build(cfg)
	model.guard = true


func _start(s: String) -> void:
	state = s
	st = 0.0


func _face_foe(max_dist: float) -> void:
	if foe == null:
		return
	var d: Vector3 = foe.global_position - global_position
	d.y = 0.0
	if d.length() > 0.05 and d.length() < max_dist:
		facing = d.normalized()


# Ajuda de mira pequena pra quem joga em primeira pessoa: so acerta o rumo do soco se o
# adversario ja esta quase no meio da tela (uns 25 graus) e perto.
func _aim_assist() -> void:
	if foe == null:
		return
	var d: Vector3 = foe.global_position - global_position
	d.y = 0.0
	if d.length() > 0.05 and d.length() < 2.5 and facing.dot(d.normalized()) > 0.9:
		facing = d.normalized()


func step(delta: float) -> void:
	_pending_step(delta)
	st += delta
	sweep_cd = maxf(0.0, sweep_cd - delta)
	parry_cd = maxf(0.0, parry_cd - delta)
	immune = maxf(0.0, immune - delta)
	var floor_now := is_on_floor()
	var mv: Vector2 = cmd["move"]
	var want := Vector3(mv.x, 0.0, mv.y)
	# primeira pessoa (gente): cmd["look"] diz pra onde olha; anda relativo ao olhar (W = frente)
	var aimed: bool = cmd.has("look")
	var look_dir := facing
	if aimed:
		var ly: float = cmd["look"]
		look_dir = Vector3(sin(ly), 0.0, cos(ly))
		want = look_dir * (-mv.y) + Vector3(-look_dir.z, 0.0, look_dir.x) * mv.x
	if want.length() > 1.0:
		want = want.normalized()
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	match state:
		"livre":
			hv = hv.move_toward(want * SPEED, (ACCEL if floor_now else AIR_ACCEL) * delta)
			if aimed:
				facing = look_dir
			elif want.length() > 0.1:
				facing = want.normalized()
			if floor_now and cmd["jump"]:
				velocity.y = JUMP
			if cmd["punch"]:
				_start("soco")
				punch_done = false
				if aimed:
					_aim_assist()
				else:
					_face_foe(3.5)
			elif cmd["parry"] and parry_cd <= 0.0:
				_start("parry")
				if not aimed:
					_face_foe(4.0)
				if pending_att != null:
					_pending_step(0.0)     # o parry chegou dentro da folga: vale ja
			elif cmd["sweep"] and sweep_cd <= 0.0 and floor_now:
				_start("rasteira")
				sweep_hit = false
				sweep_cd = SWEEP_CD
				# desliza pro lado em que esta andando (parado: pra onde olha), levando o embalo
				if want.length() > 0.1:
					facing = want.normalized()
				var along := maxf(0.0, hv.dot(facing))
				hv = facing * minf(SWEEP_MAX, maxf(SWEEP_SPEED, along + SWEEP_BOOST))
		"soco":
			hv = hv.move_toward(facing * (2.6 if st < PUNCH_WINDUP + 0.06 else 0.0), ACCEL * delta)
			if st >= PUNCH_WINDUP and not punch_done:
				punch_done = true
				_punch()
			if st >= PUNCH_TIME:
				_start("livre")
		"parry":
			hv = hv.move_toward(Vector3.ZERO, ACCEL * delta)
			if st >= PARRY_TIME:
				_start("livre")
				parry_cd = 0.25
		"rasteira":
			# deslize de verdade: o embalo do comeco vai morrendo no atrito (e some se bater em algo)
			if floor_now:
				hv = hv.move_toward(Vector3.ZERO, SWEEP_FRICTION * delta)
			_sweep_check()
			if st >= SWEEP_TIME or (st > 0.15 and hv.length() < SWEEP_STOP):
				_start("levanta")
		"levanta":
			hv = hv.move_toward(Vector3.ZERO, ACCEL * 0.5 * delta)
			if st >= RISE_TIME:
				_start("livre")
		"atordoado":
			if floor_now:
				hv = hv.move_toward(Vector3.ZERO, 9.0 * delta)
			if st >= stun_dur:
				_start("livre")
		"caido":
			if floor_now:
				hv = hv.move_toward(Vector3.ZERO, 7.0 * delta)
			if st >= DOWN_TIME:
				_start("livre")
				immune = 0.4
		"ko":
			if floor_now:
				hv = hv.move_toward(Vector3.ZERO, 4.0 * delta)
	velocity.x = hv.x
	velocity.z = hv.z
	velocity.y -= GRAV * delta
	move_and_slide()
	if aimed and state == "livre":
		rotation.y = atan2(facing.x, facing.z)
	else:
		rotation.y = lerp_angle(rotation.y, atan2(facing.x, facing.z), clampf(delta * 14.0, 0.0, 1.0))
	_animate(delta, floor_now, hv.length())


func _animate(delta: float, floor_now: bool, speed: float) -> void:
	match state:
		"livre":
			if not floor_now:
				model.animate(delta, "pulo")
			elif speed > 0.6:
				model.animate(delta, "andando", 0.0, speed)
			else:
				model.animate(delta, "parado")
		"soco":
			model.animate(delta, "soco", 0.2 if st < PUNCH_WINDUP else 0.8)
		"parry":
			model.animate(delta, "parry", 0.0 if st <= PARRY_WINDOW else (st - PARRY_WINDOW) / (PARRY_TIME - PARRY_WINDOW))
		"rasteira":
			model.animate(delta, "rasteira")
		"levanta":
			model.animate(delta, "parado")
		"atordoado":
			model.animate(delta, "atordoado")
		_:
			model.animate(delta, "caido")


func _punch() -> void:
	if foe == null or foe.dead:
		return
	var d: Vector3 = foe.global_position - global_position
	var dy := absf(d.y)
	d.y = 0.0
	if d.length() <= PUNCH_RANGE and dy < 1.2 and (d.length() < 0.2 or facing.dot(d.normalized()) > 0.3):
		foe.receive_punch(self)


func receive_punch(att) -> void:
	if dead:
		return
	if state == "parry" and st <= PARRY_WINDOW:
		events.append("bloqueio")
		att.stun(PARRY_STUN, -att.facing * 4.0 + Vector3.UP * 2.0)
		_start("livre")
		parry_cd = 0.15
		return
	if immune > 0.0:
		return
	var push: Vector3 = att.facing * PUNCH_PUSH + Vector3.UP * 2.5
	if parry_grace > 0.0 and state == "livre" and pending_att == null:
		pending_att = att
		pending_t = parry_grace
		pending_push = push
		return
	events.append("soco")
	take_hit(PUNCH_DMG, push, 0.32)


# Soco pendurado (ver parry_grace): vira aparado se o parry comecou, ou acerta quando o tempo acaba.
func _pending_step(delta: float) -> void:
	if pending_att == null:
		return
	if dead:
		pending_att = null
		return
	if state == "parry":
		var att = pending_att
		pending_att = null
		events.append("bloqueio")
		if is_instance_valid(att) and not att.dead:
			att.stun(PARRY_STUN, -att.facing * 4.0 + Vector3.UP * 2.0)
		_start("livre")
		parry_cd = 0.15
		return
	# so vence no passo seguinte ao fim da folga: o comando de parry que chegou neste passo
	# ainda nao foi lido quando esta funcao roda (ela e a primeira coisa do step)
	if pending_t > 0.0:
		pending_t -= delta
	else:
		pending_att = null
		if immune <= 0.0:
			events.append("soco")
			take_hit(PUNCH_DMG, pending_push, 0.32)


# ---------------------------------------------------------------- marionete (cliente de rede)

func make_puppet() -> void:
	puppet = true
	collision_layer = 0
	collision_mask = 0
	net_pos = position
	net_yaw = rotation.y


func net_apply(new_state: String, pos: Vector3, yaw: float, new_st: float, new_hp: float, floor_now: bool, is_dead: bool, dt: float) -> void:
	var flat := Vector2(pos.x - net_pos.x, pos.z - net_pos.z).length()
	net_speed = lerpf(net_speed, flat / maxf(dt, 0.001), 0.5)
	net_pos = pos
	net_yaw = yaw
	net_floor = floor_now
	if new_state != state or absf(new_st - st) > 0.25:
		st = new_st
	state = new_state
	hp = new_hp
	dead = is_dead


# O host avisou na hora que um golpe comecou (nao espera o proximo retrato).
func net_act(new_state: String) -> void:
	if state != new_state:
		state = new_state
		st = 0.0


func puppet_step(delta: float) -> void:
	st += delta
	var k := 1.0 - exp(-delta * 18.0)
	if net_fresh or position.distance_to(net_pos) > 3.0:
		position = net_pos
		rotation.y = net_yaw
		net_fresh = false
	else:
		position = position.lerp(net_pos, k)
		rotation.y = lerp_angle(rotation.y, net_yaw, k)
	facing = Vector3(sin(net_yaw), 0.0, cos(net_yaw))
	_animate(delta, net_floor, net_speed)


func take_hit(dmg: float, push: Vector3, stun_time: float) -> void:
	if dead:
		return
	hp = maxf(0.0, hp - dmg)
	velocity = push
	if hp <= 0.0:
		dead = true
		velocity = push * 1.7 + Vector3.UP * 4.0
		events.append("nocaute")
		_start("ko")
	else:
		stun_dur = stun_time
		_start("atordoado")


func stun(time: float, push: Vector3) -> void:
	if dead:
		return
	stun_dur = time
	velocity = push
	_start("atordoado")


func _sweep_check() -> void:
	if sweep_hit or foe == null or foe.dead:
		return
	var d: Vector3 = foe.global_position - global_position
	var dy := absf(d.y)
	d.y = 0.0
	if d.length() < SWEEP_REACH and dy < 0.5:
		sweep_hit = true
		foe.trip(self)


func trip(att) -> void:
	if dead or immune > 0.0 or state == "caido" or not is_on_floor():
		return
	events.append("rasteira")
	hp = maxf(0.0, hp - SWEEP_DMG)
	velocity = att.facing * 4.5 + Vector3.UP * 3.0
	if hp <= 0.0:
		dead = true
		events.append("nocaute")
		_start("ko")
	else:
		_start("caido")
