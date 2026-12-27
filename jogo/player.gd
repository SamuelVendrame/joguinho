extends Node3D
# Um jogador: cadeira de escritorio + boneco + extintor + ragdoll.

const Anim = preload("res://anim.gd")

const Shapes = preload("res://shapes.gd")
const Modelo = preload("res://modelo.gd")
const Perks = preload("res://perks.gd")
const Cosmetics = preload("res://cosmetics.gd")

# ---- Numeros para brincar ----
const THRUST := 300.0          # forca do extintor
const AIM_SPEED := 5.0         # velocidade de giro do bico (rad/s)
const AIM_MAX := 1.1           # ate onde o bico vira pra cada lado (rad)
const LEVER := 0.14            # distancia do bico ate o centro: mais = cadeira gira mais
const WOBBLE := 30.0           # tranco aleatorio do extintor (0 = sem caos)
const FUEL_DRAIN := 30.0       # gasto por segundo
const FUEL_REGEN := 22.0       # recarga por segundo
const CRASH_DV := 13.0         # batida de frente/lado (m/s perdidos num tick) que ejeta o boneco
const CRASH_DV_FALL := 24.0   # pancada vertical (queda alta) que ejeta
const TIP_LIMIT := 0.2         # quao tombada a cadeira pode ficar
const TIP_TIME := 1.3          # por quanto tempo tombada antes de ejetar
const UPRIGHT_K := 260.0       # forca que mantem a cadeira em pe, alinhada ao chao (0 = desliga)
const UPRIGHT_DAMP := 25.0     # amortecimento do balanco
const CHAIR_FRICTION := 0.04   # rodinha escorregadia
const GHOST_MIN_SPEED := 6.0    # so trata "quina invisivel" acima dessa velocidade
const GHOST_MIN_DV := 3.5       # ...e se a freada num tick for maior que isso
const AIR_SPIN := 110.0        # forca do giro no ar (A/D)
const AIR_SPIN_MAX := 9.0      # velocidade maxima de giro no ar (rad/s; 6.28 = uma volta por segundo)
const AIR_FLIP := 46.0         # tranco do mortal no ar (pernada)
const AIR_DAMP := 0.15         # no ar a cadeira gira solta
const GROUND_DAMP := 1.2       # no chao ela para de girar logo
const TRICK_MIN := 0.75        # voltas minimas pra valer manobra
const TRICK_BOOST := 70.0      # impulso de premio por volta
const TRICK_BOOST_MAX := 260.0
const RESEAT_TIME := 6.0        # segundos caido ate voltar sozinho pra cadeira
const RESEAT_SHATTER := 4.0     # idem quando foi despedacado por tiro
const KNOCK_PUSH := 90.0       # empurrao na cadeira no tiro de longe (knockdown)
const CHAIR_DAMP := 0.22       # freio do ar: menor = mantem mais o embalo em plano e subida
const HOP_FORCE := 14.0        # pulinho do boneco caido
const BLAST_KICK := 28.0       # quao longe o tiro de escopeta arremessa
const BLAST_LIFT := 12.0       # quao alto
const PIECE_BOUNCE := 0.8      # pedacos quicando (0 a 1)
const KICK_COOLDOWN := 0.7     # tempo entre pernadas (s)
const KICK_REACH := 2.2        # ate onde a perna alcanca uma parede/objeto (m)
const KICK_PUSH := 180.0       # empurrao pra longe do que foi chutado
const KICK_LIFT := 50.0        # levantadinha junto com o empurrao
const KICK_HOP := 90.0         # pulinho pra frente quando nao tem nada perto
const KICK_HOP_LIFT := 40.0
const KICK_ANIM := 0.2         # duracao da animacao da perna (s)

var index := 0
var device := "kb1"
var color := Color.WHITE

var chair: RigidBody3D
var dummy: Node3D
var nozzle: Node3D
var foam: CPUParticles3D

var aim := 0.0
var fuel := 100.0
var active := false
var seated := true

var torso: RigidBody3D
var ragdoll_nodes: Array[Node] = []
var eject_time := 0.0
var tipped_time := 0.0
var grace := 1.0
var hop_cd := 0.0
var prev_vel := Vector3.ZERO
var firing := false
var on_ground := true        # tem chao logo embaixo da cadeira
var air_time := 0.0
var spin_acc := 0.0          # giro acumulado no ar (rad)
var flip_acc := 0.0          # cambalhota acumulada no ar (rad)
var trick_free := false      # o jogador pediu manobra neste pulo: sem equilibrio automatico
var trick_text := ""         # ultima manobra acertada (o Main mostra na tela)
var trick_seq := 0           # sobe a cada manobra acertada
var ext_impulse := 0.0       # >0 logo apos um empurrao proposital (coice, tiro): nao tratar como quina

# ---- Escopeta ----
var has_gun := false
var shells := 0
var shatter := false         # levou tiro: o boneco sai em pedacos
var gun_node: Node3D
var hitbox: Area3D

# ---- Pernada ----
var kick_cd := 0.0
var kick_anim := 0.0
var kick_flag_prev := false
var kick_leg: MeshInstance3D
var kick_leg_rest := Vector3.ZERO

# ---- Perks (a logica fica no perks.gd) ----
var perk := 0
var perk_time := 0.0

# ---- Animacao (anim.gd) ----
var sockets := {}             # pontos vazios pra acessorios: head_top, face, back, torso_front
var face := {}                # pecas do rosto (modelo.gd mexe nelas em set_face)
var limbs := {}              # pedacos do boneco sentado: torso, head, arm_l/r, thigh_l/r, shin_l/r
var anim: Node

# ---- Visual (cosmetics.gd) ----
var look := {}               # categoria -> id do item; vazio = padrao

# ---- Online ----
var peer_id := 0
var puppet := false          # copia no cliente: sem fisica, so mostra o que o host manda
var use_net_input := false   # no host: jogador controlado por um cliente
var net_axis := 0.0
var net_fire := false
var gone := false            # jogador que desconectou
var rag_bodies: Array[RigidBody3D] = []
var rag_visual: Array[MeshInstance3D] = []
var rag_target: Array[Transform3D] = []
var target_xf := Transform3D.IDENTITY
var have_state := false

const PART_SIZES := [
	Vector3(0.42, 0.6, 0.24), Vector3(0.3, 0.3, 0.3),
	Vector3(0.11, 0.5, 0.11), Vector3(0.15, 0.6, 0.15),
	Vector3(0.11, 0.5, 0.11), Vector3(0.15, 0.6, 0.15),
]


# ---------------------------------------------------------------- entrada

static func dev_fire(dev: String) -> bool:
	if dev == "all":
		return dev_fire("kb1") or dev_fire("kb2") or dev_fire("joy0")
	if dev == "kb1":
		return Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_SPACE)
	if dev == "kb2":
		return Input.is_physical_key_pressed(KEY_UP)
	var joy := int(dev.substr(3))
	return Input.is_joy_button_pressed(joy, JOY_BUTTON_A) or Input.get_joy_axis(joy, JOY_AXIS_TRIGGER_RIGHT) > 0.5


static func dev_axis(dev: String) -> float:
	if dev == "all":
		return clampf(dev_axis("kb1") + dev_axis("kb2") + dev_axis("joy0"), -1.0, 1.0)
	if dev == "kb1":
		return float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
	if dev == "kb2":
		return float(Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_LEFT))
	var joy := int(dev.substr(3))
	var a := Input.get_joy_axis(joy, JOY_AXIS_LEFT_X)
	if absf(a) < 0.2:
		return 0.0
	return a


# ---------------------------------------------------------------- montagem

func build(spawn: Vector3) -> void:
	chair = RigidBody3D.new()
	chair.mass = 20.0
	var pm := PhysicsMaterial.new()
	pm.friction = CHAIR_FRICTION
	pm.bounce = 0.25
	chair.physics_material_override = pm
	chair.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	chair.center_of_mass = Vector3(0.0, 0.1, 0.0)
	chair.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	chair.linear_damp = CHAIR_DAMP
	chair.angular_damp = 1.2
	chair.continuous_cd = false  # com CCD a cadeira freia sozinha no chao liso em alta velocidade
	chair.can_sleep = false
	chair.freeze = true
	add_child(chair)
	chair.global_position = spawn
	chair.set_meta("player", self)

	# Area de acerto do boneco sentado (pros tiros); nao interfere na fisica
	hitbox = Area3D.new()
	hitbox.set_meta("player", self)
	chair.add_child(hitbox)
	var hb := CollisionShape3D.new()
	var hb_shape := BoxShape3D.new()
	hb_shape.size = Vector3(0.8, 1.5, 0.8)
	hb.shape = hb_shape
	hb.position = Vector3(0.0, 0.9, 0.0)
	hitbox.add_child(hb)

	# Cadeira: colisoes de sempre + visual novo (modelo.gd)
	Modelo.build_chair(chair, color)

	# Boneco sentado (so visual; a colisao e da cadeira)
	dummy = Node3D.new()
	chair.add_child(dummy)
	var skin := Color(0.95, 0.8, 0.65)
	var shirt := color.lightened(0.35)
	var pants := Color(0.2, 0.25, 0.45)
	Modelo.build_dummy(self, dummy, skin, shirt, pants)

	# Escopeta no colo (so aparece quando o jogador pega uma)
	gun_node = Node3D.new()
	gun_node.position = Vector3(0.0, 0.82, -0.25)
	gun_node.visible = false
	dummy.add_child(gun_node)
	Modelo.build_gun(gun_node)

	# Extintor: gira em volta do boneco
	nozzle = Node3D.new()
	nozzle.position = Vector3(0.0, 0.85, 0.3)
	dummy.add_child(nozzle)
	Modelo.build_extinguisher(nozzle)

	foam = CPUParticles3D.new()
	foam.position = Vector3(0.0, 0.0, 1.1)
	foam.emitting = false
	foam.amount = 90
	foam.lifetime = 0.6
	foam.local_coords = false
	foam.direction = Vector3(0.0, 0.0, 1.0)
	foam.spread = 14.0
	foam.initial_velocity_min = 9.0
	foam.initial_velocity_max = 14.0
	foam.gravity = Vector3(0.0, -2.0, 0.0)
	foam.scale_amount_min = 0.6
	foam.scale_amount_max = 1.5
	var puff := SphereMesh.new()
	puff.radius = 0.13
	puff.height = 0.26
	puff.radial_segments = 8
	puff.rings = 4
	var puff_mat := StandardMaterial3D.new()
	puff_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff_mat.albedo_color = Color(1.0, 1.0, 1.0)
	puff.material = puff_mat
	foam.mesh = puff
	nozzle.add_child(foam)

	# Animacoes procedurais (so visual)
	anim = Anim.new()
	add_child(anim)
	anim.setup(self)


func start_race() -> void:
	active = true
	grace = 1.0
	chair.freeze = false


func focus_position() -> Vector3:
	if not seated and is_instance_valid(torso):
		return torso.global_position
	if not seated and puppet and not rag_visual.is_empty():
		return rag_visual[0].global_position
	return chair.global_position


# Expressao do rosto (chamado pelo anim.gd): 0 = tranquilo, 1 = panico total.
func set_face(panic: float, t: float) -> void:
	Modelo.set_face(face, panic, t)


func give_gun(n: int) -> void:
	has_gun = true
	shells = n
	gun_node.visible = true


func use_shell() -> void:
	shells -= 1
	if shells <= 0:
		shells = 0
		has_gun = false
		gun_node.visible = false


# Tiro de escopeta de longe: nao despedaca, mas derruba o boneco da cadeira.
func knockdown(dir: Vector3) -> void:
	ext_impulse = 0.4
	chair.apply_central_impulse(dir * KNOCK_PUSH + Vector3.UP * 40.0)
	chair.apply_torque_impulse(Vector3(randf_range(-40.0, 40.0), randf_range(-20.0, 20.0), randf_range(-40.0, 40.0)))
	if seated:
		eject(dir * 7.0 + Vector3.UP * 5.0)


# Levou um tiro de escopeta: despedaca e voa.
func blast(dir: Vector3) -> void:
	ext_impulse = 0.4
	if Perks.absorb_blast(self, dir):
		return
	var kick := dir * BLAST_KICK + Vector3.UP * BLAST_LIFT
	if seated:
		shatter = true
		eject(kick)
		# a cadeira tambem sai capotando
		chair.apply_central_impulse(dir * 170.0 + Vector3.UP * 130.0)
		chair.apply_torque_impulse(Vector3(randf_range(-70.0, 70.0), randf_range(-70.0, 70.0), randf_range(-70.0, 70.0)))
	else:
		shatter = true
		eject_time = minf(eject_time, 1.0)
		for n in ragdoll_nodes:
			if is_instance_valid(n) and n is Joint3D:
				n.queue_free()
		for rb in rag_bodies:
			if is_instance_valid(rb):
				var spread := Vector3(randf_range(-5.0, 5.0), randf_range(0.0, 5.0), randf_range(-5.0, 5.0))
				rb.apply_central_impulse((kick + spread) * rb.mass)


# Pernada: empurra a cadeira pra longe da parede/objeto mais proximo.
# Sem nada por perto, da um pulinho pra frente. Roda no host/local, dentro da fisica.
func do_kick() -> bool:
	if not seated or gone or not active or kick_cd > 0.0:
		return false
	if Perks.dash(self):
		return true
	if not on_ground and air_time > 0.12:
		# no ar a pernada vira mortal pra tras
		kick_cd = KICK_COOLDOWN
		kick_anim = KICK_ANIM
		trick_free = true
		chair.apply_torque_impulse(chair.global_transform.basis.x * AIR_FLIP)
		return true
	kick_cd = KICK_COOLDOWN
	kick_anim = KICK_ANIM
	# Cadeira tombada: endireita antes
	if chair.global_transform.basis.y.dot(Vector3.UP) < 0.6:
		var yaw := chair.global_rotation.y
		chair.global_transform = Transform3D(Basis(Vector3.UP, yaw), chair.global_position + Vector3.UP * 0.4)
		chair.angular_velocity = Vector3.ZERO

	var space := get_world_3d().direct_space_state
	var origin := chair.global_position + Vector3.UP * 0.5
	var best := KICK_REACH + 1.0
	var best_hit := Vector3.ZERO
	var best_normal := Vector3.ZERO
	var best_col = null
	for i in 16:
		var ang := TAU * float(i) / 16.0
		var d := Vector3(sin(ang), 0.0, cos(ang))
		var q := PhysicsRayQueryParameters3D.create(origin, origin + d * KICK_REACH)
		q.exclude = [chair.get_rid(), hitbox.get_rid()]
		var res := space.intersect_ray(q)
		if res.is_empty():
			continue
		var n: Vector3 = res["normal"]
		if n.y > 0.7:
			continue  # chao/rampa nao conta como parede
		var hit: Vector3 = res["position"]
		var dist := origin.distance_to(hit)
		if dist < best:
			best = dist
			best_hit = hit
			best_normal = n
			best_col = res["collider"]

	if best_col != null:
		var away := origin - best_hit
		away.y = 0.0
		if away.length() < 0.05:
			away = best_normal
			away.y = 0.0
		if away.length() < 0.05:
			away = chair.global_transform.basis.z
		away = away.normalized()
		chair.apply_central_impulse(away * KICK_PUSH + Vector3.UP * KICK_LIFT)
		if best_col is RigidBody3D and not best_col.freeze:
			best_col.apply_central_impulse(-away * KICK_PUSH * 0.6)
	else:
		var fwd := -chair.global_transform.basis.z
		fwd.y = 0.0
		if fwd.length() < 0.05:
			fwd = Vector3(0.0, 0.0, -1.0)
		chair.apply_central_impulse(fwd.normalized() * KICK_HOP + Vector3.UP * KICK_HOP_LIFT)
	grace = 0.5  # a pernada nao conta como batida
	tipped_time = 0.0
	return true


func reset_to(pos: Vector3) -> void:
	respawn(pos)
	Perks.clear(self)
	kick_cd = 0.0
	kick_anim = 0.0
	has_gun = false
	shells = 0
	gun_node.visible = false
	fuel = 100.0
	aim = 0.0
	firing = false
	foam.emitting = false
	nozzle.rotation.y = 0.0
	air_time = 0.0
	spin_acc = 0.0
	flip_acc = 0.0
	trick_free = false
	trick_text = ""
	eject_time = 0.0
	tipped_time = 0.0
	active = false
	chair.freeze = true


func mark_gone() -> void:
	if not seated:
		reseat()
	gone = true
	visible = false
	chair.freeze = true
	chair.global_position = Vector3(0.0, -500.0, 0.0)


# ---------------------------------------------------------------- loop

func _physics_process(delta: float) -> void:
	if chair == null or not active or puppet or gone:
		return
	kick_cd = maxf(kick_cd - delta, 0.0)
	Perks.tick(self, delta)
	var fire := net_fire if use_net_input else dev_fire(device)
	var axis := net_axis if use_net_input else dev_axis(device)
	if seated:
		_seated_update(delta, fire, axis)
	else:
		_ragdoll_update(delta, fire)


func _seated_update(delta: float, fire: bool, axis: float) -> void:
	# O extintor funciona como motor de popa: virar o bico pra direita
	# empurra a traseira pra esquerda e a cadeira vira pra direita.
	aim = move_toward(aim, axis * AIM_MAX, AIM_SPEED * delta)
	nozzle.rotation.y = aim

	firing = fire and fuel > 0.0
	if firing:
		fuel = maxf(fuel - FUEL_DRAIN * delta * Perks.fuel_mult(self), 0.0)
		var b := chair.global_transform.basis
		var jet := b * Vector3(sin(aim), 0.0, cos(aim))
		var hand := b * Vector3(0.0, 0.25, LEVER)
		chair.apply_force(-jet * THRUST * Perks.thrust_mult(self), hand)
		chair.apply_torque(Vector3.UP * randf_range(-WOBBLE, WOBBLE))
	else:
		# Segurar com o tanque vazio faz o extintor engasgar, mas nunca trava de vez
		fuel = minf(fuel + FUEL_REGEN * delta, 100.0)
	foam.emitting = firing

	_keep_upright()
	_tricks(delta, axis)

	# Batida forte ou cadeira tombada = boneco voa
	grace -= delta
	ext_impulse -= delta
	var v := chair.linear_velocity
	if grace <= 0.0:
		var dv := v - prev_vel
		var dv_flat := Vector3(dv.x, 0.0, dv.z).length()
		# Emenda de pista e pouso mexem mais na vertical: isso nao conta como batida
		if _ghost_stop(dv):
			# freada sem nada na frente (quina invisivel da pista): devolve o embalo e segue
			chair.linear_velocity = Vector3(prev_vel.x, v.y, prev_vel.z)
			v = chair.linear_velocity
		elif dv_flat > CRASH_DV or absf(dv.y) > CRASH_DV_FALL:
			eject(Vector3.UP * 4.0)
		elif on_ground and chair.global_transform.basis.y.dot(Vector3.UP) < TIP_LIMIT:
			tipped_time += delta
			if tipped_time > TIP_TIME:
				eject(Vector3.UP * 3.0)
		else:
			tipped_time = 0.0
	prev_vel = v


# Verdadeiro quando a cadeira perdeu velocidade de repente sem ter nada na frente:
# e a fisica enroscando numa quina da pista, nao uma batida de verdade.
func _ghost_stop(dv: Vector3) -> bool:
	if ext_impulse > 0.0:
		return false
	var prev_flat := Vector3(prev_vel.x, 0.0, prev_vel.z)
	var dv_f := Vector3(dv.x, 0.0, dv.z)
	var speed := prev_flat.length()
	if speed < GHOST_MIN_SPEED or dv_f.length() < GHOST_MIN_DV:
		return false
	var dir := prev_flat / speed
	if dv_f.dot(dir) > -0.6 * dv_f.length():
		return false  # nao foi freada (foi empurrao de lado ou pra frente)
	var space := get_world_3d().direct_space_state
	var reach := 1.3 + speed * 0.06
	for ang in [0.0, 0.5, -0.5]:
		var a: float = ang
		var d := dir.rotated(Vector3.UP, a)
		for h in [0.3, 0.85]:
			var hh: float = h
			var from := chair.global_position + Vector3.UP * hh
			var q := PhysicsRayQueryParameters3D.create(from, from + d * reach)
			q.exclude = [chair.get_rid()]
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				var n: Vector3 = hit["normal"]
				if n.y < 0.7:
					return false  # tem parede/obstaculo de verdade na frente
	return true


# Mola que puxa a cadeira pra ficar em pe em relacao ao chao embaixo dela.
func _keep_upright() -> void:
	var target_up := Vector3.UP
	var from := chair.global_position + Vector3.UP * 0.5
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 3.5)
	q.exclude = [chair.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var near := false
	on_ground = false
	if not hit.is_empty():
		var n: Vector3 = hit["normal"]
		var hp: Vector3 = hit["position"]
		near = true
		on_ground = from.y - hp.y < 1.3
		if n.y > 0.6:
			target_up = n
	chair.angular_damp = GROUND_DAMP if on_ground else AIR_DAMP
	if UPRIGHT_K <= 0.0:
		return
	# No ar, depois que o jogador pediu manobra, a cadeira gira livre;
	# so volta a ajudar um pouco quando o chao esta chegando, pra dar pra pousar.
	var k := 1.0
	if not on_ground:
		if trick_free:
			k = 0.35 if near and chair.linear_velocity.y < 0.0 else 0.0
		else:
			k = 0.5
	if k <= 0.0:
		return
	var up := chair.global_transform.basis.y
	var w := chair.angular_velocity
	var w_tilt := w - up * w.dot(up)  # so o balanco, sem mexer no giro em torno do proprio eixo
	chair.apply_torque((up.cross(target_up) * UPRIGHT_K - w_tilt * UPRIGHT_DAMP) * k)


# Manobras: no ar, A/D gira e a pernada da mortal. Pousou em pe depois de girar = boost.
func _tricks(delta: float, axis: float) -> void:
	if not on_ground:
		air_time += delta
		var up := chair.global_transform.basis.y
		var w := chair.angular_velocity
		var wy := w.dot(up)
		if absf(axis) > 0.1 and air_time > 0.12:
			trick_free = true
			# acelera o giro ate um limite, pra nao virar liquidificador
			if -axis * wy < AIR_SPIN_MAX:
				chair.apply_torque(up * -axis * AIR_SPIN)
		spin_acc += absf(wy) * delta
		flip_acc += absf(w.dot(chair.global_transform.basis.x)) * delta
		return
	if air_time > 0.45 and chair.global_transform.basis.y.dot(Vector3.UP) > 0.55:
		var spins := spin_acc / TAU
		var flips := flip_acc / TAU
		var parts: Array[String] = []
		if spins >= TRICK_MIN:
			parts.append("GIRO %d" % (int(round(spins * 2.0)) * 180))
		if flips >= TRICK_MIN:
			var nf := int(round(flips))
			parts.append("MORTAL" if nf <= 1 else "MORTAL x%d" % nf)
		if not parts.is_empty():
			var total := (spins if spins >= TRICK_MIN else 0.0) + (flips if flips >= TRICK_MIN else 0.0)
			var v := chair.linear_velocity
			var dir := Vector3(v.x, 0.0, v.z)
			if dir.length() < 1.0:
				dir = -chair.global_transform.basis.z
				dir.y = 0.0
			chair.apply_central_impulse(dir.normalized() * minf(TRICK_BOOST * total, TRICK_BOOST_MAX))
			fuel = 100.0
			grace = maxf(grace, 0.5)
			ext_impulse = 0.3
			trick_text = " + ".join(parts)
			trick_seq += 1
	air_time = 0.0
	spin_acc = 0.0
	flip_acc = 0.0
	trick_free = false


func _ragdoll_update(delta: float, fire: bool) -> void:
	eject_time += delta
	hop_cd -= delta
	if not is_instance_valid(torso):
		reseat()
		return
	var to_chair := chair.global_position - torso.global_position
	if eject_time > (2.5 if shatter else 1.0) and to_chair.length() < 1.6:
		reseat()
		return
	if eject_time > (RESEAT_SHATTER if shatter else RESEAT_TIME):
		reseat()
		return
	# Segurar o botao do extintor faz o boneco se jogar na direcao da cadeira
	if eject_time > 1.0 and fire and hop_cd <= 0.0:
		hop_cd = 0.4
		var d := to_chair
		d.y = 0.0
		if d.length() > 0.01:
			d = d.normalized()
		torso.apply_central_impulse((d * 5.0 + Vector3.UP * 4.0) * HOP_FORCE)


# ---------------------------------------------------------------- ragdoll

func eject(kick: Vector3) -> void:
	if not seated or Perks.immune(self):
		return
	seated = false
	firing = false
	dummy.visible = false
	foam.emitting = false
	chair.linear_damp = 2.5  # cadeira vazia para logo, pra dar pra alcancar
	eject_time = 0.0
	hop_cd = 0.0

	var xf := chair.global_transform
	var vel := prev_vel + kick
	var skin := _part_color(1)
	var shirt := _part_color(0)
	var pants := _part_color(3)

	torso = _part(Vector3(0.42, 0.6, 0.24), xf * Vector3(0.0, 1.0, 0.1), 6.0, vel, shirt)
	var head := _part(Vector3(0.3, 0.3, 0.3), xf * Vector3(0.0, 1.5, 0.1), 1.5, vel, skin)
	_pin(torso, head, xf * Vector3(0.0, 1.32, 0.1))
	for s in [-1.0, 1.0]:
		var sf: float = s
		var arm := _part(Vector3(0.11, 0.5, 0.11), xf * Vector3(0.3 * sf, 1.0, 0.1), 1.0, vel, shirt)
		_pin(torso, arm, xf * Vector3(0.27 * sf, 1.25, 0.1))
		var leg := _part(Vector3(0.15, 0.6, 0.15), xf * Vector3(0.12 * sf, 0.45, 0.1), 2.0, vel, pants)
		_pin(torso, leg, xf * Vector3(0.12 * sf, 0.72, 0.1))


func _part(size: Vector3, pos: Vector3, mass: float, vel: Vector3, col: Color) -> RigidBody3D:
	var rb := RigidBody3D.new()
	rb.mass = mass
	rb.angular_damp = 0.4
	var pm := PhysicsMaterial.new()
	pm.friction = 0.6
	pm.bounce = 0.3
	rb.physics_material_override = pm
	add_child(rb)
	rb.set_meta("player", self)
	if shatter:
		vel += Vector3(randf_range(-7.0, 7.0), randf_range(0.0, 8.0), randf_range(-7.0, 7.0))
		pm.bounce = PIECE_BOUNCE
		rb.angular_damp = 0.05
	rb.global_position = pos
	rb.global_transform.basis = chair.global_transform.basis
	var part_shape := BoxShape3D.new()
	part_shape.size = size
	var part_col := CollisionShape3D.new()
	part_col.shape = part_shape
	rb.add_child(part_col)
	Modelo.rag_piece(rb, PART_SIZES.find(size), col)
	rb.add_collision_exception_with(chair)
	rb.linear_velocity = vel
	var spin := 25.0 if shatter else 6.0
	rb.angular_velocity = Vector3(randf_range(-spin, spin), randf_range(-spin, spin), randf_range(-spin, spin))
	ragdoll_nodes.append(rb)
	rag_bodies.append(rb)
	return rb


func _pin(a: RigidBody3D, b: RigidBody3D, pos: Vector3) -> void:
	if shatter:
		return  # sem juntas: cada pedaco voa pra um lado
	var j := PinJoint3D.new()
	add_child(j)
	j.global_position = pos
	j.node_a = j.get_path_to(a)
	j.node_b = j.get_path_to(b)
	ragdoll_nodes.append(j)


func reseat() -> void:
	for n in ragdoll_nodes:
		if is_instance_valid(n):
			n.queue_free()
	ragdoll_nodes.clear()
	rag_bodies.clear()
	shatter = false
	torso = null
	var yaw := chair.global_rotation.y
	var pos := chair.global_position + Vector3.UP * 0.6
	chair.global_transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	chair.linear_velocity = Vector3.ZERO
	chair.angular_velocity = Vector3.ZERO
	chair.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	chair.linear_damp = CHAIR_DAMP
	dummy.visible = true
	seated = true
	grace = 1.0
	tipped_time = 0.0
	prev_vel = Vector3.ZERO


func respawn(pos: Vector3) -> void:
	if not seated:
		reseat()
	chair.global_transform = Transform3D(Basis.IDENTITY, pos)
	chair.linear_velocity = Vector3.ZERO
	chair.angular_velocity = Vector3.ZERO
	grace = 1.5
	tipped_time = 0.0
	prev_vel = Vector3.ZERO


# ---------------------------------------------------------------- online

# Cor de cada pedaco do ragdoll, seguindo o visual escolhido (cosmetics.gd).
func _part_color(i: int) -> Color:
	return Cosmetics.part_color(self, i)


# Host: escreve o estado deste jogador no pacote.
func write_state(out: PackedFloat32Array) -> void:
	Shapes.put_xf(out, chair.global_transform)
	out.append(aim)
	out.append(fuel)
	var flags := 0
	if firing:
		flags += 1
	if seated:
		flags += 2
	if gone:
		flags += 4
	if has_gun:
		flags += 8
	flags += 16 * clampi(shells, 0, 3)
	if shatter:
		flags += 1024
	if kick_anim > 0.0:
		flags += 64
	flags += 128 * clampi(perk, 0, 7)
	out.append(float(flags))
	if not seated:
		for i in 6:
			if i < rag_bodies.size() and is_instance_valid(rag_bodies[i]):
				Shapes.put_xf(out, rag_bodies[i].global_transform)
			else:
				Shapes.put_xf(out, chair.global_transform)
	out.append(perk_time)


# Cliente: le o estado deste jogador e devolve a posicao seguinte no pacote.
func read_state(d: PackedFloat32Array, o: int) -> int:
	target_xf = Shapes.get_xf(d, o)
	o += 7
	aim = d[o]
	fuel = d[o + 1]
	var flags := int(d[o + 2])
	o += 3
	firing = (flags & 1) != 0
	var now_seated := (flags & 2) != 0
	gone = (flags & 4) != 0
	has_gun = (flags & 8) != 0
	shells = (flags >> 4) & 3
	shatter = (flags & 1024) != 0
	gun_node.visible = has_gun
	var kicking := (flags & 64) != 0
	if kicking and not kick_flag_prev:
		kick_anim = KICK_ANIM
	kick_flag_prev = kicking
	perk = (flags >> 7) & 7
	visible = not gone
	if now_seated != seated:
		seated = now_seated
		dummy.visible = seated
		if seated:
			_clear_rag_visual()
	if not seated:
		var fresh := rag_visual.is_empty()
		if fresh:
			for i in 6:
				rag_visual.append(Modelo.rag_piece(self, i, _part_color(i)))
				rag_target.append(Transform3D.IDENTITY)
		for i in 6:
			rag_target[i] = Shapes.get_xf(d, o)
			o += 7
			if fresh:
				rag_visual[i].global_transform = rag_target[i]
	perk_time = d[o]
	o += 1
	if not have_state:
		chair.global_transform = target_xf
	have_state = true
	return o


func _clear_rag_visual() -> void:
	for m in rag_visual:
		m.queue_free()
	rag_visual.clear()
	rag_target.clear()


func _process(delta: float) -> void:
	if chair == null:
		return
	# Animacao da pernada (vale no host, local e no cliente)
	if kick_leg != null:
		if kick_anim > 0.0:
			kick_anim = maxf(kick_anim - delta, 0.0)
			var w := sin((1.0 - kick_anim / KICK_ANIM) * PI)
			kick_leg.position = kick_leg_rest + Vector3(0.0, 0.28, -0.4) * w
			kick_leg.rotation.x = 1.4 * w
		elif kick_leg.rotation.x != 0.0:
			kick_leg.position = kick_leg_rest
			kick_leg.rotation.x = 0.0
	if not puppet or not have_state:
		return
	var k := 1.0 - exp(-18.0 * delta)
	# teleporte (reinicio, respawn): pula direto em vez de atravessar o mapa deslizando
	if chair.global_position.distance_to(target_xf.origin) > 12.0:
		chair.global_transform = target_xf
	else:
		chair.global_transform = chair.global_transform.interpolate_with(target_xf, k)
	nozzle.rotation.y = aim
	foam.emitting = firing and seated
	for i in rag_visual.size():
		rag_visual[i].global_transform = rag_visual[i].global_transform.interpolate_with(rag_target[i], k)
