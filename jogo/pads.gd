extends Node3D
# Faixas no chao estilo kart:
#   BOOST (laranja com setas): passou por cima, ganha um tranco pra frente.
#   GELO (azul claro): enquanto estiver em cima, desliza sem atrito e ganha embalo.
# O host/local aplica o efeito; no cliente as faixas sao so visuais (as posicoes vem do host).

const Shapes = preload("res://shapes.gd")
const Perks = preload("res://perks.gd")
const Estilo = preload("res://estilo.gd")
const BORDER := 0.09   # largura da moldura preta em volta das faixas (m); 0 = sem moldura

# ---- Numeros para brincar ----
const BOOST_ADD := 10.0        # m/s ganhos numa faixa de boost
const BOOST_MAX := 34.0        # a faixa nao empurra alem dessa velocidade
const BOOST_COOLDOWN := 0.8    # segundos ate a mesma cadeira poder pegar boost de novo
const BOOST_LEN := 6.0
const BOOST_W := 4.0
const RAMP_BOOST_LEN := 5.0    # faixa larga antes de cada subida, pra ninguem ficar preso
const ICE_LEN := 14.0
const ICE_W := 7.0
const ICE_PUSH := 5.0          # aceleracao extra no gelo (m/s2), na direcao da pista
const MIN_SEG := 22.0          # trecho menor que isso nao ganha faixa

enum { BOOST, ICE }

var m
var pads: Array = []           # {inv: Transform3D, w, l, kind, dir}
var cd := {}                   # jogador -> segundos de espera do boost
var on_ice := {}               # jogador -> esta no gelo
var whoosh: AudioStreamPlayer


func build(main) -> void:
	m = main
	var n: int = m.main_segs.size()
	var lanes := [-5.0, 0.0, 5.0]
	for i in n - 1:
		var a: Vector3 = m.main_segs[i]["start"]
		var b: Vector3 = m.main_segs[i]["end"]
		var length := a.distance_to(b)
		if length < 1.0:
			continue
		var dir := (b - a).normalized()
		if i == 0:
			_add(BOOST, a.lerp(b, 0.75), dir, BOOST_W, BOOST_LEN)
			continue
		var rising := b.y > a.y + 0.3
		if rising:
			# faixa larga no fim do trecho anterior, logo antes da subida
			var pa: Vector3 = m.main_segs[i - 1]["start"]
			var pb: Vector3 = m.main_segs[i - 1]["end"]
			var plen := pa.distance_to(pb)
			if plen >= 6.0:
				var pdir := (pb - pa).normalized()
				_add(BOOST, pb - pdir * (RAMP_BOOST_LEN / 2.0 + 0.5), pdir, m.TRACK_W - 1.0, RAMP_BOOST_LEN)
		elif length >= MIN_SEG:
			var lane: float = lanes[i % 3]
			_add(BOOST, a.lerp(b, 0.3) + Vector3(lane, 0.0, 0.0), dir, BOOST_W, BOOST_LEN)
			if i % 2 == 0:
				var ice_lane := -lane if absf(lane) > 0.1 else 4.5
				_add(ICE, a.lerp(b, 0.68) + Vector3(ice_lane, 0.0, 0.0), dir, ICE_W, minf(ICE_LEN, length * 0.3))
	_build_sound()


func _add(kind: int, pos: Vector3, dir: Vector3, w: float, l: float) -> void:
	var node := Node3D.new()
	add_child(node)
	var basis_ := Basis.looking_at(dir, Vector3.UP)
	node.global_transform = Transform3D(basis_, pos + basis_.y * 0.025)
	if kind == BOOST:
		_glow(Shapes.box(node, Vector3(w, 0.02, l), Vector3.ZERO, Color(1.0, 0.45, 0.05), false), 0.6)
		# setas apontando pra frente
		for k in 3:
			var z := (float(k) - 1.0) * l * 0.3
			for side in [-1.0, 1.0]:
				var sf: float = side
				var bar := Shapes.box(node, Vector3(w * 0.42, 0.025, 0.4), Vector3(sf * w * 0.2, 0.012, z), Color(1.0, 0.95, 0.2), false, Vector3(0.0, -sf * 0.6, 0.0))
				_glow(bar, 1.2)
	else:
		var sheet := Shapes.box(node, Vector3(w, 0.02, l), Vector3.ZERO, Color(0.6, 0.9, 1.0, 0.8), false)
		var mat: StandardMaterial3D = sheet.material_override
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.roughness = 0.05
		mat.metallic = 0.3
		for k in 4:
			var x := (float(k) - 1.5) * w * 0.22
			Shapes.box(node, Vector3(0.12, 0.022, l * 0.8), Vector3(x, 0.006, 0.0), Color(1.0, 1.0, 1.0), false)
	_border(node, w, l)
	pads.append({"inv": node.global_transform.affine_inverse(), "w": w, "l": l, "kind": kind, "dir": dir})


# Moldura preta em volta da faixa. Faixa deitada no chao nao pega o contorno normal
# (ele so aparece na silhueta), entao a "linha de desenho" aqui sao 4 tirinhas pretas.
func _border(node: Node3D, w: float, l: float) -> void:
	if BORDER <= 0.0:
		return
	for side in [-1.0, 1.0]:
		var sf: float = side
		var a := Shapes.box(node, Vector3(BORDER, 0.02, l + BORDER * 2.0), Vector3(sf * (w + BORDER) / 2.0, 0.0, 0.0), Estilo.INK, false)
		var b := Shapes.box(node, Vector3(w, 0.02, BORDER), Vector3(0.0, 0.0, sf * (l + BORDER) / 2.0), Estilo.INK, false)
		# rente ao chao: nao precisa fazer sombra (economiza desenho)
		a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _glow(mesh: MeshInstance3D, energy: float) -> void:
	var mat: StandardMaterial3D = mesh.material_override
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	mat.emission_energy_multiplier = energy


func _build_sound() -> void:
	# "vuuush" subindo, gerado por codigo
	var rate := 22050
	var n := rate * 45 / 100
	var data := PackedByteArray()
	data.resize(n * 2)
	var lp := 0.0
	var phase := 0.0
	for i in n:
		var t := float(i) / float(rate)
		var u := t / 0.45
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.08 + 0.5 * u)
		phase += TAU * (220.0 + 900.0 * u * u) / float(rate)
		var env := sin(PI * u)
		var s := clampf((lp * 0.9 + sin(phase) * 0.35) * env, -1.0, 1.0)
		data.encode_s16(i * 2, int(s * 22000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	whoosh = AudioStreamPlayer.new()
	whoosh.stream = wav
	add_child(whoosh)


func reset() -> void:
	cd.clear()
	on_ice.clear()


func _physics_process(delta: float) -> void:
	if m == null or m.net_mode == "client":
		return
	for p in m.players:
		if cd.has(p):
			cd[p] = maxf(cd[p] - delta, 0.0)
		if m.state != 2 or p.gone or not p.seated or p.chair == null:
			_leave_ice(p)
			continue
		var pos: Vector3 = p.chair.global_position
		var ice_dir := Vector3.ZERO
		for pad in pads:
			var inv: Transform3D = pad["inv"]
			var local := inv * pos
			var w: float = pad["w"]
			var l: float = pad["l"]
			if absf(local.x) > w / 2.0 + 0.3 or absf(local.z) > l / 2.0 + 0.3 or local.y < -0.6 or local.y > 1.5:
				continue
			var dir: Vector3 = pad["dir"]
			if pad["kind"] == BOOST:
				if cd.get(p, 0.0) <= 0.0:
					var v: Vector3 = p.chair.linear_velocity
					var add := clampf(BOOST_MAX - v.dot(dir), 0.0, BOOST_ADD)
					if add > 0.5:
						p.chair.apply_central_impulse(dir * add * p.chair.mass)
						p.grace = maxf(p.grace, 0.4)
						cd[p] = BOOST_COOLDOWN
						if p == m._mouse_player():
							whoosh.play()
			else:
				ice_dir = dir
		if ice_dir != Vector3.ZERO:
			on_ice[p] = true
			p.chair.physics_material_override.friction = 0.0
			p.chair.linear_damp = 0.0
			p.chair.apply_central_force(ice_dir * ICE_PUSH * p.chair.mass)
		else:
			_leave_ice(p)


func _leave_ice(p) -> void:
	if not on_ice.get(p, false):
		return
	on_ice[p] = false
	if p.chair == null or p.perk == Perks.SLIDE:
		return
	p.chair.physics_material_override.friction = p.CHAIR_FRICTION
	if p.seated:
		p.chair.linear_damp = p.CHAIR_DAMP
