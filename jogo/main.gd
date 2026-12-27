extends Node3D
# Cadeira Grand Prix - prototipo.
# Tudo (pista, luz, camera, HUD, jogadores) e montado por codigo.
# Online: quem hospeda roda a fisica; os clientes mandam os botoes e recebem as posicoes.

const Anim = preload("res://anim.gd")
var world_fx                 # camera (FOV/tremida) e pickups boiando, ver anim.gd
var winner_index := -1       # quem venceu a ultima corrida (pras animacoes do fim)
const PlayerScript = preload("res://player.gd")
const Shapes = preload("res://shapes.gd")
const Estilo = preload("res://estilo.gd")
const PerksScript = preload("res://perks.gd")
const CosmeticsScript = preload("res://cosmetics.gd")
const PistaScript = preload("res://pista.gd")
const PadsScript = preload("res://pads.gd")
const CrossScript = preload("res://crosshair.gd")
const SoundsScript = preload("res://sounds.gd")
const HudScript = preload("res://hud.gd")

const PORT := 24565
const TRACK_W := 18.0
# Pista: [comprimento em metros, inclinacao em graus, tema, queda].
# Inclinacao negativa = rampa pra cima. Tema (obstaculos do trecho): "mix", "cones",
# "pinos", "chicane", "lombadas", "paredao", "tunel", "bolas" ou "" (limpo).
# Queda > 0 = salto: a pista deste trecho comeca tantos metros abaixo da ponta do anterior.
# A construcao fica em pista.gd.
const SEGMENTS := [
	[24.0, 4.0, ""],             # 0  largada
	[45.0, 16.0, "mix"],         # 1
	[22.0, 6.0, "cones"],        # 2
	[40.0, 22.0, "mix"],         # 3
	[8.0, -7.0, ""],             # 4  rampa do salto 1
	[30.0, 14.0, "pinos", 2.5],  # 5  pouso + boliche
	[50.0, 20.0, "chicane"],     # 6
	[18.0, 2.0, "lombadas"],     # 7  plato
	[40.0, 17.0, "mix"],         # 8
	[20.0, 3.0, "paredao"],      # 9  plato com paredao
	[60.0, 12.0, "bolas"],       # 10 descida longa com chuva de bolas
	[35.0, 30.0, ""],            # 11 toboga bem ingreme
	[12.0, -10.0, ""],           # 12 rampa do salto 2
	[36.0, 18.0, "mix", 3.5],    # 13 pouso
	[25.0, 8.0, "cones"],        # 14
	[26.0, 4.0, "tunel"],        # 15 plato com portais
	[55.0, 19.0, "chicane"],     # 16
	[20.0, 5.0, "pinos"],        # 17
	[45.0, 22.0, "mix"],         # 18
	[50.0, 15.0, "bolas"],       # 19
	[30.0, 10.0, "lombadas"],    # 20
	[45.0, 26.0, ""],            # 21 pista de lancamento, limpa
	[14.0, -12.0, ""],           # 22 rampa do salto grande
	[45.0, 24.0, "", 8.0],       # 23 pouso do salto grande
	[40.0, 14.0, "mix"],         # 24
	[34.0, 0.0, ""],             # 25 chegada
]
const PLAYER_COLORS := [
	Color(0.9, 0.2, 0.2), Color(0.2, 0.5, 0.95), Color(0.2, 0.8, 0.3),
	Color(0.95, 0.8, 0.1), Color(0.8, 0.3, 0.9), Color(0.95, 0.5, 0.1),
]
# Suavizacao das emendas da pista
const SMOOTH_MIN_DEG := 5.0   # diferenca de inclinacao a partir da qual entra transicao
const SMOOTH_STEP_DEG := 4.0  # degrau maximo de inclinacao entre um trecho e outro
const SMOOTH_LEN := 3.0       # comprimento de cada trecho de transicao
const SEAM_OVERLAP := 4.0     # quanto o chao de um trecho entra por baixo do anterior
const WALL_OVERLAP := 1.5     # idem pras paredes laterais
const SLOTS := [-1.25, 1.25, -3.75, 3.75, -6.25, 6.25]

# Camera: distancia base e limites do zoom (scroll do mouse ou teclas - e +)
const CAM_UP := 3.6
const CAM_BACK := 6.5
const ZOOM_MIN := 0.45
const ZOOM_MAX := 3.5

enum { LOBBY, COUNTDOWN, RACE, DONE }

var state := LOBBY
var countdown := 3.0
var players: Array = []
var joined: Array[String] = []
var segs: Array = []        # {start: Vector3, end: Vector3}, com as transicoes
var main_segs: Array = []   # so os trechos de SEGMENTS, na ordem original
var start_xf := Transform3D.IDENTITY
var finish_z := 0.0
var zoom := 1.0

# Online
var version_warning := ""
var game_version := 0        # lida do manifest.json (o atualizador grava)
var net_mode := "local"     # "local", "host" ou "client"
var my_index := -1
var status := ""
var tick := 0
var dyn: Array[RigidBody3D] = []
var dyn_home: Array[Transform3D] = []
var dyn_target: Array[Transform3D] = []
var have_snapshot := false
var dyn_cursor := 0
var dyn_refresh := 0

# Escopeta
const GUN_SHELLS := 2
const RESPAWN_BACK := 14.0  # metros pra tras do ultimo ponto seguro ao voltar pra pista
const FALL_DEPTH := 14.0    # quantos metros abaixo da pista conta como ter caido
const KILL_RANGE := 20.0   # ate essa distancia (m) o tiro despedaca
const SHOT_SPREAD := 0.06  # espalhamento dos chumbos (menor = mais preciso)
const AIM_SENS := 0.0032   # sensibilidade do mouse em primeira pessoa
const SHOT_RANGE := 70.0   # ate aqui o tiro ainda acerta, mas so derruba (knockdown)
const GUN_RESPAWN := 12.0
# [segmento, posicao ao longo dele (0-1), deslocamento lateral]
const PICKUP_SPOTS := [
	[0, 0.7, 0.0], [1, 0.35, -5.0], [1, 0.8, 5.0], [3, 0.4, 3.0], [5, 0.25, -5.0],
	[6, 0.55, 0.0], [8, 0.5, 4.0], [10, 0.35, -4.0], [10, 0.8, 5.0], [13, 0.5, -4.0],
	[14, 0.5, 0.0], [16, 0.5, 0.0], [18, 0.4, -5.0], [19, 0.5, -3.0], [20, 0.5, 4.0],
	[23, 0.6, 0.0], [24, 0.5, 4.0],
]
var pickups: Array = []          # {node, active, timer}
var safe_z := {}             # jogador -> z do ultimo ponto seguro na pista
var trick_seen := {}         # jogador -> ultima manobra ja mostrada
var trick_lbl: Label
var down_bar: ProgressBar     # tempo que falta pra voltar pra cadeira
var down_lbl: Label
var down_t := 0.0
var trick_time := 0.0
var pending_shots: Array = []    # [jogador, direcao]
var pending_kicks: Array = []    # jogadores que pediram pernada
var aiming := false
var look_yaw := 0.0
var look_pitch := 0.0
var fp_gun: Node3D
var fp_recoil := 0.0
var hud   # no "Hud" (hud.gd): nomes dos jogadores e HUD de corrida
var sounds   # no "Sons" (sounds.gd): vozes e barulhos dos bonecos
var pads   # no "Pads" (pads.gd): faixas de boost e de gelo no chao
var cross: Control          # mira (crosshair.gd)
var gun_aim := false        # mirando com escopeta na mao (da zoom)
var gun_hint: Label
var boom: AudioStreamPlayer

const MenuScript = preload("res://menu.gd")
var menu                    # no "Menu" (menu.gd): tela inicial, lobbies, pausa, fim
var ui_open := false        # tem painel de menu na tela (nao capturar o mouse)

var cam: Camera3D
var info: Label
var big: Label
var bars_box: HBoxContainer
var bars: Array[ProgressBar] = []
var ip_box: LineEdit
var cosmetics   # no "Cosmetics" (cosmetics.gd): visual dos bonecos
var inv_ui: Control   # tela de inventario aberta (ou null)
var perks   # no "Perks" (perks.gd): power-ups da pista


func _ready() -> void:
	_build_world()
	_build_track()
	_build_hud()
	menu = MenuScript.new()
	menu.name = "Menu"
	add_child(menu)
	menu.setup(self)
	cam = Camera3D.new()
	cam.fov = 65.0
	cam.far = 800.0
	add_child(cam)
	cam.global_position = start_xf * Vector3(0.0, 6.0, 4.0)
	cam.make_current()
	world_fx = Anim.WorldFx.new()
	add_child(world_fx)
	world_fx.setup(self)
	_build_pickups()
	_build_gun_extras()
	perks = PerksScript.new()
	perks.name = "Perks"
	add_child(perks)
	cosmetics = CosmeticsScript.new()
	cosmetics.name = "Cosmetics"
	add_child(cosmetics)
	cosmetics.setup(self)
	pads = PadsScript.new()
	pads.name = "Pads"
	add_child(pads)
	pads.build(self)
	sounds = SoundsScript.new()
	sounds.name = "Sons"
	add_child(sounds)
	sounds.setup(self)
	hud = HudScript.new()
	hud.name = "Hud"
	add_child(hud)
	hud.setup(self)

	if FileAccess.file_exists("res://manifest.json"):
		var mj = JSON.parse_string(FileAccess.get_file_as_string("res://manifest.json"))
		if typeof(mj) == TYPE_DICTIONARY:
			game_version = int(mj.get("version", 0))
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_lost)


# ---------------------------------------------------------------- mundo

func _build_world() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 150.0
	add_child(sun)

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _build_track() -> void:
	# A pista (trechos, saltos, obstaculos, decoracao) e montada em pista.gd
	var pista = PistaScript.new()
	pista.name = "Pista"
	add_child(pista)
	pista.build(self)


func _dynamic(pos: Vector3, basis_: Basis, mass: float) -> RigidBody3D:
	var rb := RigidBody3D.new()
	rb.mass = mass
	rb.freeze = true  # so solta quando a corrida comeca
	add_child(rb)
	rb.global_transform = Transform3D(basis_, pos)
	dyn.append(rb)
	dyn_home.append(rb.global_transform)
	dyn_target.append(rb.global_transform)
	return rb


func _gun_model(parent: Node3D, s: float) -> void:
	var ow := 0.018 * s  # contorno proporcional ao tamanho (a da pista e maior que a da mao)
	Estilo.outline(Shapes.box(parent, Vector3(0.07, 0.07, 0.8) * s, Vector3(0.0, 0.0, -0.2) * s, Color(0.12, 0.12, 0.12), false), ow)
	Estilo.outline(Shapes.box(parent, Vector3(0.08, 0.14, 0.35) * s, Vector3(0.0, -0.03, 0.3) * s, Color(0.45, 0.27, 0.12), false), ow)


func _build_pickups() -> void:
	for spot in PICKUP_SPOTS:
		var si: int = spot[0]
		var t: float = spot[1]
		var x: float = spot[2]
		var a: Vector3 = main_segs[si]["start"]
		var b: Vector3 = main_segs[si]["end"]
		var node := Node3D.new()
		add_child(node)
		node.global_position = a.lerp(b, t) + Vector3(x, 1.1, 0.0)
		_gun_model(node, 1.8)
		Shapes.cyl(node, 0.9, 0.05, Vector3(0.0, -0.9, 0.0), Color(1.0, 0.85, 0.1), false)
		pickups.append({"node": node, "active": true, "timer": 0.0})


func _build_gun_extras() -> void:
	# Arma que aparece na frente da camera em primeira pessoa
	fp_gun = Node3D.new()
	fp_gun.position = Vector3(0.22, -0.2, -0.45)
	fp_gun.visible = false
	cam.add_child(fp_gun)
	_gun_model(fp_gun, 1.0)

	# Som do tiro gerado por codigo, estilo desenho animado:
	# estouro curto + apito descendo ("piuuu") + mola ("boing") no final.
	var rate := 22050
	var n := rate
	var data := PackedByteArray()
	data.resize(n * 2)
	var lp := 0.0
	var ph_whistle := 0.0
	var ph_boing := 0.0
	for i in n:
		var t := float(i) / float(rate)
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.4)
		var s := lp * 1.6 * exp(-t * 28.0)
		s += sin(t * 300.0 * exp(-t * 9.0)) * 0.6 * exp(-t * 14.0)
		if t > 0.04:
			var tw := t - 0.04
			ph_whistle += TAU * (1700.0 * exp(-tw * 4.5) + 260.0 + 35.0 * sin(tw * 55.0)) / float(rate)
			s += sin(ph_whistle) * 0.38 * minf(tw * 30.0, 1.0) * exp(-tw * 4.0)
		if t > 0.3:
			var tb := t - 0.3
			ph_boing += TAU * (150.0 + 95.0 * sin(tb * 60.0) * exp(-tb * 3.0)) / float(rate)
			s += sin(ph_boing) * 0.5 * minf(tb * 40.0, 1.0) * exp(-tb * 4.5)
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	boom = AudioStreamPlayer.new()
	boom.stream = wav
	add_child(boom)


# ---------------------------------------------------------------- HUD

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	info = Label.new()
	info.position = Vector2(16.0, 12.0)
	info.add_theme_font_size_override("font_size", 18)
	info.add_theme_color_override("font_outline_color", Color.BLACK)
	info.add_theme_constant_override("outline_size", 6)
	layer.add_child(info)

	big = Label.new()
	big.set_anchors_preset(Control.PRESET_FULL_RECT)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	big.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	big.mouse_filter = Control.MOUSE_FILTER_IGNORE
	big.add_theme_font_size_override("font_size", 64)
	big.add_theme_color_override("font_outline_color", Color.BLACK)
	big.add_theme_constant_override("outline_size", 12)
	layer.add_child(big)

	bars_box = HBoxContainer.new()
	bars_box.anchor_top = 1.0
	bars_box.anchor_bottom = 1.0
	bars_box.anchor_right = 1.0
	bars_box.offset_left = 16.0
	bars_box.offset_top = -48.0
	bars_box.offset_bottom = -12.0
	bars_box.add_theme_constant_override("separation", 16)
	layer.add_child(bars_box)

	cross = CrossScript.new()
	cross.set_anchors_preset(Control.PRESET_FULL_RECT)
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cross.visible = false
	layer.add_child(cross)

	gun_hint = Label.new()
	gun_hint.anchor_left = 0.0
	gun_hint.anchor_right = 1.0
	gun_hint.anchor_top = 1.0
	gun_hint.anchor_bottom = 1.0
	gun_hint.offset_top = -96.0
	gun_hint.offset_bottom = -56.0
	gun_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gun_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gun_hint.add_theme_font_size_override("font_size", 22)
	gun_hint.add_theme_color_override("font_color", Color(1.0, 0.85, 0.1))
	gun_hint.add_theme_color_override("font_outline_color", Color.BLACK)
	gun_hint.add_theme_constant_override("outline_size", 8)
	layer.add_child(gun_hint)

	trick_lbl = Label.new()
	trick_lbl.anchor_left = 0.0
	trick_lbl.anchor_right = 1.0
	trick_lbl.anchor_top = 0.22
	trick_lbl.anchor_bottom = 0.22
	trick_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	trick_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	trick_lbl.add_theme_font_size_override("font_size", 44)
	trick_lbl.add_theme_color_override("font_color", Color(1.0, 0.9, 0.2))
	trick_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	trick_lbl.add_theme_constant_override("outline_size", 10)
	layer.add_child(trick_lbl)

	down_lbl = Label.new()
	down_lbl.anchor_left = 0.0
	down_lbl.anchor_right = 1.0
	down_lbl.anchor_top = 0.68
	down_lbl.anchor_bottom = 0.68
	down_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	down_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	down_lbl.add_theme_font_size_override("font_size", 20)
	down_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	down_lbl.add_theme_constant_override("outline_size", 8)
	down_lbl.visible = false
	layer.add_child(down_lbl)
	down_bar = ProgressBar.new()
	down_bar.anchor_left = 0.35
	down_bar.anchor_right = 0.65
	down_bar.anchor_top = 0.73
	down_bar.anchor_bottom = 0.73
	down_bar.offset_bottom = 22.0
	down_bar.show_percentage = false
	down_bar.max_value = 1.0
	down_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	down_bar.visible = false
	layer.add_child(down_bar)

	ip_box = LineEdit.new()
	ip_box.placeholder_text = "IP do host (ex: 26.10.20.30) e ENTER"
	ip_box.custom_minimum_size = Vector2(460.0, 48.0)
	ip_box.add_theme_font_size_override("font_size", 22)
	ip_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	ip_box.visible = false
	ip_box.text_submitted.connect(_on_ip_submitted)
	layer.add_child(ip_box)


func _add_bar(col: Color, text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	lbl.add_theme_constant_override("outline_size", 6)
	bars_box.add_child(lbl)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(140.0, 24.0)
	bar.show_percentage = false
	bar.max_value = 100.0
	bar.value = 100.0
	bar.modulate = col
	bars_box.add_child(bar)
	bars.append(bar)


func _refresh_info() -> void:
	menu.sync(get_process_delta_time())
	# o numero da contagem sempre aparece; o resto some quando tem painel de menu na tela
	big.visible = state == COUNTDOWN or not menu.panel_visible()
	var zoom_tip := "Zoom: scroll do mouse ou - e +"
	if state == LOBBY:
		# os textos de lobby agora ficam nos paineis do menu (menu.gd)
		info.text = ""
		big.text = ""
	elif state == COUNTDOWN:
		info.text = zoom_tip
		big.text = str(maxi(int(ceil(countdown)), 1))
	elif state == RACE:
		var extra := "" if net_mode == "client" else "  |  R reinicia"
		info.text = "Vire o bico: A/D ou setas  |  Extintor: W, Espaco ou seta pra cima%s\n%s  |  Pernada: scroll ou S  |  No ar: A/D gira, pernada da mortal  |  Botao direito: primeira pessoa  |  Esc: pausa" % [extra, zoom_tip]


func _my_ips() -> String:
	var out: Array[String] = []
	for a in IP.get_local_addresses():
		var s: String = a
		if s.contains(".") and not s.begins_with("127.") and not s.begins_with("169.254."):
			out.append(s)
	return "  ou  ".join(out)


# ---------------------------------------------------------------- entrada

func _unhandled_input(event: InputEvent) -> void:
	var mm := event as InputEventMouseMotion
	if mm != null:
		if aiming:
			var sens := AIM_SENS * (0.7 if gun_aim else 1.0)
			look_yaw -= mm.relative.x * sens
			look_pitch = clampf(look_pitch - mm.relative.y * sens, -1.2, 1.2)
		return

	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed:
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_by(0.88)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_by(1.14)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			# Clique do scroll: pernada
			_request_kick(_mouse_player())
		elif mb.button_index == MOUSE_BUTTON_LEFT and aiming:
			var mp = _mouse_player()
			if mp != null:
				_request_shot(mp, -cam.global_transform.basis.z)
		return

	# Controle: B da pernada, X atira pra frente da cadeira
	var jb := event as InputEventJoypadButton
	if jb != null and jb.pressed and jb.button_index == JOY_BUTTON_B:
		_request_kick(_mouse_player() if net_mode != "local" else _player_by_device("joy" + str(jb.device)))
		return
	if jb != null and jb.pressed and jb.button_index == JOY_BUTTON_X:
		var jp = _mouse_player() if net_mode != "local" else _player_by_device("joy" + str(jb.device))
		if jp != null:
			_request_shot(jp, _chair_forward(jp))
		return

	var k := event as InputEventKey
	if k == null or not k.pressed:
		return
	# Zoom aceita tecla segurada
	if k.physical_keycode == KEY_EQUAL or k.physical_keycode == KEY_KP_ADD:
		_zoom_by(0.92)
		return
	if k.physical_keycode == KEY_MINUS or k.physical_keycode == KEY_KP_SUBTRACT:
		_zoom_by(1.09)
		return
	if k.echo:
		return
	# Esc, H, J e Enter no lobby sao do menu (menu.gd); os casos antigos abaixo ficam so de reserva
	if menu.handle_key(k.physical_keycode):
		return

	match k.physical_keycode:
		KEY_ESCAPE:
			if ip_box.visible:
				ip_box.visible = false
			else:
				get_tree().quit()
		KEY_R:
			if state != LOBBY and net_mode != "client":
				_restart()
		KEY_ENTER, KEY_KP_ENTER:
			if state == LOBBY and net_mode != "client" and not players.is_empty():
				_start_countdown()
			elif state == RACE:
				# Teclado 2: Enter atira pra frente da cadeira
				var p2 = _mouse_player() if net_mode != "local" else _player_by_device("kb2")
				if p2 != null:
					_request_shot(p2, _chair_forward(p2))
		KEY_S:
			# Teclado 1: S da pernada
			_request_kick(_mouse_player())
		KEY_DOWN:
			# Teclado 2: seta pra baixo da pernada
			_request_kick(_mouse_player() if net_mode != "local" else _player_by_device("kb2"))
		KEY_F:
			# Teclado 1: F atira pra frente da cadeira (sem precisar mirar)
			var p1 = _mouse_player()
			if p1 != null and state == RACE:
				_request_shot(p1, _chair_forward(p1))
		KEY_C:
			# atalho provisorio: abre o inventario no lobby (o menu novo vai ter botao pra isso)
			if state == LOBBY and inv_ui == null and not ip_box.visible:
				_open_inventory()
		KEY_H:
			if state == LOBBY and net_mode == "local" and players.is_empty():
				_host()
		KEY_J:
			if state == LOBBY and net_mode == "local" and players.is_empty():
				ip_box.visible = true
				ip_box.grab_focus()
				get_viewport().set_input_as_handled()


# Quem usa o mouse nesta maquina: online e o seu jogador, local e o do teclado 1.
func _mouse_player():
	if net_mode != "local":
		if my_index >= 0 and my_index < players.size():
			return players[my_index]
		return null
	return _player_by_device("kb1")


func _player_by_device(dev: String):
	for p in players:
		if p.device == dev:
			return p
	return null


func _chair_forward(p) -> Vector3:
	var f: Vector3 = -p.chair.global_transform.basis.z
	f.y = maxf(f.y, 0.0) + 0.08
	return f.normalized()


func _request_shot(p, dir: Vector3) -> void:
	if state != RACE or not p.has_gun or not p.seated:
		return
	if net_mode == "client":
		rpc_id(1, "net_shoot", dir)
	else:
		pending_shots.append([p, dir])


func _request_kick(p) -> void:
	if p == null or state != RACE or not p.seated:
		return
	if net_mode == "client":
		rpc_id(1, "net_kick")
	elif not pending_kicks.has(p):
		pending_kicks.append(p)


func _process_kicks() -> void:
	if pending_kicks.is_empty():
		return
	for p in pending_kicks:
		if state == RACE and is_instance_valid(p):
			p.do_kick()
	pending_kicks.clear()


func _update_aim() -> void:
	var mp = _mouse_player()
	# botao direito = primeira pessoa, com ou sem escopeta
	var want: bool = mp != null and state == RACE and mp.seated and not ui_open and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	if want and not aiming:
		look_yaw = mp.chair.global_rotation.y
		look_pitch = -0.05
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif not want and aiming:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	aiming = want
	gun_aim = aiming and mp.has_gun
	cross.visible = gun_aim
	fp_gun.visible = gun_aim
	if gun_aim:
		_update_crosshair(mp)
	fp_recoil = maxf(fp_recoil - get_process_delta_time() * 3.0, 0.0)
	fp_gun.position = Vector3(0.22, -0.2 + fp_recoil * 0.07, -0.45 + fp_recoil * 0.22)
	fp_gun.rotation.x = fp_recoil * 0.55
	if mp != null:
		# some com o proprio boneco pra ele nao tampar a visao
		mp.dummy.visible = mp.seated and not aiming
		if mp.has_gun and state == RACE:
			gun_hint.text = "ESCOPETA: %d tiro(s)  |  segure o botao direito pra mirar, esquerdo atira  (ou F)\nate %d m despedaca, mais longe so derruba" % [mp.shells, int(KILL_RANGE)]
		else:
			gun_hint.text = ""
	else:
		gun_hint.text = ""


# Ajusta o anel da mira ao espalhamento real e pinta conforme o alvo.
func _update_crosshair(mp) -> void:
	var h := get_viewport().get_visible_rect().size.y
	var r := tan(SHOT_SPREAD * 1.25) / tan(deg_to_rad(cam.fov) / 2.0) * h / 2.0
	var col := Color(1.0, 1.0, 1.0)
	var text := ""
	var from := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var q := PhysicsRayQueryParameters3D.create(from + fwd * 0.5, from + fwd * SHOT_RANGE)
	q.exclude = [mp.chair.get_rid(), mp.hitbox.get_rid()]
	q.collide_with_areas = true
	var res := get_world_3d().direct_space_state.intersect_ray(q)
	if not res.is_empty():
		var col_node = res["collider"]
		if col_node.has_meta("player"):
			var v = col_node.get_meta("player")
			if v != mp and not (col_node is Area3D and not v.seated):
				var hp: Vector3 = res["position"]
				var dist := from.distance_to(hp)
				if dist <= KILL_RANGE:
					col = Color(1.0, 0.2, 0.15)
					text = "DESPEDACA  %d m" % int(dist)
				else:
					col = Color(1.0, 0.7, 0.1)
					text = "DERRUBA  %d m" % int(dist)
	cross.set_state(r, col, text)


func _zoom_by(f: float) -> void:
	zoom = clampf(zoom * f, ZOOM_MIN, ZOOM_MAX)


# ---------------------------------------------------------------- jogo

func _process(delta: float) -> void:
	match state:
		LOBBY:
			_lobby()
		COUNTDOWN:
			countdown -= delta
			if countdown <= 0.0 and net_mode != "client":
				state = RACE
				big.text = ""
				for b in dyn:
					b.freeze = false
				for p in players:
					p.start_race()
				if net_mode == "host":
					rpc("net_set_state", RACE, "", Color.WHITE)
		RACE:
			if net_mode != "client":
				_race()
		DONE:
			pass

	_update_pickups(delta)
	# barrinha de quanto falta pra voltar pra cadeira
	var dp = _mouse_player()
	var down: bool = dp != null and state == RACE and not dp.seated and not dp.gone
	down_t = down_t + delta if down else 0.0
	down_bar.visible = down
	down_lbl.visible = down
	if down:
		var limit: float = dp.RESEAT_SHATTER if dp.shatter else dp.RESEAT_TIME
		down_bar.value = clampf(down_t / limit, 0.0, 1.0)
		down_lbl.text = "Voltando pra cadeira em %.1f s   (segure o extintor pra se jogar ate ela)" % maxf(limit - down_t, 0.0)
	if trick_time > 0.0:
		trick_time -= delta
		if trick_time <= 0.0:
			trick_lbl.text = ""
	_update_aim()
	_refresh_info()
	for i in players.size():
		bars[i].value = players[i].fuel

	if net_mode == "client" and have_snapshot:
		var k := 1.0 - exp(-18.0 * delta)
		for i in dyn.size():
			if dyn[i].global_position.distance_to(dyn_target[i].origin) > 12.0:
				dyn[i].global_transform = dyn_target[i]
			else:
				dyn[i].global_transform = dyn[i].global_transform.interpolate_with(dyn_target[i], k)

	_update_camera(delta)


func _update_pickups(delta: float) -> void:
	for i in pickups.size():
		var pk: Dictionary = pickups[i]
		var node: Node3D = pk["node"]
		node.rotate_y(delta * 2.0)
		if net_mode == "client":
			continue
		if not pk["active"]:
			pk["timer"] -= delta
			if pk["timer"] <= 0.0:
				pk["active"] = true
		elif state == RACE:
			for p in players:
				if p.gone or p.has_gun or not p.seated:
					continue
				var cp: Vector3 = p.chair.global_position
				if cp.distance_to(node.global_position) < 2.0:
					p.give_gun(GUN_SHELLS)
					pk["active"] = false
					pk["timer"] = GUN_RESPAWN
					break
		node.visible = pk["active"]


func _process_shots() -> void:
	if pending_shots.is_empty():
		return
	var space := get_world_3d().direct_space_state
	for shot in pending_shots:
		var p = shot[0]
		var dir: Vector3 = shot[1]
		if state != RACE or not is_instance_valid(p) or not p.has_gun or not p.seated or dir.length() < 0.5:
			continue
		dir = dir.normalized()
		p.use_shell()
		var origin: Vector3 = p.chair.global_position + Vector3.UP * 1.5 + dir * 0.5
		var victims := {}
		for i in 12:
			var d := (dir + Vector3(randf_range(-SHOT_SPREAD, SHOT_SPREAD), randf_range(-SHOT_SPREAD, SHOT_SPREAD), randf_range(-SHOT_SPREAD, SHOT_SPREAD))).normalized()
			var q := PhysicsRayQueryParameters3D.create(origin, origin + d * SHOT_RANGE)
			q.exclude = [p.chair.get_rid(), p.hitbox.get_rid()]
			q.collide_with_areas = true
			var res := space.intersect_ray(q)
			if res.is_empty():
				continue
			var col = res["collider"]
			if col.has_meta("player"):
				var v = col.get_meta("player")
				# cadeira vazia nao conta: tem que acertar o boneco (ou os pedacos dele)
				if v != p and not (col is Area3D and not v.seated):
					var hp: Vector3 = res["position"]
					var dist := origin.distance_to(hp)
					victims[v] = minf(victims.get(v, 9999.0), dist)
			elif col is RigidBody3D and not col.freeze:
				var hit: Vector3 = res["position"]
				col.apply_impulse(d * 30.0, hit - col.global_position)
		# Cone de acerto: quem esta dentro do anel da mira e sem parede no caminho leva o tiro,
		# mesmo que nenhum chumbo tenha batido certinho (ajuda quem atira online, com atraso).
		for v in players:
			if v == p or v.gone or victims.has(v):
				continue
			var target: Vector3 = v.focus_position() + Vector3.UP * (0.9 if v.seated else 0.0)
			var to := target - origin
			var tdist := to.length()
			if tdist < 0.2 or tdist > SHOT_RANGE:
				continue
			var ang := acos(clampf(to.normalized().dot(dir), -1.0, 1.0))
			if ang > SHOT_SPREAD * 1.5 + atan2(0.9, tdist):
				continue
			var los := PhysicsRayQueryParameters3D.create(origin, target)
			los.exclude = [p.chair.get_rid(), p.hitbox.get_rid()]
			var block := space.intersect_ray(los)
			if block.is_empty() or (block["collider"].has_meta("player") and block["collider"].get_meta("player") == v):
				victims[v] = tdist
		for v in victims:
			# de perto despedaca; de longe so derruba da cadeira
			if victims[v] <= KILL_RANGE:
				v.blast(dir)
			else:
				v.knockdown(dir)
		# Coice: joga a cadeira de quem atirou pra tras
		p.chair.apply_central_impulse(-dir * 200.0 + Vector3.UP * 50.0)
		p.chair.apply_torque_impulse(Vector3.UP * randf_range(-25.0, 25.0))
		p.grace = 0.6  # o coice nao conta como batida
		p.ext_impulse = 0.4
		_shot_fx(origin, dir, p.index)
		if net_mode == "host":
			rpc("net_shot_fx", origin, dir, p.index)
	pending_shots.clear()


func _shot_fx(origin: Vector3, dir: Vector3, shooter: int = -1) -> void:
	boom.play()
	world_fx.on_shot(origin)
	# coice animado: boneco de quem atirou deita pra tras, arma sobe
	if shooter >= 0 and shooter < players.size():
		var sp = players[shooter]
		if sp.anim != null:
			sp.anim.recoil = 1.0
		if sp == _mouse_player():
			fp_recoil = 1.0
	# rastros dos chumbos
	for i in 9:
		var d := (dir + Vector3(randf_range(-SHOT_SPREAD, SHOT_SPREAD), randf_range(-SHOT_SPREAD, SHOT_SPREAD), randf_range(-SHOT_SPREAD, SHOT_SPREAD))).normalized()
		var streak := Shapes.box(self, Vector3(0.05, 0.05, 9.0), Vector3.ZERO, Color(1.0, 0.9, 0.4), false)
		var smat: StandardMaterial3D = streak.material_override
		smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		streak.global_transform = Transform3D(Basis.looking_at(d, Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT), origin + d * 5.5)
		var tw := create_tween()
		tw.tween_property(streak, "scale", Vector3(0.1, 0.1, 1.0), 0.14)
		tw.tween_callback(streak.queue_free)
	# nuvem de fumaca que fica um instante no ar
	var smoke := CPUParticles3D.new()
	smoke.one_shot = true
	smoke.explosiveness = 0.9
	smoke.amount = 18
	smoke.lifetime = 0.9
	smoke.direction = dir
	smoke.spread = 35.0
	smoke.initial_velocity_min = 1.5
	smoke.initial_velocity_max = 5.0
	smoke.gravity = Vector3(0.0, 1.5, 0.0)
	smoke.scale_amount_min = 1.5
	smoke.scale_amount_max = 3.5
	var sm := SphereMesh.new()
	sm.radius = 0.16
	sm.height = 0.32
	sm.radial_segments = 8
	sm.rings = 4
	var smm := StandardMaterial3D.new()
	smm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smm.albedo_color = Color(0.85, 0.85, 0.85)
	sm.material = smm
	smoke.mesh = sm
	add_child(smoke)
	smoke.global_position = origin + dir * 0.4
	smoke.emitting = true
	get_tree().create_timer(1.6).timeout.connect(smoke.queue_free)
	var fx := CPUParticles3D.new()
	fx.one_shot = true
	fx.explosiveness = 1.0
	fx.amount = 40
	fx.lifetime = 0.3
	fx.direction = dir
	fx.spread = 16.0
	fx.initial_velocity_min = 14.0
	fx.initial_velocity_max = 30.0
	fx.gravity = Vector3.ZERO
	var m := SphereMesh.new()
	m.radius = 0.07
	m.height = 0.14
	m.radial_segments = 6
	m.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.75, 0.2)
	m.material = mat
	fx.mesh = m
	add_child(fx)
	fx.global_position = origin
	fx.emitting = true
	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.8, 0.4)
	flash.light_energy = 6.0
	flash.omni_range = 12.0
	fx.add_child(flash)
	get_tree().create_timer(0.08).timeout.connect(flash.queue_free)
	get_tree().create_timer(1.0).timeout.connect(fx.queue_free)


func _physics_process(_delta: float) -> void:
	if net_mode != "client":
		_process_shots()
		_process_kicks()
	if net_mode == "host":
		if multiplayer.get_peers().is_empty():
			return
		tick += 1
		if tick % 2 == 0:
			var out := PackedFloat32Array()
			out.append(float(players.size()))
			for p in players:
				p.write_state(out)
			var mask := 0
			for i in pickups.size():
				if pickups[i]["active"]:
					mask += 1 << i
			out.append(float(mask))
			rpc("net_snapshot", out)
			_send_dyn()
	elif net_mode == "client" and my_index >= 0:
		rpc_id(1, "net_input", PlayerScript.dev_axis("all"), PlayerScript.dev_fire("all"))


# Manda so os objetos soltos que estao se mexendo (mais alguns parados, em rodizio),
# pra cada pacote caber no limite da rede.
func _send_dyn() -> void:
	var n := dyn.size()
	if n == 0:
		return
	var out := PackedFloat32Array()
	var count := 0
	for i in n:
		var j := (dyn_cursor + i) % n
		if not dyn[j].sleeping:
			out.append(float(j))
			Shapes.put_xf(out, dyn[j].global_transform)
			count += 1
			if count >= 30:
				dyn_cursor = (j + 1) % n
				break
	for i in 4:
		var r := dyn_refresh % n
		dyn_refresh += 1
		out.append(float(r))
		Shapes.put_xf(out, dyn[r].global_transform)
	rpc("net_dyn", out)


func _open_inventory() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	inv_ui = load("res://inventory_ui.gd").new()
	layer.add_child(inv_ui)
	inv_ui.closed.connect(func():
		inv_ui = null
		layer.queue_free()
		cosmetics.refresh_mine())


func _lobby() -> void:
	# so entra jogador local na tela JOGO LOCAL do menu (e nao com o inventario aberto)
	if net_mode != "local" or menu.screen != "local" or inv_ui != null:
		return
	var devs: Array[String] = ["kb1", "kb2"]
	for j in Input.get_connected_joypads():
		devs.append("joy" + str(j))
	for dev in devs:
		if joined.has(dev) or players.size() >= SLOTS.size():
			continue
		if PlayerScript.dev_fire(dev):
			_spawn_player(dev, 0)
			joined.append(dev)


func _slot_pos(idx: int) -> Vector3:
	var slot: float = SLOTS[idx]
	return start_xf * Vector3(slot, 0.15, -6.0)


func _spawn_player(dev: String, peer: int):
	var idx := players.size()
	var p = PlayerScript.new()
	p.index = idx
	p.device = dev
	p.peer_id = peer
	p.color = PLAYER_COLORS[idx]
	add_child(p)
	p.build(_slot_pos(idx))
	players.append(p)
	var label := "J%d" % (idx + 1)
	if net_mode != "local" and peer == multiplayer.get_unique_id():
		label += " (voce)"
		my_index = idx
	_add_bar(p.color, label)
	cosmetics.on_spawn(p)
	hud.on_spawn(p)
	return p


func _clear_players() -> void:
	for p in players:
		p.queue_free()
	players.clear()
	safe_z.clear()
	trick_seen.clear()
	joined.clear()
	bars.clear()
	for c in bars_box.get_children():
		c.queue_free()
	my_index = -1
	cosmetics.reset()
	hud.reset()


func _start_countdown() -> void:
	state = COUNTDOWN
	countdown = 3.0
	if net_mode == "host":
		rpc("net_set_state", COUNTDOWN, "", Color.WHITE)


func _restart() -> void:
	for i in dyn.size():
		dyn[i].freeze = true
		dyn[i].global_transform = dyn_home[i]
		dyn[i].linear_velocity = Vector3.ZERO
		dyn[i].angular_velocity = Vector3.ZERO
	for p in players:
		if not p.gone:
			p.reset_to(_slot_pos(p.index))
	for pk in pickups:
		pk["active"] = true
		pk["timer"] = 0.0
	pending_shots.clear()
	safe_z.clear()
	for p in players:
		trick_seen[p] = p.trick_seq
	winner_index = -1
	trick_lbl.text = ""
	trick_time = 0.0
	aiming = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pending_kicks.clear()
	perks.reset()
	pads.reset()
	big.text = ""
	big.remove_theme_color_override("font_color")
	_start_countdown()


func _race() -> void:
	for p in players:
		if p.gone:
			continue
		var f: Vector3 = p.focus_position()
		var ground := _track_point(f.z)
		var cpos: Vector3 = p.chair.global_position
		var cground := _track_point(cpos.z)
		var inside: bool = absf(cpos.x) < TRACK_W / 2.0 - 0.05
		# ultimo ponto seguro: sentado, dentro da pista e com chao embaixo
		if p.seated and inside and p.on_ground:
			safe_z[p] = cpos.z
		# Sair da pista pode; o que nao pode e cair virar atalho. Quem despenca la embaixo
		# (ou sai voando pra muito longe) volta pra tras do ultimo ponto seguro.
		if f.y < ground.y - FALL_DEPTH or absf(f.x) > TRACK_W / 2.0 + 70.0:
			var back_z: float = minf(safe_z.get(p, cpos.z) + RESPAWN_BACK, -6.0)
			p.respawn(_track_point(back_z) + Vector3.UP * 1.5)
			continue
		# manobra acertada: mostra na tela de quem fez
		if p.trick_seq != trick_seen.get(p, 0):
			trick_seen[p] = p.trick_seq
			_show_trick(p.index, p.trick_text)
			if net_mode == "host":
				rpc("net_trick", p.index, p.trick_text)
		# so vence quem cruza a chegada por dentro da pista
		if p.seated and inside and cpos.z < finish_z:
			state = DONE
			winner_index = p.index
			if net_mode == "host":
				rpc("net_winner", p.index)
			var text := "JOGADOR %d VENCEU!" % (p.index + 1)
			big.text = text + "\nR pra jogar de novo"
			big.add_theme_color_override("font_color", p.color)
			if net_mode == "host":
				rpc("net_set_state", DONE, text + "\nesperando o host reiniciar", p.color)
			return


@rpc("authority", "call_remote", "reliable")
func net_winner(idx: int) -> void:
	if net_mode == "client":
		winner_index = idx


func _track_point(z: float) -> Vector3:
	for s in segs:
		var a: Vector3 = s["start"]
		var b: Vector3 = s["end"]
		if z <= a.z and z >= b.z:
			return a.lerp(b, (a.z - z) / (a.z - b.z))
	var first: Vector3 = segs[0]["start"]
	var last: Vector3 = segs[segs.size() - 1]["end"]
	return first if z > first.z else last


func _update_camera(delta: float) -> void:
	if menu.wants_camera():
		# menu inicial: a camera passeia pela largada
		menu.drive_camera(cam, delta)
		return
	if aiming:
		# Primeira pessoa: camera na cabeca do boneco, virada pelo mouse
		var mp = _mouse_player()
		var head: Vector3 = mp.chair.global_position + Vector3.UP * 1.5
		cam.global_transform = Transform3D(Basis.from_euler(Vector3(look_pitch, look_yaw, 0.0)), head)
		return
	var center := start_xf * Vector3(0.0, 0.0, -6.0)
	var spread := 0.0
	if net_mode != "local" and my_index >= 0 and my_index < players.size():
		# Online: cada um segue a propria cadeira
		center = players[my_index].focus_position()
	elif not players.is_empty():
		var n := 0
		var sum := Vector3.ZERO
		for p in players:
			if p.gone:
				continue
			var f: Vector3 = p.focus_position()
			sum += f
			n += 1
		if n > 0:
			center = sum / float(n)
			for p in players:
				if p.gone:
					continue
				var f2: Vector3 = p.focus_position()
				spread = maxf(spread, f2.distance_to(center))
	var target := center + Vector3(0.0, CAM_UP * zoom + spread * 0.7, CAM_BACK * zoom + spread * 0.9)
	cam.global_position = cam.global_position.lerp(target, 1.0 - exp(-5.0 * delta))
	cam.look_at(center + Vector3(0.0, 0.8, -2.0), Vector3.UP)


# ---------------------------------------------------------------- online

# Larga a partida atual (local ou online) e deixa tudo pronto pra tela inicial.
func _back_to_menu() -> void:
	if net_mode != "local":
		_leave_net("")
	else:
		_clear_players()
		perks.reset()
		pads.reset()
		state = LOBBY
		big.remove_theme_color_override("font_color")
		for i in dyn.size():
			dyn[i].freeze = true
			dyn[i].global_transform = dyn_home[i]
			dyn_target[i] = dyn_home[i]
			dyn[i].linear_velocity = Vector3.ZERO
			dyn[i].angular_velocity = Vector3.ZERO
	winner_index = -1
	big.text = ""
	status = ""
	pending_shots.clear()
	pending_kicks.clear()
	for pk in pickups:
		pk["active"] = true
		pk["timer"] = 0.0


func _host() -> void:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, SLOTS.size() - 1)
	if err != OK:
		status = "Nao deu pra abrir a porta %d (erro %d). Outro jogo aberto?" % [PORT, err]
		return
	multiplayer.multiplayer_peer = peer
	net_mode = "host"
	status = ""
	_spawn_player("all", 1)


func _on_ip_submitted(text: String) -> void:
	ip_box.visible = false
	ip_box.release_focus()
	_join_server(text)


func _join_server(address: String) -> void:
	var ip := address.strip_edges()
	if ip == "":
		ip = "127.0.0.1"
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, PORT)
	if err != OK:
		status = "Endereco invalido: %s" % ip
		return
	multiplayer.multiplayer_peer = peer
	net_mode = "client"
	status = "Conectando em %s..." % ip
	for b in dyn:
		b.freeze = true


func _leave_net(msg: String) -> void:
	multiplayer.multiplayer_peer = null
	net_mode = "local"
	status = msg
	version_warning = ""
	have_snapshot = false
	_clear_players()
	perks.reset()
	pads.reset()
	state = LOBBY
	big.remove_theme_color_override("font_color")
	for i in dyn.size():
		dyn[i].freeze = true
		dyn[i].global_transform = dyn_home[i]
		dyn_target[i] = dyn_home[i]
		dyn[i].linear_velocity = Vector3.ZERO
		dyn[i].angular_velocity = Vector3.ZERO


func _on_connected() -> void:
	status = "Conectado!"


func _on_connection_failed() -> void:
	_leave_net("Nao consegui conectar. Confere o IP e se o host abriu o servidor.")


func _on_server_lost() -> void:
	_leave_net("O host fechou o servidor.")


func _on_peer_connected(id: int) -> void:
	if net_mode != "host":
		return
	if state != LOBBY or players.size() >= SLOTS.size():
		multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	rpc_id(id, "net_version", game_version)
	for p in players:
		rpc_id(id, "net_add_player", p.index, p.peer_id)
	var np = _spawn_player("", id)
	np.use_net_input = true
	rpc("net_add_player", np.index, id)


func _on_peer_disconnected(id: int) -> void:
	if net_mode != "host":
		return
	for p in players:
		if p.peer_id == id and not p.gone:
			p.mark_gone()


func _show_trick(idx: int, text: String) -> void:
	if idx < 0 or idx >= players.size():
		return
	var p = players[idx]
	sounds.play("manobra", p.chair.global_position)
	hud.on_trick(idx, text)
	if p == _mouse_player():
		trick_lbl.text = text + "!  +BOOST"
		trick_time = 1.8


@rpc("authority", "call_remote", "reliable")
func net_trick(idx: int, text: String) -> void:
	if net_mode == "client":
		_show_trick(idx, text)


@rpc("authority", "call_remote", "reliable")
func net_version(v: int) -> void:
	if net_mode == "client" and v != game_version:
		version_warning = "ATENCAO: o host esta na versao %d e voce na %d. Feche e abra o jogo pra atualizar." % [v, game_version]


@rpc("authority", "call_remote", "reliable")
func net_add_player(idx: int, peer: int) -> void:
	if net_mode != "client" or idx != players.size():
		return
	var p = _spawn_player("", peer)
	p.puppet = true


@rpc("authority", "call_remote", "reliable")
func net_set_state(s: int, text: String, col: Color) -> void:
	if net_mode != "client":
		return
	state = s
	if s == COUNTDOWN:
		winner_index = -1
		trick_lbl.text = ""
		countdown = 3.0
		big.text = ""
		big.remove_theme_color_override("font_color")
	elif s == RACE:
		big.text = ""
	elif s == DONE:
		big.text = text
		big.add_theme_color_override("font_color", col)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func net_input(axis: float, fire: bool) -> void:
	if net_mode != "host":
		return
	var id := multiplayer.get_remote_sender_id()
	for p in players:
		if p.peer_id == id:
			p.net_axis = clampf(axis, -1.0, 1.0)
			p.net_fire = fire
			return


@rpc("authority", "call_remote", "unreliable_ordered")
func net_snapshot(data: PackedFloat32Array) -> void:
	if net_mode != "client" or data.is_empty():
		return
	if int(data[0]) != players.size():
		return
	var o := 1
	for p in players:
		o = p.read_state(data, o)
	if o < data.size():
		var mask := int(data[o])
		for i in pickups.size():
			var node: Node3D = pickups[i]["node"]
			node.visible = (mask & (1 << i)) != 0
	have_snapshot = true


@rpc("any_peer", "call_remote", "reliable")
func net_shoot(dir: Vector3) -> void:
	if net_mode != "host":
		return
	var id := multiplayer.get_remote_sender_id()
	for p in players:
		if p.peer_id == id and not p.gone:
			pending_shots.append([p, dir])
			return


@rpc("any_peer", "call_remote", "reliable")
func net_kick() -> void:
	if net_mode != "host":
		return
	var id := multiplayer.get_remote_sender_id()
	for p in players:
		if p.peer_id == id and not p.gone:
			if not pending_kicks.has(p):
				pending_kicks.append(p)
			return


@rpc("authority", "call_remote", "reliable")
func net_shot_fx(origin: Vector3, dir: Vector3, shooter: int) -> void:
	if net_mode == "client":
		_shot_fx(origin, dir, shooter)


@rpc("authority", "call_remote", "unreliable")
func net_dyn(data: PackedFloat32Array) -> void:
	if net_mode != "client":
		return
	var o := 0
	while o + 8 <= data.size():
		var idx := int(data[o])
		if idx >= 0 and idx < dyn.size():
			dyn_target[idx] = Shapes.get_xf(data, o + 1)
		o += 8
