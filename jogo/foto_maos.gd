extends Node3D
# Maos da primeira pessoa do RECADASTRAMENTO FACIAL: os dois bracos do macacao segurando a camera.
# Fica pendurado na Camera3D. Tudo e mola (segue um alvo com atraso), nada de animacao gravada:
# custa uma duzia de contas por quadro.
#
# O conjunto inteiro e montado em tamanho real e encolhido (SCALE) bem perto da camera. Na tela
# fica identico, mas cabe dentro do raio do corpo: encostado na parede, a camera nao atravessa.

const Estilo = preload("res://estilo.gd")

const SCALE := 0.36
const REST := Vector3(0.0, -0.3, -0.52)       # camera segurada na altura do peito
const AIM := Vector3(0.0, -0.17, -0.4)        # levantada pro olho na hora do clique

var rig: Node3D
var led: MeshInstance3D
var led_mat: StandardMaterial3D
var flash_mat: StandardMaterial3D
var off := Vector3.ZERO        # deslocamento atual (mola)
var off_v := Vector3.ZERO
var sway := Vector2.ZERO       # atraso em relacao ao giro do mouse
var tilt := 0.0
var bob_ph := 0.0
var last_yaw := 0.0
var last_pitch := 0.0
var hide := 0.0                # 0 visivel .. 1 abaixada (tampando o rosto, cego)


func _ready() -> void:
	rig = Node3D.new()
	rig.scale = Vector3.ONE * SCALE
	add_child(rig)
	var dark := Color(0.16, 0.17, 0.2)
	_box(Vector3(0.27, 0.17, 0.12), Vector3.ZERO, dark, true)
	_box(Vector3(0.16, 0.1, 0.01), Vector3(-0.03, -0.005, 0.062), Color(0.32, 0.38, 0.42), false)      # telinha de tras
	_box(Vector3(0.11, 0.07, 0.07), Vector3(0.06, 0.12, 0.0), Color(0.88, 0.88, 0.84), true)            # flash
	var lens := MeshInstance3D.new()
	var lm := CylinderMesh.new()
	lm.top_radius = 0.06
	lm.bottom_radius = 0.07
	lm.height = 0.1
	lens.mesh = lm
	lens.rotation.x = PI * 0.5
	lens.position = Vector3(0.0, 0.0, -0.1)
	lens.material_override = Estilo.toon(Color(0.35, 0.37, 0.42), false)
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Estilo.outline(lens, Estilo.W_CHAR)
	rig.add_child(lens)
	# luzinha: vermelha recarregando, verde pronta
	led = _box(Vector3(0.03, 0.03, 0.012), Vector3(0.1, 0.05, 0.062), Color(0.2, 0.9, 0.3), false)
	led_mat = StandardMaterial3D.new()
	led_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	led.material_override = led_mat
	var fl := _box(Vector3(0.09, 0.05, 0.012), Vector3(0.06, 0.12, -0.036), Color.WHITE, false)
	flash_mat = StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fl.material_override = flash_mat
	# maos e mangas (saem por baixo da tela)
	var skin := Color(0.89, 0.79, 0.68)
	var suit := Color(0.949, 0.404, 0.11)
	for s in [-1.0, 1.0]:
		var hand := MeshInstance3D.new()
		var hm := SphereMesh.new()
		hm.radius = 0.062
		hm.height = 0.124
		hand.mesh = hm
		hand.scale = Vector3(0.8, 1.25, 1.1)
		hand.position = Vector3(0.16 * s, -0.035, 0.02)
		hand.material_override = Estilo.toon(skin, false)
		hand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Estilo.outline(hand, Estilo.W_CHAR)
		hand.name = "Mao%d" % (0 if s < 0.0 else 1)
		rig.add_child(hand)
		var arm := MeshInstance3D.new()
		var am := CapsuleMesh.new()
		am.radius = 0.058
		am.height = 0.6
		arm.mesh = am
		arm.position = Vector3(0.25 * s, -0.26, 0.2)
		arm.rotation = Vector3(-0.75, 0.0, 0.38 * s)
		arm.material_override = Estilo.toon(suit, false)
		arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Estilo.outline(arm, Estilo.W_CHAR)
		rig.add_child(arm)
	rig.position = REST * SCALE


func set_skin(col: Color) -> void:
	for nm in ["Mao0", "Mao1"]:
		var h: MeshInstance3D = rig.get_node(nm)
		var m: StandardMaterial3D = h.material_override
		m.albedo_color = col


func _box(size: Vector3, at: Vector3, col: Color, line: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.position = at
	mi.material_override = Estilo.toon(col, false)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if line:
		Estilo.outline(mi, Estilo.W_CHAR)
	rig.add_child(mi)
	return mi


# c = o boneco de quem a camera esta dentro. cd_frac: 0 pronta .. 1 acabou de disparar.
func tick(delta: float, c, view_yaw: float, view_pitch: float) -> void:
	delta = minf(delta, 0.033)      # quadro muito longo (travada): a mola nao pode estourar
	var sp: float = c.flat_speed()
	# atraso do giro: a camera "pesa" na mao
	var dy := wrapf(view_yaw - last_yaw, -PI, PI)
	var dp := view_pitch - last_pitch
	last_yaw = view_yaw
	last_pitch = view_pitch
	sway = sway.lerp(Vector2(clampf(dy * 1.6, -0.06, 0.06), clampf(dp * 1.2, -0.05, 0.05)), 1.0 - exp(-delta * 14.0))
	if c.on_floor and not c.sliding:
		bob_ph += delta * (3.0 + sp * 1.25)
	var bob := Vector3(sin(bob_ph) * 0.012, -absf(cos(bob_ph)) * 0.014, 0.0) * clampf(sp / 6.0, 0.0, 1.0)
	var want := REST
	var st: float = c.shot_t
	if st < 0.16:
		want = AIM                                 # sobe pro olho
	elif st < 0.34:
		want = AIM + Vector3(0.0, 0.03, 0.07)      # coice do flash
	elif c.cd > 0.0:
		want = REST + Vector3(0.0, -0.035, 0.0)    # recarregando: um pouco mais baixa
	if not c.on_floor:
		want.y += clampf(-c.vel.y * 0.006, -0.05, 0.05)
	var land := 0.0
	if c.land_t < 0.25:
		land = sin(c.land_t / 0.25 * PI) * clampf(c.land_v * 0.006, 0.0, 0.07)
	want.y -= land
	hide = move_toward(hide, 1.0 if (c.covering or c.blind_t > 0.25) else 0.0, delta * 7.0)
	want.y -= hide * hide * 0.42
	# mola critica: chega rapido e sem balancar demais
	var k := 190.0
	off_v += (want - off) * k * delta - off_v * 2.0 * sqrt(k) * 0.85 * delta
	off += off_v * delta
	tilt = lerpf(tilt, 0.2 if c.sliding else 0.0, 1.0 - exp(-delta * 9.0))
	rig.position = (off + bob + Vector3(-sway.x, sway.y, 0.0)) * SCALE
	rig.rotation = Vector3(sway.y * 2.0 + (0.1 if st < 0.34 and st >= 0.16 else 0.0), sway.x * 2.5, tilt + sway.x * 1.5)
	var ready: bool = c.cd <= 0.0
	led_mat.albedo_color = Color(0.2, 0.95, 0.35) if ready else Color(0.95, 0.15, 0.1)
	var f := clampf(1.0 - (st - 0.0) / 0.12, 0.0, 1.0)
	flash_mat.albedo_color = Color(1.0, 1.0, 1.0) if f > 0.0 else Color(0.55, 0.57, 0.6)


func snap() -> void:
	off = REST
	off_v = Vector3.ZERO
