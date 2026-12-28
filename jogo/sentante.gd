extends CharacterBody3D
# Voluntario da danca das cadeiras: anda a pe, da soco, apara, da rasteira, pula e SENTA.
# Adaptado do lutador.gd (que so conhece um adversario): aqui sao varios (`others`),
# nao tem barra de vida e tem os estados "sentado" (com cinto) e "caindo" (alcapao).
# Quem comanda (teclado ou robo) preenche `cmd` e depois chama step(delta).
# Sentar e levantar quem decide e a cena (cadeiras.gd): ela chama sit() / stand() / drop().

const VolScript = preload("res://voluntario.gd")

const SPEED := 5.4
const ACCEL := 40.0
const GRAV := 24.0
const JUMP := 8.0
const PUNCH_WINDUP := 0.24     # braco armando: e o aviso pra quem vai aparar
const PUNCH_TIME := 0.55       # duracao total do soco
const PUNCH_RANGE := 1.55
const PUNCH_PUSH := 6.5
const PUNCH_STUN := 0.5
const PARRY_WINDOW := 0.25
const PARRY_TIME := 0.6
const PARRY_STUN := 0.9
const SWEEP_TIME := 0.45
const SWEEP_SPEED := 9.5
const SWEEP_CD := 1.0
const SWEEP_REACH := 1.05
const RISE_TIME := 0.25
const DOWN_TIME := 1.0
const BELT_TIME := 2.0         # segundos pro cinto fechar; ate la da pra derrubar
const NO_SIT_TIME := 1.1       # quem foi derrubado da cadeira fica esse tempo sem poder sentar
const SEAT_BACK := 0.16        # o quadril fica esse tanto pra tras do centro da cadeira
const SEAT_DROP := -0.145      # e esse tanto mais baixo que em pe
const HANG_TIME := 0.45        # pausa no ar antes de cair no alcapao
const LAYER_FLOOR := 1
const LAYER_BODY := 2

var cmd := {"move": Vector2.ZERO, "punch": false, "parry": false, "sweep": false, "jump": false}
var others: Array = []         # todos os voluntarios da sala (pode incluir ele mesmo)
var model = null
var nome := ""
var state := "livre"           # livre soco parry rasteira levanta atordoado caido sentado caindo
var st := 0.0
var stun_dur := 0.3
var facing := Vector3(0.0, 0.0, 1.0)
var punch_done := false
var sweep_hits: Array = []
var sweep_cd := 0.0
var parry_cd := 0.0
var immune := 0.0
var no_sit := 0.0
var seat: Node3D = null        # a cadeira em que esta sentado
var belt := 0.0                # 0..1
var belted := false
var out := false               # ja sumiu no alcapao
var arena_r := 8.0             # raio da sala (parede)
var events: Array = []         # "soco" "bloqueio" "rasteira" "sentou" "cinto" "derrubado" "preso": a cena le e limpa


func setup(cfg: Dictionary) -> void:
	nome = str(cfg.get("name", "?"))
	var shape := CapsuleShape3D.new()
	shape.radius = 0.32
	shape.height = 1.7
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = 0.85
	add_child(cs)
	_solid(true)
	model = VolScript.new()
	add_child(model)
	model.build(cfg)


func _solid(on: bool) -> void:
	collision_layer = LAYER_BODY if on else 0
	collision_mask = (LAYER_FLOOR | LAYER_BODY) if on else 0


func _start(s: String) -> void:
	state = s
	st = 0.0


func hittable() -> bool:
	return not out and state != "caindo"


func can_sit() -> bool:
	if out or no_sit > 0.0 or position.y > 0.7:
		return false
	return state == "livre" or state == "rasteira" or state == "levanta" or state == "soco" or state == "parry"


func on_foot() -> bool:
	return not out and state != "sentado" and state != "caindo"


# ---------------------------------------------------------------- cadeira

func sit(chair: Node3D) -> void:
	seat = chair
	belt = 0.0
	belted = false
	velocity = Vector3.ZERO
	_solid(false)
	_start("sentado")
	events.append("sentou")


func stand() -> void:
	if state != "sentado":
		return
	var front := facing
	seat = null
	belt = 0.0
	belted = false
	_solid(true)
	position += front * 0.75
	position.y = 0.05
	velocity = Vector3.ZERO
	_start("livre")


# Arrancado da cadeira (soco, rasteira ou objeto) antes do cinto fechar.
func dump(push: Vector3) -> bool:
	if state != "sentado" or belted:
		return false
	seat = null
	belt = 0.0
	_solid(true)
	position.y = 0.3
	velocity = push
	no_sit = NO_SIT_TIME
	_start("caido")
	events.append("derrubado")
	return true


# O alcapao abriu embaixo dele.
func drop() -> void:
	if state == "caindo" or out:
		return
	seat = null
	velocity = Vector3.ZERO
	_solid(false)
	_start("caindo")


# ---------------------------------------------------------------- passo

func step(delta: float) -> void:
	st += delta
	sweep_cd = maxf(0.0, sweep_cd - delta)
	parry_cd = maxf(0.0, parry_cd - delta)
	immune = maxf(0.0, immune - delta)
	no_sit = maxf(0.0, no_sit - delta)
	if out:
		return
	if state == "sentado":
		_step_seated(delta)
		return
	if state == "caindo":
		_step_falling(delta)
		return
	var floor_now := is_on_floor()
	var mv: Vector2 = cmd["move"]
	var want := Vector3(mv.x, 0.0, mv.y)
	if want.length() > 1.0:
		want = want.normalized()
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	match state:
		"livre":
			hv = hv.move_toward(want * SPEED, ACCEL * delta)
			if want.length() > 0.1:
				facing = want.normalized()
			if floor_now and cmd["jump"]:
				velocity.y = JUMP
			if cmd["punch"]:
				_start("soco")
				punch_done = false
				_face_target(2.3)
			elif cmd["parry"] and parry_cd <= 0.0:
				_start("parry")
				_face_target(3.0)
			elif cmd["sweep"] and sweep_cd <= 0.0 and floor_now:
				_start("rasteira")
				sweep_hits = []
				sweep_cd = SWEEP_CD
		"soco":
			hv = hv.move_toward(facing * (1.5 if st < PUNCH_WINDUP else 0.0), ACCEL * delta)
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
			hv = facing * lerpf(SWEEP_SPEED, 3.0, clampf(st / SWEEP_TIME, 0.0, 1.0))
			_sweep_check()
			if st >= SWEEP_TIME:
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
	velocity.x = hv.x
	velocity.z = hv.z
	velocity.y -= GRAV * delta
	move_and_slide()
	_keep_in_room()
	rotation.y = lerp_angle(rotation.y, atan2(facing.x, facing.z), clampf(delta * 14.0, 0.0, 1.0))
	_animate(delta, floor_now, hv.length())


func _keep_in_room() -> void:
	var flat := Vector2(position.x, position.z)
	var lim := arena_r - 0.4
	if flat.length() > lim:
		var n := flat.normalized()
		position.x = n.x * lim
		position.z = n.y * lim
		var vo := velocity.x * n.x + velocity.z * n.y
		if vo > 0.0:
			velocity.x -= n.x * vo
			velocity.z -= n.y * vo
	if position.y < -0.5:
		position.y = 0.05
		velocity.y = 0.0


func _step_seated(delta: float) -> void:
	if seat == null or not is_instance_valid(seat):
		stand()
		return
	var yaw := seat.rotation.y
	global_position = seat.global_position + Basis(Vector3.UP, yaw) * Vector3(0.0, 0.0, SEAT_BACK)
	rotation.y = yaw + PI
	facing = Vector3(sin(rotation.y), 0.0, cos(rotation.y))
	velocity = Vector3.ZERO
	if not belted:
		belt = minf(1.0, belt + delta / BELT_TIME)
		if belt >= 1.0:
			belted = true
			events.append("cinto")
	_pose_seated(delta)


func _step_falling(delta: float) -> void:
	if st > HANG_TIME:
		velocity.y -= GRAV * delta
		position += velocity * delta
		rotation.y += delta * 5.0
	model.animate(delta, "atordoado")
	if position.y < -7.0:
		out = true
		visible = false


# O voluntario.gd nao tem pose sentada (e nao pode ser mexido daqui), entao a pose e
# montada por fora: escreve direto nos angulos atuais do boneco e manda aplicar.
func _pose_seated(delta: float) -> void:
	model.clock += delta
	var pose := {"pivot_y": SEAT_DROP, "leg0_x": -1.5, "leg1_x": -1.5, "knee0": 1.4, "knee1": 1.4}
	if belted:
		var w := sin(model.clock * 8.0)
		pose["arm0_z"] = -2.5 + w * 0.3
		pose["arm1_z"] = 2.5 + w * 0.3
		pose["elb0"] = -0.5
		pose["elb1"] = -0.5
	else:
		# maos agarradas no cinto, tremendo
		var sh := sin(model.clock * 22.0) * 0.08
		pose["arm0_x"] = -0.55 + sh
		pose["arm1_x"] = -0.55 - sh
		pose["arm0_z"] = 0.25
		pose["arm1_z"] = -0.25
		pose["elb0"] = -1.5
		pose["elb1"] = -1.5
		pose["head_x"] = 0.15
	var k := clampf(delta * 18.0, 0.0, 1.0)
	for key in model.POSE_KEYS:
		var now: float = model.cur[key]
		var goal: float = pose.get(key, 0.0)
		model.cur[key] = lerpf(now, goal, k)
	model._apply()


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
			model.animate(delta, "parry")
		"rasteira":
			model.animate(delta, "rasteira")
		"levanta":
			model.animate(delta, "parado")
		"atordoado":
			model.animate(delta, "atordoado")
		_:
			model.animate(delta, "caido")


# ---------------------------------------------------------------- marionete (cliente de rede)

# No cliente o boneco nao simula: recebe do host onde esta e o que esta fazendo (net_apply)
# e so desliza ate la e anima (puppet_step).
var puppet := false
var net_pos := Vector3.ZERO
var net_yaw := 0.0
var net_floor := true
var net_speed := 0.0
var net_fresh := true


func make_puppet() -> void:
	puppet = true
	_solid(false)
	net_pos = position
	net_yaw = rotation.y


func net_apply(new_state: String, pos: Vector3, yaw: float, new_st: float, new_belt: float, is_belted: bool,
		floor_now: bool, is_out: bool, dt: float) -> void:
	var flat := Vector2(pos.x - net_pos.x, pos.z - net_pos.z).length()
	net_speed = lerpf(net_speed, flat / maxf(dt, 0.001), 0.5)
	net_pos = pos
	net_yaw = yaw
	net_floor = floor_now
	if new_state != state or absf(new_st - st) > 0.25:
		st = new_st
	state = new_state
	belt = new_belt
	belted = is_belted
	out = is_out
	visible = not is_out


func puppet_step(delta: float) -> void:
	st += delta
	if out:
		return
	var k := 1.0 - exp(-delta * 18.0)
	if net_fresh or position.distance_to(net_pos) > 3.0:
		position = net_pos
		rotation.y = net_yaw
		net_fresh = false
	else:
		position = position.lerp(net_pos, k)
		rotation.y = lerp_angle(rotation.y, net_yaw, k)
	facing = Vector3(sin(net_yaw), 0.0, cos(net_yaw))
	if state == "sentado":
		_pose_seated(delta)
	elif state == "caindo":
		model.animate(delta, "atordoado")
	else:
		_animate(delta, net_floor, net_speed)


# ---------------------------------------------------------------- golpes

# Vira pro alvo mais provavel: perto e de preferencia na frente. Ignora quem ja fechou o cinto.
func _face_target(max_dist: float) -> void:
	var best_dir := Vector3.ZERO
	var best := 99.0
	for o in others:
		if o == self or not o.hittable() or (o.state == "sentado" and o.belted):
			continue
		var d: Vector3 = o.global_position - global_position
		d.y = 0.0
		var l := d.length()
		if l < 0.05 or l > max_dist:
			continue
		var score := l - facing.dot(d / l) * 0.9
		if score < best:
			best = score
			best_dir = d / l
	if best < 90.0:
		facing = best_dir


func _punch() -> void:
	var target = null
	var best := PUNCH_RANGE
	for o in others:
		if o == self or not o.hittable():
			continue
		var d: Vector3 = o.global_position - global_position
		var dy := absf(d.y)
		d.y = 0.0
		var l := d.length()
		if l <= best and dy < 1.2 and (l < 0.2 or facing.dot(d / l) > 0.3):
			best = l
			target = o
	if target != null:
		target.receive_punch(self)


func receive_punch(att) -> void:
	if not hittable():
		return
	if state == "sentado":
		if belted:
			events.append("preso")
		else:
			dump(att.facing * 5.5 + Vector3.UP * 3.5)
		return
	if state == "parry" and st <= PARRY_WINDOW:
		events.append("bloqueio")
		att.stun(PARRY_STUN, -att.facing * 4.0 + Vector3.UP * 2.0)
		_start("livre")
		parry_cd = 0.15
		return
	if immune > 0.0:
		return
	events.append("soco")
	stun(PUNCH_STUN, att.facing * PUNCH_PUSH + Vector3.UP * 2.5)


func stun(time: float, push: Vector3) -> void:
	if not on_foot():
		return
	stun_dur = time
	velocity = push
	_start("atordoado")


func _sweep_check() -> void:
	for o in others:
		if o == self or not o.hittable() or sweep_hits.has(o):
			continue
		var d: Vector3 = o.global_position - global_position
		var dy := absf(d.y)
		d.y = 0.0
		if d.length() < SWEEP_REACH and dy < 0.5:
			sweep_hits.append(o)
			o.trip(self)


func trip(att) -> void:
	if not hittable():
		return
	if state == "sentado":
		if belted:
			events.append("preso")
		else:
			dump(att.facing * 4.5 + Vector3.UP * 3.0)
		return
	if immune > 0.0 or state == "caido" or not is_on_floor():
		return
	events.append("rasteira")
	velocity = att.facing * 4.5 + Vector3.UP * 3.0
	_start("caido")
