extends Node
# Animacoes procedurais do boneco e da cadeira (so visual, nada de fisica nem rede).
# Um no deste script fica como filho de cada jogador e roda igual no host, no local
# e no cliente: tudo sai do que ja existe em cada maquina (posicao da cadeira quadro
# a quadro, aim, firing, seated, has_gun e o estado da partida).
# No fim do arquivo tem a classe WorldFx (camera e pickups), filha do Main.

# ---- Numeros para brincar ----
const LEAN_TURN := 0.38        # quanto o corpo deita pro lado da curva (rad no bico todo virado)
const RECOIL_LEAN := 0.9       # quanto o boneco deita pra tras no coice da escopeta
const LEAN_THRUST := 0.24      # quanto joga o corpo pra tras com o extintor ligado (rad)
const LEAN_SMOOTH := 8.0       # rapidez com que o corpo acompanha (maior = mais seco)
const SPEED_FULL := 22.0       # velocidade (m/s) em que o panico chega no maximo
const ARM_RAISE := 2.3         # quanto o braco sobe no panico total (rad)
const ARM_FLAIL := 0.7         # amplitude da sacudida dos bracos (rad)
const ARM_FLAIL_SPEED := 13.0  # rapidez da sacudida
const HEAD_BOB := 0.28         # balanco da cabeca com a velocidade (rad)
const LEG_SWING := 0.09        # balanco das canelas (m)
const BREATH := 0.035          # respiracao parado (fracao da altura do tronco)
const READY_CROUCH := 0.3      # agachada na contagem regressiva (rad pra frente)
const READY_SHAKE := 0.035     # tremedeira na contagem (rad)
const WIN_BOUNCE := 0.14       # pulinho do vencedor (m)
const LOSE_SLUMP := 0.55       # quanto os perdedores murcham (rad pra frente)
const SQUASH_LAND := 0.26      # amassada maxima da cadeira ao pousar (fracao)
const SQUASH_BUMP := 0.14      # amassada numa batida leve
const SQUASH_STIFF := 260.0    # mola que desamassa
const SQUASH_DAMP := 14.0      # amortecimento da mola
const LAND_MIN := 3.0          # queda minima (m/s) pra contar como pouso
const BUMP_MIN := 2.5          # perda de velocidade (m/s) pra contar como batida leve
const BUMP_GAP := 0.3          # intervalo minimo entre duas amassadas (s)
const POP_SCALE := 0.45        # "pop" de escala quando o boneco volta pro assento
const POP_TIME := 0.3          # duracao do pop (s)

# ---- Camera e pickups (classe WorldFx) ----
const FOV_BASE := 65.0         # FOV normal da camera
const AIM_FOV := 46.0          # campo de visao mirando com a escopeta
const FOV_SPEED_ADD := 12.0    # graus a mais na velocidade maxima
const FOV_SMOOTH := 3.0
const SHAKE_SHOT := 0.22       # tremida no tiro de escopeta (perto)
const SHAKE_EJECT := 0.3       # tremida quando o proprio boneco e ejetado
const SHAKE_MAX := 0.45
const SHAKE_DECAY := 7.0       # rapidez com que a tremida some
const PICKUP_BOB := 0.22       # sobe e desce das escopetas na pista (m)
const PICKUP_BOB_SPEED := 2.4

const PIVOT := Vector3(0.0, 0.6, 0.0)   # quadril: o corpo gira em volta daqui
const ARM_HALF := 0.225                 # metade do comprimento do braco

var p                      # o jogador (player.gd)
var main                   # o Main
var limbs: Dictionary = {}
var rest_pos := {}         # nome -> posicao original
var chair_parts: Array = []   # [mesh, posicao, escala] dos pedacos visuais da cadeira

var t := 0.0
var phase := 0.0
var last_pos := Vector3.ZERO
var have_last := false
var vel := Vector3.ZERO    # velocidade estimada (suavizada)
var speed := 0.0
var panic := 0.0           # 0 parado .. 1 na velocidade maxima
var lean_roll := 0.0
var lean_pitch := 0.0
var arm_raise := 0.0
var squash := 0.0          # negativo = amassado, positivo = esticado
var squash_v := 0.0
var air_vy := 0.0
var bump_cd := 0.0
var pop := 0.0
var was_seated := true
var recoil := 0.0           # 1 logo apos atirar de escopeta, cai pra 0


func setup(player) -> void:
	p = player
	main = p.get_parent()
	limbs = p.limbs
	phase = float(p.index) * 1.7
	for k in limbs:
		var m: Node3D = limbs[k]
		rest_pos[k] = m.position
	for c in p.chair.get_children():
		if c is MeshInstance3D:
			chair_parts.append([c, c.position, c.scale])


func _game_state() -> int:
	if main == null:
		return 2
	var s = main.get("state")
	return int(s) if s != null else 2


func _process(delta: float) -> void:
	if p == null or p.chair == null or p.dummy == null or delta <= 0.0:
		return
	t += delta
	_track_motion(delta)
	_update_squash(delta)
	if p.seated and not was_seated:
		pop = 1.0
	was_seated = p.seated
	pop = maxf(pop - delta / POP_TIME, 0.0)
	if p.seated:
		_pose(delta)


# Estima a velocidade pela diferenca de posicao (serve no host e no cliente).
func _track_motion(delta: float) -> void:
	var pos: Vector3 = p.chair.global_position
	if have_last:
		var raw := (pos - last_pos) / delta
		if raw.length() > 90.0:
			raw = Vector3.ZERO  # teleporte (respawn), nao e movimento
			vel = Vector3.ZERO
			air_vy = 0.0
		var prev_flat := Vector2(vel.x, vel.z).length()
		vel = vel.lerp(raw, 1.0 - exp(-10.0 * delta))
		var flat := Vector2(vel.x, vel.z).length()
		# Pouso: vinha caindo e parou de cair
		air_vy = minf(air_vy, vel.y)
		if air_vy < -LAND_MIN and vel.y > -1.0:
			_bump(clampf(-air_vy / 12.0, 0.2, 1.0) * SQUASH_LAND)
			air_vy = 0.0
		elif vel.y > -1.0:
			air_vy = 0.0
		# Batida leve: perdeu velocidade de repente
		if (prev_flat - flat) / delta > BUMP_MIN * 10.0 and prev_flat > BUMP_MIN:
			_bump(SQUASH_BUMP)
	last_pos = pos
	have_last = true
	speed = vel.length()
	panic = clampf(speed / SPEED_FULL, 0.0, 1.0)


func _bump(amount: float) -> void:
	if bump_cd > 0.0:
		return
	bump_cd = BUMP_GAP
	# empurra a mola pra baixo; ela volta sozinha balancando
	squash_v = minf(squash_v, -amount * 16.0)


func _update_squash(delta: float) -> void:
	squash_v += (-SQUASH_STIFF * squash - SQUASH_DAMP * squash_v) * delta
	bump_cd = maxf(bump_cd - delta, 0.0)
	squash = clampf(squash + squash_v * delta, -0.32, 0.25)
	if absf(squash) < 0.0005 and absf(squash_v) < 0.005:
		squash = 0.0
		squash_v = 0.0
	for part in chair_parts:
		var m: MeshInstance3D = part[0]
		var rp: Vector3 = part[1]
		var rs: Vector3 = part[2]
		m.scale = rs * Vector3(1.0 - squash * 0.5, 1.0 + squash, 1.0 - squash * 0.5)
		m.position = Vector3(rp.x, rp.y * (1.0 + squash), rp.z)


func _pose(delta: float) -> void:
	var st := _game_state()
	var k := 1.0 - exp(-LEAN_SMOOTH * delta)
	var winner := -1
	if st == 3 and main != null and main.get("winner_index") != null:
		winner = int(main.get("winner_index"))
	var won: bool = st == 3 and winner == p.index
	var lost: bool = st == 3 and winner >= 0 and winner != p.index

	# ---- corpo: deita na curva, vai pra tras no empurrao ----
	var aim_n := clampf(p.aim / 1.1, -1.0, 1.0)
	var want_roll := -aim_n * LEAN_TURN
	var want_pitch := LEAN_THRUST if p.firing else 0.0
	var y_off := 0.0
	if st == 1:
		# contagem: agacha pra frente e treme
		want_pitch = -READY_CROUCH
		want_roll += sin(t * 43.0 + phase) * READY_SHAKE
	elif won:
		want_pitch = 0.12
		want_roll = sin(t * 6.0) * 0.18
		y_off = absf(sin(t * 7.0)) * WIN_BOUNCE
	elif lost:
		want_pitch = -LOSE_SLUMP
		want_roll = 0.0
	lean_roll = lerpf(lean_roll, want_roll, k)
	lean_pitch = lerpf(lean_pitch, want_pitch, k)

	# coice da escopeta: o boneco e jogado pra tras e a arma sobe
	recoil = maxf(recoil - delta * 2.2, 0.0)
	var kick := recoil * recoil
	if p.gun_node != null:
		p.gun_node.rotation.x = kick * 1.1
		p.gun_node.position.z = -0.25 + kick * 0.25

	var scale_f := 1.0 + POP_SCALE * sin(pop * PI)
	var b := Basis.from_euler(Vector3(lean_pitch + kick * RECOIL_LEAN, 0.0, lean_roll)).scaled(Vector3.ONE * scale_f)
	p.dummy.transform = Transform3D(b, PIVOT - b * PIVOT + Vector3(0.0, y_off + 0.55 * squash, 0.0))

	# ---- tronco: respiracao (mais forte parado) ----
	if limbs.has("torso"):
		var torso: Node3D = limbs["torso"]
		var breath := BREATH * (1.0 - panic * 0.7)
		torso.scale = Vector3(1.0, 1.0 + sin(t * 2.3 + phase) * breath, 1.0 + sin(t * 2.3 + phase) * breath * 0.6)

	# ---- rosto: arregala o olho com o panico (modelo.gd) ----
	if p.has_method("set_face"):
		p.set_face(1.0 if won else panic, t + phase)

	# ---- cabeca: balanca com a velocidade, cai quando perde ----
	if limbs.has("head"):
		var head: Node3D = limbs["head"]
		var hx := sin(t * 11.0 + phase) * HEAD_BOB * panic
		var hz := sin(t * 8.3 + phase * 2.0) * HEAD_BOB * panic - lean_roll * 0.6
		if lost:
			hx = -0.6
		elif st == 1:
			hx = -0.25
		head.rotation = Vector3(hx, 0.0, hz)

	# ---- bracos: sobem e sacodem com o panico ----
	var want_raise := panic * ARM_RAISE
	var flail := ARM_FLAIL * panic
	if p.has_gun:
		want_raise = 1.25   # segurando a escopeta
		flail *= 0.15
	if st == 1:
		want_raise = 0.9    # agarrado na cadeira
		flail = 0.08
	elif won:
		want_raise = 2.9
		flail = 0.3
	elif lost:
		want_raise = 0.0
		flail = 0.0
	arm_raise = lerpf(arm_raise, want_raise, k)
	for side in ["l", "r"]:
		var key: String = "arm_" + str(side)
		if not limbs.has(key):
			continue
		var arm: Node3D = limbs[key]
		var sf := -1.0 if side == "l" else 1.0
		var ph := phase + (0.0 if side == "l" else 2.1)
		var raise := arm_raise + sin(t * ARM_FLAIL_SPEED + ph) * flail
		var spread := sf * (0.12 + absf(sin(t * ARM_FLAIL_SPEED * 0.7 + ph)) * flail * 0.9)
		var ab := Basis.from_euler(Vector3(-raise, 0.0, spread))
		var rp: Vector3 = rest_pos[key]
		var shoulder := rp + Vector3(0.0, ARM_HALF, 0.0)
		arm.transform = Transform3D(ab, shoulder + ab * Vector3(0.0, -ARM_HALF, 0.0))

	# ---- canelas: balancam (a direita fica quieta durante a pernada) ----
	var swing := LEG_SWING * (0.35 + panic)
	if st == 3 and lost:
		swing = 0.0
	for side in ["l", "r"]:
		var key: String = "shin_" + str(side)
		if not limbs.has(key):
			continue
		var shin: Node3D = limbs[key]
		if side == "r" and (p.kick_anim > 0.0 or shin.rotation.x != 0.0):
			continue
		var rp: Vector3 = rest_pos[key]
		var ph := phase + (0.0 if side == "l" else PI)
		shin.position = rp + Vector3(0.0, absf(sin(t * 6.5 + ph)) * swing * 0.4, sin(t * 6.5 + ph) * swing)


# ======================================================================
# Efeitos de mundo: camera (FOV com a velocidade, tremida) e pickups boiando.
# Fica como filho do Main, entao roda depois do _process dele (camera ja posicionada).
class WorldFx extends Node:
	var main
	var shake := 0.0
	var t := 0.0
	var bob_base := {}
	var seated_prev := {}

	func setup(m) -> void:
		main = m

	# Chamado pelo Main em todo tiro (em todas as maquinas).
	func on_shot(origin: Vector3) -> void:
		if main == null or main.cam == null:
			return
		var d: float = main.cam.global_position.distance_to(origin)
		add_shake(SHAKE_SHOT * clampf(1.0 - d / 45.0, 0.15, 1.0))

	func add_shake(amount: float) -> void:
		shake = minf(shake + amount, SHAKE_MAX)

	func _process(delta: float) -> void:
		if main == null or main.cam == null:
			return
		t += delta
		var cam: Camera3D = main.cam

		# Pickups: sobe e desce (o giro ja e feito pelo Main)
		var pickups = main.get("pickups")
		if pickups is Array:
			for i in pickups.size():
				var pk = pickups[i]
				if not (pk is Dictionary) or not pk.has("node"):
					continue
				var node: Node3D = pk["node"]
				if not is_instance_valid(node):
					continue
				var id := node.get_instance_id()
				if not bob_base.has(id):
					bob_base[id] = node.position.y
				var base: float = bob_base[id]
				node.position.y = base + sin(t * PICKUP_BOB_SPEED + float(i) * 1.3) * PICKUP_BOB

		# Quem a camera desta maquina acompanha
		var mine = null
		if str(main.get("net_mode")) != "local":
			mine = main._mouse_player()
		var top_speed := 0.0
		for pl in main.players:
			if not is_instance_valid(pl) or pl.gone:
				continue
			var id2: int = pl.get_instance_id()
			var was: bool = seated_prev.get(id2, true)
			if was and not pl.seated:
				# ejetado: tremida forte se for o meu, fraca se for camera dividida
				if mine == null:
					add_shake(SHAKE_EJECT * 0.6)
				elif pl == mine:
					add_shake(SHAKE_EJECT)
			seated_prev[id2] = pl.seated
			if pl.anim != null and (mine == null or pl == mine):
				top_speed = maxf(top_speed, pl.anim.speed)

		# FOV abre com a velocidade (menos na mira em primeira pessoa)
		var want_fov := FOV_BASE
		if not main.get("aiming"):
			want_fov += FOV_SPEED_ADD * clampf(top_speed / SPEED_FULL, 0.0, 1.0)
		if main.get("gun_aim"):
			want_fov = AIM_FOV  # zoom ao mirar com a escopeta
		cam.fov = lerpf(cam.fov, want_fov, 1.0 - exp(-FOV_SMOOTH * delta))

		# Tremida: desloca o enquadramento, sem mexer na posicao da camera
		if shake > 0.002:
			cam.h_offset = randf_range(-1.0, 1.0) * shake
			cam.v_offset = randf_range(-1.0, 1.0) * shake
			shake *= exp(-SHAKE_DECAY * delta)
		elif shake != 0.0 or cam.h_offset != 0.0:
			shake = 0.0
			cam.h_offset = 0.0
			cam.v_offset = 0.0
