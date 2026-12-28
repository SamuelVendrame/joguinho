extends Node3D
# Bracos e pernas da primeira pessoa. Ficam presos na camera (filho dela) e tem poses proprias
# e limpas pra cada estado do lutador: guarda, soco (alterna a mao), parry, deslize, voadora,
# pancada. Sao 4 pecas pequenas no total, sem sombra: nao pesam nada.
#
# Eixos da camera: -Z e pra frente, +X direita, +Y cima. Cada braco e um no no cotovelo com o
# antebraco indo pra -Z; a pose e a posicao do cotovelo + giro (sobe, fecha pro meio, torce).

const Estilo = preload("res://estilo.gd")

const SUIT := Color(0.949, 0.404, 0.11)
const SEAM := Color(0.812, 0.298, 0.047)

# pose = [posicao do cotovelo direito, giro (x sobe, y fecha, z torce)]; o esquerdo e o espelho
const GUARD := [Vector3(0.32, -0.56, -0.30), Vector3(0.75, 0.22, 0.0)]
const BACK := [Vector3(0.40, -0.50, -0.06), Vector3(0.42, 0.05, -0.2)]       # armando o soco
const JAB := [Vector3(0.17, -0.31, -0.50), Vector3(0.10, 0.30, 0.0)]         # soco esticado
const REST := [Vector3(0.36, -0.60, -0.26), Vector3(0.62, 0.12, 0.0)]        # a outra mao no soco
const BLOCK := [Vector3(0.21, -0.44, -0.44), Vector3(1.22, 0.78, 0.3)]       # antebracos em X
const BLOCK_LATE := [Vector3(0.27, -0.58, -0.38), Vector3(0.9, 0.5, 0.2)]
const SLIDE := [Vector3(0.50, -0.52, -0.26), Vector3(-0.12, -0.42, 0.25)]    # abertos, baixos
const KICK := [Vector3(0.52, -0.40, -0.14), Vector3(0.45, -0.7, 0.3)]        # jogados pra tras
const HURT := [Vector3(0.44, -0.70, -0.24), Vector3(0.15, -0.35, 0.0)]
const AIR := [Vector3(0.38, -0.50, -0.26), Vector3(0.5, -0.1, 0.0)]
const GONE := [Vector3(0.40, -1.25, -0.10), Vector3(-0.5, 0.0, 0.0)]

const LEG_GONE := [Vector3(0.13, -1.45, -0.2), Vector3(-0.3, 0.0, 0.0)]
const LEG_SLIDE_A := [Vector3(0.14, -0.66, -0.24), Vector3(0.13, -0.04, 0.0)]    # esticada
const LEG_SLIDE_B := [Vector3(0.16, -0.70, -0.12), Vector3(0.50, 0.10, 0.0)]     # dobrada, joelho alto
const LEG_KICK := [Vector3(0.05, -0.56, -0.30), Vector3(0.36, 0.04, 0.0)]

var arms: Array = []       # [direito, esquerdo]
var legs: Array = []
var bob := 0.0
var sway := Vector2.ZERO
var last_state := ""
var jolt := 0.0


func build(cfg: Dictionary) -> void:
	var skin: Color = cfg.get("skin", Color(0.89, 0.79, 0.68))
	var wing: Color = cfg.get("wing", Color(0.24, 0.55, 0.95))
	var m_suit := Estilo.toon(SUIT, false)
	var m_seam := Estilo.toon(SEAM, false)
	var m_skin := Estilo.toon(skin, false)
	var m_wing := Estilo.toon(wing, false)
	var m_white := Estilo.toon(Color(0.96, 0.95, 0.93), false)
	var m_dark := Estilo.toon(Color(0.23, 0.25, 0.31), false)
	for i in 2:
		var s := 1.0 if i == 0 else -1.0
		var a := Node3D.new()
		add_child(a)
		arms.append(a)
		# manga
		var cap := CapsuleMesh.new()
		cap.radius = 0.056
		cap.height = 0.46
		cap.radial_segments = 12
		cap.rings = 3
		var sleeve := _mi(a, cap, m_suit, Vector3(0.0, 0.0, -0.20), 0.007)
		sleeve.rotation.x = PI / 2.0
		_ring(a, 0.059, 0.04, m_wing, -0.12)
		_ring(a, 0.052, 0.045, m_seam, -0.40)
		# punho fechado: bloco arredondado + polegar
		var fm := SphereMesh.new()
		fm.radius = 0.068
		fm.height = 0.136
		fm.radial_segments = 12
		fm.rings = 6
		var fist := _mi(a, fm, m_skin, Vector3(0.0, 0.004, -0.485), 0.006)
		fist.scale = Vector3(1.0, 0.92, 1.12)
		var tm := SphereMesh.new()
		tm.radius = 0.03
		tm.height = 0.06
		tm.radial_segments = 8
		tm.rings = 4
		var thumb := _mi(a, tm, m_skin, Vector3(-s * 0.052, 0.018, -0.475), 0.005)
		thumb.scale = Vector3(0.8, 0.9, 1.5)
	for i in 2:
		var l := Node3D.new()
		add_child(l)
		legs.append(l)
		var cap := CapsuleMesh.new()
		cap.radius = 0.072
		cap.height = 0.62
		cap.radial_segments = 12
		cap.rings = 3
		var shin := _mi(l, cap, m_suit, Vector3(0.0, 0.0, -0.28), 0.008)
		shin.rotation.x = PI / 2.0
		_ring(l, 0.077, 0.045, m_wing, -0.36)
		_ring(l, 0.068, 0.05, m_seam, -0.56)
		# tenis: sola pra frente (e o que a camera ve)
		var sm := SphereMesh.new()
		sm.radius = 0.1
		sm.height = 0.2
		sm.radial_segments = 12
		sm.rings = 6
		var shoe := _mi(l, sm, m_dark, Vector3(0.0, 0.05, -0.64), 0.008)
		shoe.scale = Vector3(0.82, 1.45, 0.62)
		var sole := _mi(l, sm, m_white, Vector3(0.0, 0.05, -0.685), 0.006)
		sole.scale = Vector3(0.86, 1.5, 0.22)
	_snap()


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


func _ring(parent: Node3D, r: float, h: float, mat: Material, z: float) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 12
	cm.rings = 1
	var mi := _mi(parent, cm, mat, Vector3(0.0, 0.0, z), 0.0)
	mi.rotation.x = PI / 2.0


func _snap() -> void:
	for i in 2:
		_put(arms[i], GUARD, i == 1, 1.0)
		_put(legs[i], LEG_GONE, i == 1, 1.0)
		legs[i].visible = false


func _put(n: Node3D, pose: Array, mirror: bool, k: float, extra: Vector3 = Vector3.ZERO, extra_rot: Vector3 = Vector3.ZERO) -> void:
	var p: Vector3 = pose[0] + extra
	var r: Vector3 = pose[1] + extra_rot
	if mirror:
		p.x = -p.x
		r.y = -r.y
		r.z = -r.z
	n.position = n.position.lerp(p, k)
	n.rotation = Vector3(lerp_angle(n.rotation.x, r.x, k), lerp_angle(n.rotation.y, r.y, k), lerp_angle(n.rotation.z, r.z, k))


# f = o lutador (state, st, punch_n, blocked_t); speed = velocidade no chao; on_floor; look_d = quanto
# o olhar girou neste quadro (x = lado, y = cima/baixo), pros bracos atrasarem um tico.
func update(delta: float, f, speed: float, on_floor: bool, look_d: Vector2) -> void:
	var state: String = f.state
	var st: float = f.st
	if state != last_state:
		if state == "atordoado":
			jolt = 1.0
		last_state = state
	jolt = maxf(0.0, jolt - delta * 5.0)
	if f.blocked_t < 0.02:
		jolt = maxf(jolt, 0.8)
	# balanco: passo quando anda, respiracao parado
	if state == "livre" and on_floor and speed > 0.6:
		bob += delta * (5.0 + speed * 1.3)
	else:
		bob += delta * 1.8
	var moving: bool = state == "livre" and on_floor and speed > 0.6
	var amp := 0.014 if moving else 0.004
	var off := Vector3(cos(bob) * amp * 0.7, -absf(sin(bob)) * amp, 0.0)
	sway = sway.lerp(Vector2(clampf(look_d.x * 1.6, -0.05, 0.05), clampf(look_d.y * 1.6, -0.04, 0.04)), clampf(delta * 14.0, 0.0, 1.0))
	off += Vector3(sway.x, -sway.y, 0.0)
	off += Vector3(0.0, -0.05 * jolt, 0.06 * jolt)
	var k := 1.0 - exp(-delta * 20.0)
	var kf := 1.0 - exp(-delta * 46.0)
	var right: Array = GUARD
	var left: Array = GUARD
	var kr := k
	var kl := k
	var leg_r: Array = LEG_GONE
	var leg_l: Array = LEG_GONE
	var rot_r := Vector3.ZERO
	var rot_l := Vector3.ZERO
	match state:
		"soco":
			var hit_arm: Array = BACK
			var kk := kf
			if st >= f.PUNCH_WINDUP - 0.04:
				hit_arm = JAB
			if st >= f.PUNCH_WINDUP + 0.16:
				hit_arm = GUARD
				kk = 1.0 - exp(-delta * 12.0)
			if f.punch_n % 2 == 1:
				right = hit_arm
				left = REST
				kr = kk
			else:
				left = hit_arm
				right = REST
				kl = kk
		"parry":
			if st <= f.PARRY_WINDOW:
				right = BLOCK
				left = BLOCK
				kr = kf
				kl = kf
			else:
				right = BLOCK_LATE
				left = BLOCK_LATE
		"rasteira":
			right = SLIDE
			left = SLIDE
			leg_r = LEG_SLIDE_A
			leg_l = LEG_SLIDE_B
			var shake := sin(bob * 17.0) * 0.004
			off += Vector3(0.0, shake, 0.0)
		"voadora":
			right = KICK
			left = KICK
			leg_r = LEG_KICK
			kr = kf
			kl = kf
		"pouso":
			right = HURT
			left = GUARD
		"atordoado":
			right = HURT
			left = HURT
			var w := sin(bob * 9.0) * 0.12
			rot_r = Vector3(w, 0.0, w)
			rot_l = Vector3(-w, 0.0, w)
		"caido", "ko":
			right = GONE
			left = GONE
		"levanta":
			right = REST
			left = REST
		_:
			if not on_floor:
				right = AIR
				left = AIR
	_put(arms[0], right, false, kr, off, rot_r)
	_put(arms[1], left, true, kl, off, rot_l)
	var kg := 1.0 - exp(-delta * 16.0)
	_put(legs[0], leg_r, false, kg)
	_put(legs[1], leg_l, true, kg)
	# guardadas ficam invisiveis (senao apareciam olhando pra baixo)
	legs[0].visible = leg_r != LEG_GONE or legs[0].position.y > -1.2
	legs[1].visible = leg_l != LEG_GONE or legs[1].position.y > -1.2
	arms[0].visible = right != GONE or arms[0].position.y > -1.05
	arms[1].visible = left != GONE or arms[1].position.y > -1.05
