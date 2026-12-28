extends Node3D
# Bracos e pernas da primeira pessoa (filho da camera).
#
# Cada membro tem DOIS segmentos (braco + antebraco, coxa + canela) e e resolvido por uma IK de
# 2 ossos: a raiz (ombro/quadril) fica presa FORA da tela, embaixo da camera, e o codigo so diz
# onde a mao/o pe deve estar; o cotovelo/joelho sai da conta. Assim o braco sempre "entra" pela
# borda da tela e nunca aparece a ponta de tras dele, em pose nenhuma. Como a peca e filha da
# camera, olhar pra cima/baixo nao muda nada disso.
#
# O movimento nao e lerp entre poses: cada estado do lutador da um ALVO pra mao em funcao de
# (state, st) com curvas de antecipacao/impacto/recuperacao, e a mao persegue esse alvo com uma
# mola amortecida (passa um tico e assenta). O cotovelo e o giro do punho tem molas mais lentas,
# entao chegam depois da mao (sobreposicao). Pancadas viram empurrao na velocidade da mola.
# Tudo sai de state/st: se a rede der um salto pequeno no st, a mola engole sem pular.
#
# Eixos da camera: -Z frente, +X direita, +Y cima. As poses sao escritas pro lado DIREITO; o
# esquerdo e o espelho (x trocado). Custo: 22 malhas pequenas sem sombra, 4 IKs por quadro,
# nenhuma alocacao por quadro.

const Estilo = preload("res://estilo.gd")

const SUIT := Color(0.949, 0.404, 0.11)

const ARM_UP := 0.40          # ombro -> cotovelo
const ARM_LO := 0.36          # cotovelo -> pulso
const LEG_UP := 0.50
const LEG_LO := 0.50
# raizes: sempre fora do campo de visao (y bem abaixo, z quase no olho)
const SHOULDER := Vector3(0.21, -0.43, 0.06)
const HIP := Vector3(0.10, -0.56, 0.10)

# ---- alvos do PULSO direito (o punho fica 5 cm adiante) e pra onde o cotovelo aponta ----
const P_DOWN := Vector3(0.10, -1.0, -0.25)      # cotovelo pra baixo, fechado (antebraco em pe)
const P_OUT := Vector3(1.0, -0.45, 0.3)         # cotovelo aberto pro lado
const P_LOW := Vector3(0.6, -1.0, 0.2)          # meio aberto, mas ainda embaixo da tela
const G_REAR := Vector3(0.275, -0.290, -0.43)   # guarda: mao de tras (direita)
const G_LEAD := Vector3(0.250, -0.268, -0.50)   # guarda: mao da frente (esquerda), mais adiantada
const CHIN := Vector3(0.190, -0.240, -0.48)     # mao que nao bate: sobe pro queixo
const COIL := Vector3(0.340, -0.31, -0.36)      # soco armado: punho recolhido do lado
const JAB := Vector3(0.030, -0.150, -0.62)      # soco esticado, logo abaixo da mira
const PARRY_X := Vector3(-0.13, -0.01, -0.47)  # parry perfeito: antebracos cruzados na frente
const PARRY_X2 := Vector3(-0.10, -0.08, -0.40)  # (o outro braco cruza por tras)
const HOLD := Vector3(0.195, -0.075, -0.40)     # guarda segurada: punhos altos, um de cada lado
const SLIDE_H := Vector3(0.45, -0.32, -0.40)    # deslize: maos baixas e abertas
const KICK_H := Vector3(0.62, -0.28, -0.46)     # voadora: bracos jogados pra tras
const FLUNG := Vector3(0.50, -0.07, -0.40)      # pancada: bracos abertos pelo tranco
const DIZZY := Vector3(0.37, -0.40, -0.45)      # tonto: bracos moles, baixos
const AIR := Vector3(0.40, -0.30, -0.45)
const FALL_UP := Vector3(0.40, 0.06, -0.52)     # caindo: os bracos sobem antes de sumir
const GONE := Vector3(0.50, -0.98, -0.22)       # fora da tela
const BROKEN := Vector3(0.58, -0.38, -0.34)     # guarda quebrada: jogados pra fora e pra baixo
const HAMMER_UP := Vector3(0.085, 0.10, -0.40)  # pisao: as duas maos sobem juntas...
const HAMMER_DN := Vector3(0.06, -0.37, -0.60)  # ...e descem no chao

# ---- alvos do TORNOZELO direito e pra onde o joelho aponta ----
const K_UP := Vector3(0.12, 1.0, 0.0)
const LEG_HIDE := Vector3(0.13, -1.08, -0.30)
const LEG_SLIDE_A := Vector3(0.105, -0.40, -0.85)   # esticada
const LEG_SLIDE_B := Vector3(0.20, -0.44, -0.80)   # a outra dobrada, joelho alto
const LEG_CHAMBER := Vector3(0.09, -0.66, -0.52)    # voadora: recolhe...
const LEG_KICK := Vector3(0.03, -0.25, -0.95)      # ...e estica no meio-baixo da tela


# Um membro de dois ossos. Guarda a mola da ponta (p, v), o joelho/cotovelo suavizado e os
# alvos do quadro. Criado uma vez no build; por quadro so mexe em numeros.
class Limb:
	var up: MeshInstance3D
	var lo: MeshInstance3D
	var side := 1.0
	var l1 := 0.4
	var l2 := 0.36
	var root0 := Vector3.ZERO
	var root := Vector3.ZERO
	var p := Vector3.ZERO          # ponta (pulso/tornozelo), no espaco do lado direito
	var v := Vector3.ZERO
	var pole := Vector3.DOWN
	var roll := 0.0
	var roll_v := 0.0
	var ax := Vector3.RIGHT        # ultimo eixo lateral valido (se a conta degenerar)
	# alvos do quadro
	var gp := Vector3.ZERO
	var gpole := Vector3.DOWN
	var groll := 0.0
	var groot := Vector3.ZERO
	var w := 16.0                  # rigidez da mola (rad/s)
	var z := 0.7                   # amortecimento (1 = sem passar do ponto)
	var wp := 14.0                 # rapidez do cotovelo/joelho


var arm_r: Limb
var arm_l: Limb
var leg_r: Limb
var leg_l: Limb

var t_acc := 0.0               # relogio proprio (respiracao, tremor)
var step_ph := 0.0             # fase do passo
var loco := 0.0                # 0 parado .. 1+ correndo, suavizado
var free_k := 1.0              # quanto o balanco de guarda vale (some nos golpes)
var sway := Vector2.ZERO
var sway_v := Vector2.ZERO
var kick := Vector3.ZERO       # tranco do conjunto todo (mola)
var kick_v := Vector3.ZERO
var yaw := 0.0                 # giro do tronco (ombro entra junto no soco)
var yaw_v := 0.0
var g_yaw := 0.0
var last_state := ""
var last_blocked := 9.0
var last_floor := true
var last_vy := 0.0
var last_kick_hit := false
var built := false


func build(cfg: Dictionary) -> void:
	var skin: Color = cfg.get("skin", Color(0.89, 0.79, 0.68))
	var wing: Color = cfg.get("wing", Color(0.24, 0.55, 0.95))
	var m_suit := Estilo.toon(SUIT, false)
	var m_skin := Estilo.toon(skin, false)
	var m_wing := Estilo.toon(wing, false)
	var m_white := Estilo.toon(Color(0.96, 0.95, 0.93), false)
	var m_dark := Estilo.toon(Color(0.23, 0.25, 0.31), false)
	# malhas compartilhadas entre os dois lados
	var up_m := _capsule(0.064, ARM_UP)
	var lo_m := _capsule(0.064, ARM_LO)
	var fist_m := _sphere(0.092, 12, 6)
	var thumb_m := _sphere(0.036, 8, 4)
	var finger_m := _capsule(0.043, 0.095)
	var th_m := _capsule(0.068, LEG_UP)
	var sh_m := _capsule(0.06, LEG_LO)
	var shoe_m := _sphere(0.12, 12, 6)
	for i in 2:
		var a := Limb.new()
		a.side = 1.0 if i == 0 else -1.0
		a.l1 = ARM_UP
		a.l2 = ARM_LO
		a.root0 = SHOULDER
		a.up = _mi(self, up_m, m_suit, Vector3.ZERO, 0.007)
		# O antebraco e a propria malha da capsula (eixo Y = cotovelo -> pulso); aneis e punho
		# sao filhos dela, entao nao precisa de no vazio no meio.
		a.lo = _mi(self, lo_m, m_suit, Vector3.ZERO, 0.007)
		# punho da manga na cor do jogador: e o que mais aparece na guarda
		_ring(a.lo, 0.068, 0.055, m_wing, ARM_LO * 0.5 - 0.03)
		# Punho fechado em 3 pecas: a palma, a fileira dos dedos dobrados atravessada na frente
		# (da a cara chata de punho) e o polegar por cima dela. Eixos do antebraco: +Y vai pro
		# punho, -X e o lado do polegar, e as costas da mao ficam em +Z no braco direito.
		var fy := ARM_LO * 0.5 + 0.05
		var palm := _mi(a.lo, fist_m, m_skin, Vector3(0.0, fy, 0.0), 0.006)
		palm.scale = Vector3(1.0, 0.92, 0.8)
		var fingers := _mi(a.lo, finger_m, m_skin, Vector3(0.0, fy + 0.062, -a.side * 0.012), 0.006)
		fingers.rotation.z = PI / 2.0
		var thumb := _mi(a.lo, thumb_m, m_skin, Vector3(-0.062, fy + 0.045, -a.side * 0.058), 0.005)
		thumb.scale = Vector3(1.25, 1.0, 0.9)
		if i == 0:
			arm_r = a
		else:
			arm_l = a
		var l := Limb.new()
		l.side = a.side
		l.l1 = LEG_UP
		l.l2 = LEG_LO
		l.root0 = HIP
		l.up = _mi(self, th_m, m_suit, Vector3.ZERO, 0.008)
		l.lo = _mi(self, sh_m, m_suit, Vector3.ZERO, 0.008)
		_ring(l.lo, 0.064, 0.05, m_wing, LEG_LO * 0.5 - 0.06)
		# tenis: a sola fica virada pra camera quando a perna estica pra frente
		var shoe := _mi(l.lo, shoe_m, m_dark, Vector3(0.088, LEG_LO * 0.5 + 0.045, 0.0), 0.008)
		shoe.scale = Vector3(1.45, 0.62, 0.82)
		var sole := _mi(l.lo, shoe_m, m_white, Vector3(0.088, LEG_LO * 0.5 + 0.10, 0.0), 0.006)
		sole.scale = Vector3(1.5, 0.22, 0.86)
		if i == 0:
			leg_r = l
		else:
			leg_l = l
	_snap()
	built = true


func _capsule(r: float, length: float) -> CapsuleMesh:
	var cap := CapsuleMesh.new()
	cap.radius = r
	cap.height = length + r * 2.0      # as pontas redondas se encaixam na junta
	cap.radial_segments = 12
	cap.rings = 3
	return cap


func _sphere(r: float, segs: int, rings: int) -> SphereMesh:
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = segs
	sm.rings = rings
	return sm


func _mi(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, width: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	if width > 0.0:
		Estilo.outline(mi, width)
	return mi


func _ring(parent: Node3D, r: float, h: float, mat: Material, y: float) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 12
	cm.rings = 1
	_mi(parent, cm, mat, Vector3(0.0, y, 0.0), 0.0)


# Poe tudo na guarda, parado (comeco do duelo).
func _snap() -> void:
	_reset(arm_r, G_REAR, P_DOWN)
	_reset(arm_l, G_LEAD, P_DOWN)
	_reset(leg_r, LEG_HIDE, K_UP)
	_reset(leg_l, LEG_HIDE, K_UP)
	for l: Limb in [arm_r, arm_l, leg_r, leg_l]:
		_solve(l)
	_show_leg(leg_r, false)
	_show_leg(leg_l, false)


func _reset(l: Limb, p: Vector3, pole: Vector3) -> void:
	l.p = p
	l.v = Vector3.ZERO
	l.pole = pole
	l.root = l.root0
	l.roll = 0.0
	l.roll_v = 0.0


func _show_leg(l: Limb, on: bool) -> void:
	l.up.visible = on
	l.lo.visible = on


# ---------------------------------------------------------------- curvas

static func _ss(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / maxf(b - a, 0.0001), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _out3(x: float) -> float:      # sai rapido e freia
	var t := 1.0 - clampf(x, 0.0, 1.0)
	return 1.0 - t * t * t


static func _in2(x: float) -> float:       # comeca devagar e chicoteia
	var t := clampf(x, 0.0, 1.0)
	return t * t


func _num(f, key: String, def: float) -> float:
	var val: Variant = f.get(key)
	if val is float or val is int:
		return float(val)
	return def


func _goal(l: Limb, p: Vector3, pole: Vector3, roll: float, w: float, z: float) -> void:
	l.gp = p
	l.gpole = pole
	l.groll = roll
	l.w = w
	l.z = z
	l.wp = 14.0
	l.groot = Vector3.ZERO


# ---------------------------------------------------------------- quadro

# f = o lutador; speed = velocidade no chao; on_floor; look_d = quanto o olhar girou neste
# quadro (x = lado, y = cima/baixo), pros bracos atrasarem um tico.
func update(delta: float, f, speed: float, on_floor: bool, look_d: Vector2) -> void:
	if not built:
		return
	var dt := clampf(delta, 0.0005, 0.05)
	var state: String = f.state
	var st: float = f.st
	t_acc += dt
	# ---- balanco de base: respiracao, passo, ar ----
	var moving: bool = state == "livre" and on_floor and speed > 0.6
	loco = lerpf(loco, clampf(speed / 5.6, 0.0, 1.7) if moving else 0.0, 1.0 - exp(-dt * 9.0))
	if moving:
		step_ph += dt * (5.0 + speed * 1.3)
	var free_now: bool = state == "livre" or state == "levanta"
	free_k = lerpf(free_k, 1.0 if free_now else 0.0, 1.0 - exp(-dt * 12.0))
	var sn := sin(step_ph)
	var breath := sin(t_acc * 1.9)
	# os dois descem juntos a cada passada e um vai pra frente enquanto o outro volta
	var bob_y := (-absf(sn) * 0.014 * loco + breath * 0.005) * free_k
	var bob_alt := sn * loco * free_k
	g_yaw = 0.0
	# ---- alvos por estado ----
	var leg_on_r := false
	var leg_on_l := false
	_goal(leg_r, LEG_HIDE, K_UP, 0.0, 17.0, 1.0)
	_goal(leg_l, LEG_HIDE, K_UP, 0.0, 17.0, 1.0)
	_goal(arm_r, G_REAR + Vector3(0.004 * bob_alt, bob_y + 0.007 * bob_alt, 0.022 * bob_alt), P_DOWN, 0.0, 16.0, 0.62)
	_goal(arm_l, G_LEAD + Vector3(-0.004 * bob_alt, bob_y - 0.007 * bob_alt, -0.022 * bob_alt), P_DOWN, 0.0, 16.0, 0.62)
	var gone := false
	match state:
		"livre":
			if not on_floor:
				# no ar os bracos abrem e atrasam contra a subida/queda
				var vy: float = 0.0 if f.puppet else clampf(f.velocity.y, -12.0, 9.0)
				var lag := Vector3(0.0, clampf(-vy * 0.011, -0.07, 0.09), 0.0)
				_goal(arm_r, AIR + lag, P_OUT, 0.25, 13.0, 0.7)
				_goal(arm_l, AIR + lag + Vector3(-0.02, 0.02, -0.03), P_OUT, 0.25, 13.0, 0.7)
		"soco":
			if f.punch_n % 2 == 1:
				_punch(arm_r, arm_l, st, f.PUNCH_WINDUP, f.PUNCH_TIME, G_REAR, G_LEAD)
			else:
				_punch(arm_l, arm_r, st, f.PUNCH_WINDUP, f.PUNCH_TIME, G_LEAD, G_REAR)
				g_yaw = -g_yaw
		"parry":
			_parry(st, f.PARRY_WINDOW, _num(f, "PARRY_HOLD", 3.0))
		"rasteira":
			# Pose parada e limpa: uma perna esticada, a outra dobrada, maos baixas. A vida vem
			# so de uma respirada lenta e de inclinar com a curva (sway), sem tremedeira.
			var ease_in := _out3(st / 0.16)
			var drift := sin(t_acc * 2.3) * 0.006
			_goal(arm_r, SLIDE_H + Vector3(0.0, drift, 0.0), P_LOW, 0.5, 15.0, 0.85)
			_goal(arm_l, SLIDE_H + Vector3(-0.04, 0.02 - drift, -0.04), P_LOW, 0.5, 15.0, 0.85)
			_goal(leg_r, LEG_HIDE.lerp(LEG_SLIDE_A, ease_in) + Vector3(0.0, drift * 0.5, 0.0), K_UP, 0.0, 26.0, 0.8)
			_goal(leg_l, LEG_HIDE.lerp(LEG_SLIDE_B, ease_in) + Vector3(0.0, -drift * 0.5, 0.0), Vector3(0.6, 1.0, 0.0), 0.0, 22.0, 0.8)
			leg_on_r = true
			leg_on_l = true
		"voadora":
			# recolhe o joelho e estica seco; os bracos vao pra tras pra equilibrar
			var ext := _in2(_ss(0.02, 0.085, st))
			var tgt := LEG_HIDE.lerp(LEG_CHAMBER, _out3(st / 0.03)).lerp(LEG_KICK, ext)
			_goal(leg_r, tgt, Vector3(0.25, 1.0, 0.0), 0.0, 30.0 + 50.0 * ext, 0.82)
			leg_r.groot = Vector3(-0.03, 0.02, -0.10) * ext       # o quadril entra no chute
			leg_r.wp = 26.0
			leg_on_r = true
			var back := _out3(st / 0.12)
			_goal(arm_r, G_REAR.lerp(KICK_H, back), P_OUT, 0.6, 24.0, 0.7)
			_goal(arm_l, G_LEAD.lerp(KICK_H + Vector3(0.03, 0.05, 0.02), back), P_OUT, 0.6, 24.0, 0.7)
		"pouso":
			# amortece a queda: maos descem e voltam
			var dip := sin(clampf(st / 0.32, 0.0, 1.0) * PI)
			_goal(arm_r, G_REAR + Vector3(0.05, -0.10, 0.03) * dip, P_DOWN, 0.2 * dip, 20.0, 0.75)
			_goal(arm_l, G_LEAD + Vector3(0.05, -0.10, 0.03) * dip, P_DOWN, 0.2 * dip, 20.0, 0.75)
		"levanta":
			# saindo do deslize: empurra o chao e sobe pra guarda
			var up := _ss(0.0, 0.2, st)
			_goal(arm_r, SLIDE_H.lerp(G_REAR, up) + Vector3(0.0, -0.06 * sin(up * PI), 0.0), P_LOW.lerp(P_DOWN, up), 0.5 * (1.0 - up), 18.0, 0.75)
			_goal(arm_l, SLIDE_H.lerp(G_LEAD, up) + Vector3(0.0, -0.06 * sin(up * PI), 0.0), P_LOW.lerp(P_DOWN, up), 0.5 * (1.0 - up), 18.0, 0.75)
		"atordoado":
			_stunned(st, _num(f, "stun_dur", 0.4))
		"caido", "ko":
			# os bracos sobem com a queda e depois saem por baixo da tela (nada de sumir no ato)
			var fall := _ss(0.16, 0.5, st)
			_goal(arm_r, FALL_UP.lerp(GONE, fall), P_OUT, 0.4, lerpf(26.0, 11.0, fall), 0.9)
			_goal(arm_l, (FALL_UP + Vector3(0.05, -0.07, 0.04)).lerp(GONE, fall), P_OUT, 0.4, lerpf(26.0, 11.0, fall), 0.9)
			gone = st > 0.3
		"pisao":
			_hammer(st)
	# guarda quebrada (campo do agente de combate; pode nao existir): bracos jogados pra fora
	var gb := _num(f, "guard_broken_t", 99.0)
	if gb < 0.55 and not gone:
		var k := 1.0 - _ss(0.22, 0.55, gb)
		_goal(arm_r, arm_r.gp.lerp(BROKEN, k), arm_r.gpole.lerp(P_OUT, k), lerpf(arm_r.groll, 0.7, k), lerpf(arm_r.w, 38.0, k), 0.7)
		_goal(arm_l, arm_l.gp.lerp(BROKEN + Vector3(-0.04, 0.06, 0.0), k), arm_l.gpole.lerp(P_OUT, k), lerpf(arm_l.groll, 0.7, k), lerpf(arm_l.w, 38.0, k), 0.7)
	# ---- pancadas: viram empurrao na mola (a mao vai e volta sozinha) ----
	if state != last_state:
		if state == "atordoado" or state == "caido" or state == "ko":
			arm_r.v += Vector3(1.6, 1.3, 2.2)
			arm_l.v += Vector3(1.9, 0.9, 2.4)
			kick_v += Vector3(0.0, -0.5, 0.9)
		last_state = state
	var blocked: float = f.blocked_t
	if blocked < last_blocked - 0.001 and blocked < 0.15:
		# aparou: o golpe empurra os antebracos contra o rosto
		arm_r.v += Vector3(0.5, -0.5, 3.0)
		arm_l.v += Vector3(0.4, -0.3, 3.4)
		kick_v += Vector3(0.0, -0.3, 1.1)
	last_blocked = blocked
	if on_floor and not last_floor and (state == "livre" or state == "pouso"):
		var drop := clampf(-last_vy * 0.17, 0.5, 2.2)
		arm_r.v.y -= drop
		arm_l.v.y -= drop * 1.15
	last_floor = on_floor
	if not f.puppet:
		last_vy = f.velocity.y
	var kh: Variant = f.get("kick_hit")
	var kh_now: bool = kh is bool and kh
	if kh_now and not last_kick_hit and state == "voadora":
		leg_r.v += Vector3(0.0, 0.3, 4.5)       # a perna encolhe no impacto
		kick_v += Vector3(0.0, 0.0, 0.8)
	last_kick_hit = kh_now
	# ---- conjunto: atraso ao virar o olhar, tranco, giro do tronco ----
	var sw := Vector2(clampf(look_d.x / dt * 0.02, -0.055, 0.055), clampf(look_d.y / dt * 0.02, -0.045, 0.045))
	sway_v = (sway_v + (sw - sway) * 260.0 * dt) / (1.0 + 26.0 * dt + 260.0 * dt * dt)
	sway += sway_v * dt
	kick_v = (kick_v - kick * 330.0 * dt) / (1.0 + 20.0 * dt + 330.0 * dt * dt)
	kick += kick_v * dt
	yaw_v = (yaw_v + (g_yaw - yaw) * 900.0 * dt) / (1.0 + 42.0 * dt + 900.0 * dt * dt)
	yaw += yaw_v * dt
	position = Vector3(sway.x, -sway.y, 0.0) + kick
	rotation = Vector3(-sway.y * 0.5 + kick.z * 0.5, yaw + sway.x * 0.6, -sway.x * 0.7)
	# ---- molas + IK ----
	_step(arm_r, dt)
	_step(arm_l, dt)
	arm_r.up.visible = not (gone and arm_r.p.y < -0.82)
	arm_r.lo.visible = arm_r.up.visible
	arm_l.up.visible = not (gone and arm_l.p.y < -0.82)
	arm_l.lo.visible = arm_l.up.visible
	# pernas guardadas nem entram na conta
	if leg_on_r or leg_r.p.y > -0.98:
		_step(leg_r, dt)
		_show_leg(leg_r, true)
	elif leg_r.up.visible:
		_show_leg(leg_r, false)
	if leg_on_l or leg_l.p.y > -0.98:
		_step(leg_l, dt)
		_show_leg(leg_l, true)
	elif leg_l.up.visible:
		_show_leg(leg_l, false)


# Soco: arma rapido (antecipacao), estala nos ultimos centesimos antes do PUNCH_WINDUP (que e
# quando o golpe vale), segura um instante esticado e volta com mola. A outra mao sobe pro
# queixo. `hit` bate, `off` protege; g0/o0 = guarda de cada uma.
func _punch(hit: Limb, off: Limb, st: float, windup: float, total: float, g0: Vector3, o0: Vector3) -> void:
	var t_coil := windup * 0.6
	var t_go := windup - 0.085
	var t_hit := windup - 0.035        # a mola atrasa ~2 quadros: chega junto com o dano
	var t_hold := windup + 0.05
	var coil := _out3(st / t_coil)
	var go := _in2(_ss(t_go, t_hit, st))
	var back := _ss(t_hold, total - 0.03, st)
	var p := g0.lerp(COIL, coil).lerp(JAB, go)
	# volta por baixo, em arco, pra nao refazer a linha da ida
	p = p.lerp(g0, back) + Vector3(0.03, -0.05, 0.0) * sin(back * PI)
	var roll := lerpf(0.35 * coil, -1.45, go) * (1.0 - back)      # o punho gira no fim do jab
	var w := 34.0
	var z := 0.85
	if st >= t_go and st < t_hold:
		w = 95.0
		z = 1.0
	elif st >= t_hold:
		w = 24.0
		z = 0.7
	_goal(hit, p, P_DOWN.lerp(P_OUT, go * (1.0 - back)), roll, w, z)
	hit.wp = 30.0 if st >= t_go and st < t_hold else 14.0
	# o ombro recua armando e entra junto no golpe
	hit.groot = (Vector3(0.03, 0.0, 0.05) * coil * (1.0 - go) + Vector3(-0.10, -0.05, -0.02) * go) * (1.0 - back)
	# a outra mao: sobe pro queixo, encolhe um tico no impacto, volta depois
	var cover := _ss(0.0, t_coil, st) * (1.0 - _ss(t_hold + 0.05, total, st))
	_goal(off, o0.lerp(CHIN + Vector3(0.0, 0.0, 0.05 * go), cover), P_DOWN, -0.25 * cover, 26.0, 0.8)
	g_yaw = (-0.05 * coil * (1.0 - go) + 0.085 * go) * (1.0 - back)


# Parry: (a) sobe seco pra um X na frente do rosto e fica assim na janela do parry perfeito;
# (b) abre pra guarda segurada, punhos altos dos lados (da pra ver o adversario no meio), que
# vai pesando e tremendo ate `hold`; o tranco de quando apara vem do empurrao na mola.
func _parry(st: float, window: float, hold: float) -> void:
	var up := _out3(st / 0.07)
	var open := _ss(window, window + 0.16, st)
	var q := clampf((st - window) / maxf(hold - window, 0.1), 0.0, 1.0)   # cansaco 0..1
	var last := _ss(0.82, 1.0, q)                                        # quase quebrando
	var tre := (0.0015 + 0.014 * q * q + 0.016 * last) * open
	var sag := Vector3(0.03 * q * q + 0.05 * last, -0.055 * q * q - 0.10 * last, 0.03 * q)
	var w := lerpf(80.0, 30.0, open)
	var t := t_acc
	var tr := Vector3(sin(t * 37.0) + 0.6 * sin(t * 59.0 + 1.0), sin(t * 43.0 + 2.0) + 0.6 * sin(t * 71.0), 0.5 * sin(t * 31.0 + 4.0)) * tre
	var tl := Vector3(sin(t * 41.0 + 3.0) + 0.6 * sin(t * 53.0), sin(t * 35.0 + 1.0) + 0.6 * sin(t * 67.0 + 2.0), 0.5 * sin(t * 29.0)) * tre
	var pr := G_REAR.lerp(PARRY_X, up).lerp(HOLD + sag, open) + tr
	var pl := G_LEAD.lerp(PARRY_X2, up).lerp(HOLD + Vector3(-0.01, 0.02, -0.03) + sag, open) + tl
	var pole := P_DOWN.lerp(Vector3(0.7, -1.0, -0.1), up).lerp(Vector3(0.2, -1.0, -0.2), open)
	_goal(arm_r, pr, pole, lerpf(-0.5, -0.2, open) * up, w, 0.85)
	_goal(arm_l, pl, pole, lerpf(-0.5, -0.2, open) * up, w, 0.85)
	arm_r.wp = 30.0
	arm_l.wp = 30.0


# Levou pancada: bracos abertos pelo tranco (primeiros ~0,15 s), depois moles e tontos,
# rodando devagar, e voltando pra guarda conforme o atordoamento acaba.
func _stunned(st: float, dur: float) -> void:
	var limp := _ss(0.09, 0.3, st)
	var rec := _ss(maxf(dur * 0.55, 0.2), maxf(dur, 0.3), st) * 0.75
	var a := t_acc * 6.5
	var wob_r := Vector3(cos(a) * 0.035, sin(a) * 0.03, sin(a * 0.5) * 0.02) * limp
	var wob_l := Vector3(cos(a + 2.1) * 0.035, sin(a + 2.1) * 0.03, sin(a * 0.5 + 1.0) * 0.02) * limp
	var pr := FLUNG.lerp(DIZZY + wob_r, limp).lerp(G_REAR, rec)
	var pl := (FLUNG + Vector3(0.04, -0.08, 0.05)).lerp(DIZZY + Vector3(0.03, 0.03, -0.03) + wob_l, limp).lerp(G_LEAD, rec)
	var w := lerpf(40.0, 12.0, limp)
	_goal(arm_r, pr, P_OUT.lerp(P_DOWN, rec), 0.6 * (1.0 - rec) + sin(a) * 0.2 * limp, w, 0.6)
	_goal(arm_l, pl, P_OUT.lerp(P_DOWN, rec), 0.6 * (1.0 - rec) + sin(a + 2.1) * 0.2 * limp, w, 0.6)


# Golpe em quem esta no chao: as duas maos sobem juntas e descem como marreta (~0,25 s).
func _hammer(st: float) -> void:
	var up := _out3(st / 0.15)
	var down := _in2(_ss(0.19, 0.24, st))
	var back := _ss(0.34, 0.5, st)
	var p := G_REAR.lerp(HAMMER_UP, up).lerp(HAMMER_DN, down)
	var w := 30.0
	if st >= 0.19 and st < 0.34:
		w = 90.0
	elif st >= 0.34:
		w = 22.0
	_goal(arm_r, p.lerp(G_REAR, back), P_LOW.lerp(P_DOWN, back), 0.3 * (1.0 - back), w, 0.9)
	_goal(arm_l, (p + Vector3(-0.015, 0.03, 0.0)).lerp(G_LEAD, back), P_LOW.lerp(P_DOWN, back), 0.3 * (1.0 - back), w, 0.9)
	arm_r.groot = (Vector3(-0.07, 0.0, 0.0) * up + Vector3(0.0, 0.03, -0.08) * down) * (1.0 - back)
	arm_l.groot = arm_r.groot


# Anda a mola da ponta ate o alvo (Euler implicito: estavel com qualquer rigidez e qualquer
# quadro), suaviza cotovelo/giro/raiz e resolve a IK.
func _step(l: Limb, dt: float) -> void:
	var k := l.w * l.w
	l.v = (l.v + (l.gp - l.p) * k * dt) / (1.0 + 2.0 * l.z * l.w * dt + k * dt * dt)
	l.p += l.v * dt
	# nunca atravessa o plano de corte da camera, nem com tranco
	if l.p.z > -0.17:
		l.p.z = -0.17
		l.v.z = minf(l.v.z, 0.0)
	l.pole = l.pole.lerp(l.gpole, 1.0 - exp(-dt * l.wp))
	l.root = l.root.lerp(l.root0 + l.groot, 1.0 - exp(-dt * 24.0))
	l.roll_v = (l.roll_v + (l.groll - l.roll) * 1600.0 * dt) / (1.0 + 60.0 * dt + 1600.0 * dt * dt)
	l.roll += l.roll_v * dt
	_solve(l)


# IK de 2 ossos: da raiz e da ponta sai o cotovelo, do lado pra onde `pole` aponta.
func _solve(l: Limb) -> void:
	var s := Vector3(l.root.x * l.side, l.root.y, l.root.z)
	var h := Vector3(l.p.x * l.side, l.p.y, l.p.z)
	var pole := Vector3(l.pole.x * l.side, l.pole.y, l.pole.z)
	var to := h - s
	var d := clampf(to.length(), absf(l.l1 - l.l2) + 0.02, l.l1 + l.l2 - 0.004)
	var dir := to.normalized()
	h = s + dir * d                    # alvo longe demais: estica ate onde da
	var a := (l.l1 * l.l1 - l.l2 * l.l2 + d * d) / (2.0 * d)
	var hh := sqrt(maxf(l.l1 * l.l1 - a * a, 0.0))
	var perp := pole - dir * pole.dot(dir)
	if perp.length_squared() < 0.0001:
		perp = l.ax
	perp = perp.normalized()
	var e := s + dir * a + perp * hh
	_bone(l.up, s, e, perp, 0.0, l)
	_bone(l.lo, e, h, pole, l.roll * l.side, l)


# Deita a capsula (eixo Y) de `a` ate `b`. `side_hint` diz pra onde fica o lado do cotovelo
# (eixo X local); `roll` gira em volta do proprio osso (o punho torcendo).
func _bone(mi: MeshInstance3D, a: Vector3, b: Vector3, side_hint: Vector3, roll: float, l: Limb) -> void:
	var y := (b - a).normalized()
	var x := side_hint - y * side_hint.dot(y)
	if x.length_squared() < 0.0001:
		x = l.ax - y * l.ax.dot(y)
	x = x.normalized()
	l.ax = x
	if roll != 0.0:
		x = x.rotated(y, roll)
	mi.transform = Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5)
