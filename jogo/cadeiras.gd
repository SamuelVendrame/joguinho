extends Node3D
# Danca das cadeiras (treino, sem rede): PROPOSTA 0611 - REDUCAO DE QUADRO.
# N voluntarios a pe, N-1 cadeiras de escritorio. Enquanto a musica toca as cadeiras ficam
# TRAVADAS (luz vermelha) e rodam sozinhas pela sala. A musica para: destravam (luz verde),
# quem encosta numa livre senta e o cinto leva 2 s pra fechar; ate la um soco ou uma
# rasteira arranca ele dali. Fim da contagem: o alcapao abre embaixo de quem esta em pe.
# O boneco e o combate estao em sentante.gd (cmd + step, igual ao lutador.gd).
#
# Rede (igual a corrida: ENet, host manda em tudo, porta 24565): o host simula voluntarios,
# robos, cadeiras, fases e objetos. O cliente so manda o que esta apertando (net_cmd) e
# desenha o que chega: retrato do estado ~30x por segundo (net_snap, sem garantia) e os
# avisos que nao podem se perder (net_start, net_phase, net_throw, net_sfx, net_lobby).

const SentScript = preload("res://sentante.gd")
const VolScript = preload("res://voluntario.gd")
const Roupas = preload("res://roupas.gd")
const Estilo = preload("res://estilo.gd")
const Modelo = preload("res://modelo.gd")
const HudScript = preload("res://hud.gd")
const UI = preload("res://ui.gd")
const SoundsScript = preload("res://sounds.gd")

# ---- Numeros para brincar ----
const SIZES := [4, 8, 12, 16]
const MUSIC_MIN := 6.0         # a musica toca entre isso...
const MUSIC_MAX := 14.0        # ...e isso (s)
const STOP_TIME := 7.0         # tempo pra sentar depois que a musica para
const INTRO_TIME := 1.8
const DROP_TIME := 2.5
const RESULT_TIME := 2.2
const CHAIR_SPEED := 2.0       # velocidade das cadeiras na 1a rodada (m/s)
const CHAIR_SPEED_UP := 0.3    # quanto aumenta por rodada
const CHAIR_SPEED_MAX := 5.2
const CHAIR_R := 0.55          # raio da cadeira pra batida entre elas
const SIT_DIST := 1.2          # perto assim de uma cadeira livre e apertando E: senta
const ZAP_DIST := 0.8          # encostou a menos disso de uma travada: leva choque
const THROW_CD := 2.0
const WALL_SEGS := 48
const RATE := 22050
const NET_VERSION := 3         # muda quando o formato da rede muda; versoes diferentes nao jogam juntas
const NET_PORT := 24565        # a mesma porta da corrida (o pessoal ja liberou)
const MAX_CLIENTS := 15
const SNAP_EVERY := 2          # um retrato a cada N passos de fisica (60 / 2 = 30 por segundo)
const STATES := ["livre", "soco", "parry", "rasteira", "levanta", "atordoado", "caido", "sentado", "caindo"]
const SOUNDS := ["bonk", "pop", "zap", "ai", "grito", "estouro", "tchau", "cinto", "bipe", "freio"]

const NAMES := ["Jorge", "Marta", "Cleber", "Sueli", "Edson", "Rita", "Valdir", "Neide", "Odair", "Ivone",
	"Gilson", "Dirce", "Nelson", "Zuleica", "Ademir", "Solange", "Lourival", "Marlene"]
const WINGS := [Color(0.24, 0.55, 0.95), Color(0.84, 0.2, 0.42), Color(0.18, 0.66, 0.43), Color(0.56, 0.36, 0.88),
	Color(0.95, 0.76, 0.11), Color(0.1, 0.72, 0.75), Color(0.93, 0.93, 0.9), Color(0.35, 0.38, 0.45)]
const SKINS := [Color(0.94, 0.82, 0.72), Color(0.89, 0.79, 0.68), Color(0.84, 0.67, 0.53), Color(0.79, 0.6, 0.45),
	Color(0.54, 0.35, 0.24), Color(0.36, 0.23, 0.15)]
const HAIRS := [Color(0.11, 0.11, 0.12), Color(0.29, 0.17, 0.09), Color(0.42, 0.29, 0.17), Color(0.7, 0.26, 0.12),
	Color(0.85, 0.7, 0.29), Color(0.73, 0.73, 0.71)]
const STYLES := ["curto", "curto", "comprido", "coque", "careca"]
const CHAIR_COLS := [Color(0.2, 0.42, 0.75), Color(0.72, 0.22, 0.25), Color(0.2, 0.55, 0.42), Color(0.45, 0.33, 0.66),
	Color(0.3, 0.33, 0.4), Color(0.8, 0.5, 0.15)]
const C_LOCK := Color(0.95, 0.12, 0.1)
const C_FREE := Color(0.15, 0.95, 0.3)
const C_BUSY := Color(1.0, 0.8, 0.1)
const C_SAFE := Color(0.2, 0.55, 1.0)

enum { SETUP, INTRO, MUSIC, STOP, DROP, RESULT, CHAMP }

var state := SETUP
var state_t := 0.0
var size_i := 1
var bots_only := false         # so pra teste: ninguem no teclado
var entrants: Array = []       # {name, cfg, peer, human, alive, p, ai, crowd, slot, held, net_move, net_held, throw_cd}
var chairs: Array = []         # {id, node, pos, vel, heading, turn, spin, who, mat, light, tpos, tyaw}
var net_mode := "local"        # "local", "host" ou "client"
var port := NET_PORT
var net_version_n := NET_VERSION
var lobby: Array = []          # host: {peer, name} de quem esta na sala (ele incluso)
var lobby_names: Array = []    # o que aparece na tela (host e cliente)
var lobby_seats := 8
var lobby_playing := false
var status := ""
var roster: Array = []         # {name, peer, cfg} da partida atual
var out_order: Array = []      # indices na ordem em que foram desligados
var peer_slot := {}            # host: peer -> indice em entrants
var net_tick := 0
var snap_seq := 0
var snap_bytes := 0
var snap_count := 0
var last_snap_clock := 0.0
var sfx_out := PackedByteArray()
var debug_lag := 0.0           # teste: atrasa tudo que chega pela rede (s)
var lag_q: Array = []
var test_keys = null           # teste: [Vector2, bits] no lugar do teclado
var typing_ip := false
var human_i := -1
var round_n := 0
var music_len := 8.0
var stop_left := 0.0
var chair_speed := CHAIR_SPEED
var room_r := 7.0
var out_n := 0
var fallen: Array = []         # indices de quem caiu nesta rodada
var holes: Array = []
var prev := {"punch": false, "parry": false, "sweep": false}
var thrown: Array = []
var throw_cd := 0.0
var bot_throw := 2.0
var last_beep := 0
var clock := 0.0

var cam: Camera3D
var room: Node3D
var actors: Node3D
var speakers: Array = []
var reticle: MeshInstance3D
var music: AudioStreamPlayer
var sfx_bank := {}
var sfx_pool: Array = []
var sfx_next := 0

var l_round: Label
var l_phase: Label
var l_hint: Label
var l_count: Label
var l_me: Label
var l_you: Label
var ip_box: LineEdit
var play_root: Control         # tudo que so aparece com a partida rodando
var hint_root: Control
var me_root: Control
var setup_root: Control
var sizes_root: Control
var modes_root: Control
var ip_root: Control
var f_sizes: Label
var f_head: Label
var f_body: Label
var f_status: Label
var size_boxes: Array = []
var banner := {}
var end_banner := {}
var stamp := {}
var sheet := {}
var count_bar := {}
var keys_bar: Control
var keys_mode := ""
var champ_text := ""           # o que esta escrito no resultado (os testes leem)
var stamp_text := ""
var eq: Array = []
var belt_bars: Array = []      # [fundo, barra] por voluntario


func _ready() -> void:
	randomize()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_world()
	_build_sound()
	_build_hud()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_lost)
	_show_setup()


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	# fecha a sala ao sair da cena, senao a corrida nao consegue abrir a dela depois
	if net_mode != "local":
		multiplayer.multiplayer_peer = null


# ---------------------------------------------------------------- mundo

func _build_world() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-58.0, -24.0, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.1, 0.11, 0.14)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.86, 0.88, 0.95)
	env.ambient_light_energy = 0.45
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	cam = Camera3D.new()
	cam.fov = 50.0
	cam.position = Vector3(0.0, 9.0, 12.0)
	add_child(cam)
	cam.look_at(Vector3(0.0, 0.5, 0.0), Vector3.UP)
	cam.current = true

	# o chao de verdade e uma laje so; o alcapao e quem cai deixando de colidir com ela
	var body := StaticBody3D.new()
	body.collision_layer = SentScript.LAYER_FLOOR
	body.collision_mask = 0
	add_child(body)
	var shape := BoxShape3D.new()
	shape.size = Vector3(80.0, 1.0, 80.0)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = -0.5
	body.add_child(cs)

	actors = Node3D.new()
	add_child(actors)
	var rt := TorusMesh.new()
	rt.inner_radius = 0.55
	rt.outer_radius = 0.7
	reticle = MeshInstance3D.new()
	reticle.mesh = rt
	reticle.material_override = _flat(Color(0.9, 0.15, 0.1))
	reticle.scale.y = 0.1
	reticle.visible = false
	add_child(reticle)
	_build_room(_radius_for(SIZES[size_i]))


func _radius_for(n: int) -> float:
	return clampf(4.4 + 0.29 * float(n), 5.5, 9.0)


func _flat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _cyl(parent: Node3D, r_top: float, r_bottom: float, h: float, col: Color, pos: Vector3, outline_w: float, shadows: bool) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r_top
	mesh.bottom_radius = r_bottom
	mesh.height = h
	mesh.radial_segments = 14 if maxf(r_top, r_bottom) < 1.0 else 48
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Estilo.toon(col, shadows)
	mi.position = pos
	parent.add_child(mi)
	if outline_w > 0.0:
		Estilo.outline(mi, outline_w)
	return mi


func _box(parent: Node3D, size: Vector3, col: Color, pos: Vector3, outline_w: float, shadows: bool) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Estilo.toon(col, shadows)
	mi.position = pos
	parent.add_child(mi)
	if outline_w > 0.0:
		Estilo.outline(mi, outline_w)
	return mi


func _ring(parent: Node3D, r_in: float, r_out: float, mat: Material, y: float) -> MeshInstance3D:
	var tm := TorusMesh.new()
	tm.inner_radius = r_in
	tm.outer_radius = r_out
	tm.rings = 40
	tm.ring_segments = 6
	var mi := MeshInstance3D.new()
	mi.mesh = tm
	mi.material_override = mat
	mi.scale.y = 0.05
	mi.position.y = y
	parent.add_child(mi)
	return mi


func _text3d(parent: Node3D, text: String, pos: Vector3, px: float, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 96
	l.pixel_size = px
	l.modulate = col
	l.outline_size = 0
	l.position = pos
	parent.add_child(l)
	return l


# Sala redonda de escritorio: carpete, divisorias (baixas do lado da camera, altas no fundo,
# onde fica a plateia dos desligados) e duas caixas de som.
func _build_room(r: float) -> void:
	if room != null:
		room.queue_free()
	room_r = r
	room = Node3D.new()
	add_child(room)
	speakers = []
	_cyl(room, r + 1.1, r + 1.1, 1.0, Color(0.3, 0.35, 0.44), Vector3(0.0, -0.5, 0.0), 0.0, true)
	_cyl(room, r * 0.62, r * 0.62, 0.02, Color(0.35, 0.4, 0.5), Vector3(0.0, 0.002, 0.0), 0.0, true)
	_ring(room, r - 0.5, r - 0.3, Estilo.toon(Color(0.95, 0.76, 0.11)), 0.012)
	# fundo do poco, bem la embaixo
	_cyl(room, 60.0, 60.0, 1.0, Color(0.07, 0.07, 0.09), Vector3(0.0, -12.0, 0.0), 0.0, true)
	var seg_w := TAU * (r + 0.5) / float(WALL_SEGS) * 1.04
	for i in WALL_SEGS:
		var a := float(i) * TAU / float(WALL_SEGS)
		var k := clampf((0.25 - sin(a)) / 0.45, 0.0, 1.0)
		var h := lerpf(0.4, 2.2, k)
		var col := Color(0.63, 0.61, 0.53) if i % 2 == 0 else Color(0.56, 0.55, 0.49)
		var w := _box(room, Vector3(seg_w, h, 1.0), col, Vector3(cos(a) * (r + 0.5), h * 0.5, sin(a) * (r + 0.5)), Estilo.W_PROP, true)
		w.rotation.y = PI / 2.0 - a
		if k >= 1.0:
			var strip := _box(room, Vector3(seg_w, 0.16, 0.04), Color(0.3, 0.33, 0.4), Vector3(cos(a) * (r - 0.02), 0.5, sin(a) * (r - 0.02)), 0.0, true)
			strip.rotation.y = PI / 2.0 - a
	# quadro de avisos: placa reta na frente da divisoria (que e curva e taparia o texto)
	var bz := -(r - 0.32)
	_box(room, Vector3(3.1, 1.15, 0.08), Color(0.93, 0.92, 0.86), Vector3(0.0, 1.35, bz), Estilo.W_PROP, false)
	_text3d(room, "PROPOSTA 0611", Vector3(0.0, 1.6, bz + 0.05), 0.0037, Color(0.1, 0.11, 0.14))
	_text3d(room, "REDUCAO DE QUADRO", Vector3(0.0, 1.13, bz + 0.05), 0.0029, Color(0.75, 0.14, 0.1))
	for s in [-1.0, 1.0]:
		var a2 := deg_to_rad(270.0 + s * 74.0)
		var sp := Node3D.new()
		sp.position = Vector3(cos(a2) * (r + 0.5), 2.2, sin(a2) * (r + 0.5))
		sp.rotation.y = atan2(-sp.position.x, -sp.position.z)
		room.add_child(sp)
		_box(sp, Vector3(1.0, 1.5, 0.8), Color(0.17, 0.18, 0.22), Vector3(0.0, 0.75, 0.0), Estilo.W_PROP, false)
		for y in [0.45, 1.05]:
			var cone := _cyl(sp, 0.3, 0.3, 0.06, Color(0.5, 0.52, 0.58), Vector3(0.0, y, 0.41), Estilo.W_ITEM, false)
			cone.rotation.x = PI / 2.0
			speakers.append(cone)


# ---------------------------------------------------------------- som

func _build_sound() -> void:
	# o banco de sons do jogo sabe fabricar as ondas; aqui so pego as fabricas emprestadas
	var lib = SoundsScript.new()
	sfx_bank["bonk"] = lib._bonk()
	sfx_bank["pop"] = lib._sweep(0.09, 280.0, 950.0, 0.0)
	sfx_bank["zap"] = lib._sweep(0.2, 1400.0, 2700.0, 1.0)
	sfx_bank["ai"] = lib._voice(0.28, 600.0, 680.0, 420.0, 0.2)
	sfx_bank["grito"] = lib._voice(0.95, 520.0, 760.0, 230.0, 0.55)
	sfx_bank["estouro"] = lib._boom()
	sfx_bank["tchau"] = lib._sweep(0.55, 1900.0, 380.0, 0.0)
	sfx_bank["cinto"] = lib._sweep(0.06, 1500.0, 2600.0, 0.0)
	sfx_bank["bipe"] = lib._sweep(0.1, 880.0, 880.0, 1.0)
	sfx_bank["freio"] = lib._sweep(0.45, 900.0, 120.0, 0.0)
	lib.free()
	for i in 8:
		var pl := AudioStreamPlayer.new()
		add_child(pl)
		sfx_pool.append(pl)
	music = AudioStreamPlayer.new()
	music.stream = _make_music()
	music.volume_db = -9.0
	add_child(music)


# Som que nasce da simulacao: toca aqui e, no host, vai pros clientes junto no fim do passo.
func _sfx(sound: String, pitch: float = 1.0, db: float = -4.0) -> void:
	_play(sound, pitch, db)
	if net_mode == "host":
		var k := SOUNDS.find(sound)
		if k >= 0 and sfx_out.size() < 24:
			sfx_out.append(k)
			sfx_out.append(int(clampf(-db, 0.0, 40.0)))


func _play(sound: String, pitch: float = 1.0, db: float = -4.0) -> void:
	if not sfx_bank.has(sound):
		return
	var pl: AudioStreamPlayer = sfx_pool[sfx_next]
	sfx_next = (sfx_next + 1) % sfx_pool.size()
	pl.stream = sfx_bank[sound]
	pl.pitch_scale = pitch
	pl.volume_db = db
	pl.play()


# Musiquinha de elevador em laco (4 compassos, 150 bpm): melodia de onda quadrada,
# baixo de onda triangular, bumbo no tempo e chimbal no contratempo.
func _make_music() -> AudioStreamWAV:
	var mel := [72, 76, 79, 76, 72, 76, 79, 76, 74, 77, 81, 77, 74, 77, 81, 77,
		76, 79, 84, 79, 76, 79, 84, 83, 81, 79, 77, 74, 71, 74, 72, 0]
	var bas := [48, 43, 48, 43, 50, 45, 50, 45, 48, 43, 52, 48, 41, 43, 48, 43]
	var step_n := int(0.2 * RATE)
	var total := step_n * mel.size()
	var data := PackedByteArray()
	data.resize(total * 2)
	var ph_m := 0.0
	var ph_b := 0.0
	var idx := 0
	for s in mel.size():
		var note: int = mel[s]
		var bnote: int = bas[s >> 1]
		var fm := 440.0 * pow(2.0, float(note - 69) / 12.0) / float(RATE)
		var fb := 440.0 * pow(2.0, float(bnote - 69) / 12.0) / float(RATE)
		var on_beat := s % 2 == 0
		for j in step_n:
			var u := float(j) / float(step_n)
			var t := u * 0.2
			var v := 0.0
			if note > 0:
				ph_m = fmod(ph_m + fm, 1.0)
				v += (0.2 if ph_m < 0.5 else -0.2) * (1.0 - u * 0.8) * minf(u * 40.0, 1.0)
			ph_b = fmod(ph_b + fb, 1.0)
			v += (absf(ph_b * 4.0 - 2.0) - 1.0) * 0.3 * (1.0 - u * 0.5)
			if on_beat:
				v += sin(TAU * (50.0 + 80.0 * exp(-t * 40.0)) * t) * exp(-t * 16.0) * 0.45
			else:
				v += randf_range(-1.0, 1.0) * exp(-t * 55.0) * 0.14
			data.encode_s16(idx, int(clampf(v, -1.0, 1.0) * 30000.0))
			idx += 2
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = total
	return wav


# ---------------------------------------------------------------- tela

func _rect(layer: Node, pos: Vector2, size: Vector2, col: Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = col
	r.position = pos
	r.size = size
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(r)
	return r


# Interface montada com o kit do jogo (ui.gd): papel, tarja, chapas escuras e carimbo.
func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var center := HORIZONTAL_ALIGNMENT_CENTER
	# barras de cinto e etiqueta "VOCE" seguem os bonecos, entao ficam por baixo do resto
	for i in 16:
		var back := _rect(layer, Vector2.ZERO, Vector2(66.0, 14.0), UI.INK)
		var bar := _rect(layer, Vector2.ZERO, Vector2(60.0, 8.0), C_BUSY)
		back.visible = false
		bar.visible = false
		belt_bars.append([back, bar])
	l_you = UI.text(layer, "VOCE", Vector2.ZERO, Vector2(120.0, 26.0), 19, UI.WARN, center, true, 7)
	l_you.visible = false
	UI.hazard(layer, Vector2(0.0, 0.0), Vector2(1280.0, 8.0))
	l_round = UI.chip(layer, "", Vector2(440.0, 22.0), Vector2(400.0, 30.0), 18, UI.WARN)

	play_root = _group(layer)
	l_count = UI.chip(play_root, "", Vector2(28.0, 22.0), Vector2(250.0, 30.0), 16, UI.LIGHT)
	l_phase = UI.chip(play_root, "", Vector2(410.0, 58.0), Vector2(460.0, 46.0), 30, UI.PAPER)
	# equalizador dentro da chapa da fase: mexe so com a musica tocando
	for i in 10:
		var x := 424.0 + float(i) * 10.0 if i < 5 else 810.0 + float(i - 5) * 10.0
		eq.append(_rect(play_root, Vector2(x, 70.0), Vector2(6.0, 26.0), UI.WARN))
	count_bar = UI.bar(play_root, Vector2(410.0, 108.0), Vector2(460.0, 16.0), UI.GREEN)
	hint_root = _group(play_root)
	l_hint = UI.chip(hint_root, "", Vector2(300.0, 130.0), Vector2(680.0, 26.0), 15, UI.LIGHT)
	me_root = _group(play_root)
	l_me = UI.chip(me_root, "", Vector2(360.0, 630.0), Vector2(560.0, 36.0), 20, UI.WARN)
	sheet = UI.sheet(play_root, Vector2(1016.0, 22.0), Vector2(236.0, 400.0), "QUADRO DE PESSOAL")

	banner = UI.banner(layer, 176.0, 700.0)
	end_banner = UI.banner(layer, 556.0, 760.0)
	stamp = UI.stamp(layer, Vector2(640.0, 150.0))
	keys_bar = UI.keys(layer, [])

	# formulario da tela inicial / sala de espera
	setup_root = _group(layer)
	UI.panel(setup_root, Vector2(230.0, 96.0), Vector2(820.0, 484.0), "paper")
	UI.hazard(setup_root, Vector2(232.0, 98.0), Vector2(816.0, 10.0))
	UI.text(setup_root, "PROPOSTA 0611  -  EM HOMOLOGACAO", Vector2(260.0, 122.0), Vector2(760.0, 26.0), 17, UI.MUTED)
	UI.text(setup_root, "REDUCAO DE QUADRO", Vector2(260.0, 140.0), Vector2(760.0, 64.0), 54, UI.INK)
	var d := UI.text(setup_root, "Ha sempre uma cadeira a menos que voluntarios. Com musica, as cadeiras ficam travadas (luz vermelha). Quando ela para, chegue numa de luz verde, aperte E e aguente 2 s ate o cinto fechar: antes disso uma rasteira te arranca dali. Quem ficar em pe e desligado.",
		Vector2(260.0, 206.0), Vector2(760.0, 78.0), 18, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, false)
	UI.wrap_text(d, Vector2(760.0, 78.0))
	sizes_root = _group(setup_root)
	f_sizes = UI.text(sizes_root, "VOLUNTARIOS", Vector2(260.0, 292.0), Vector2(760.0, 24.0), 16, UI.MUTED)
	for i in SIZES.size():
		var pos := Vector2(260.0 + i * 112.0, 320.0)
		var p := UI.panel(sizes_root, pos, Vector2(100.0, 60.0), "line")
		UI.text(sizes_root, str(SIZES[i]), pos, Vector2(100.0, 60.0), 36, UI.INK, center)
		UI.text(sizes_root, "tecla %d" % (i + 1), pos + Vector2(0.0, 62.0), Vector2(100.0, 20.0), 14, UI.MUTED, center, false)
		size_boxes.append(p)
	modes_root = _group(setup_root)
	UI.text(modes_root, "COMO JOGAR", Vector2(260.0, 410.0), Vector2(760.0, 24.0), 16, UI.MUTED)
	var modes := [["ENTER", "Sozinho com robos"], ["H", "Abrir sala (host)"], ["C", "Conectar numa sala"]]
	for i in modes.size():
		var pos2 := Vector2(260.0 + i * 256.0, 438.0)
		UI.panel(modes_root, pos2, Vector2(244.0, 64.0), "line")
		var cap := UI.panel(modes_root, pos2 + Vector2(10.0, 14.0), Vector2(74.0 if i == 0 else 40.0, 36.0), "line")
		cap.add_theme_stylebox_override("panel", UI.box(UI.INK, UI.INK, 2, 4))
		UI.text(modes_root, str(modes[i][0]), pos2 + Vector2(10.0, 14.0), Vector2(74.0 if i == 0 else 40.0, 36.0), 18, UI.PAPER, center)
		UI.text(modes_root, str(modes[i][1]), pos2 + Vector2(94.0 if i == 0 else 60.0, 0.0), Vector2(150.0 if i == 0 else 180.0, 64.0), 18, UI.INK,
			HORIZONTAL_ALIGNMENT_LEFT, true)
	f_head = UI.text(setup_root, "", Vector2(260.0, 292.0), Vector2(760.0, 30.0), 22, UI.INK)
	f_body = UI.text(setup_root, "", Vector2(260.0, 326.0), Vector2(760.0, 150.0), 19, UI.INK, HORIZONTAL_ALIGNMENT_LEFT, false)
	UI.wrap_text(f_body, Vector2(760.0, 150.0))
	f_status = UI.text(setup_root, "", Vector2(260.0, 524.0), Vector2(760.0, 56.0), 18, UI.RED)
	UI.wrap_text(f_status, Vector2(760.0, 56.0))
	ip_root = _group(setup_root)
	ip_root.theme = UI.theme()
	ip_box = LineEdit.new()
	ip_box.position = Vector2(260.0, 380.0)
	ip_box.size = Vector2(420.0, 50.0)
	ip_box.placeholder_text = "IP do host"
	ip_box.max_length = 60
	ip_box.add_theme_color_override("font_color", UI.LIGHT)
	ip_box.text_submitted.connect(_on_ip_submitted)
	ip_box.gui_input.connect(_on_ip_key)
	ip_root.add_child(ip_box)


# Um no vazio pra poder esconder varias pecas do kit de uma vez (a chapa do kit devolve
# so o texto, entao o fundo dela nao da pra esconder sozinho).
func _group(parent: Node) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c


func _say(big: String, sub: String = "", col: Color = UI.INK) -> void:
	UI.set_banner(banner, big, sub, col)


# Tira de controles no pe da tela. So remonta quando a situacao muda.
func _keys(mode: String) -> void:
	if mode == keys_mode:
		return
	keys_mode = mode
	var items: Array = []
	match mode:
		"setup":
			items = [["1 2 3 4", "quantos voluntarios"], ["ENTER", "joga sozinho"], ["H", "abre sala"], ["C", "conecta"], ["ESC", "volta pro menu"]]
		"host":
			items = [["1 2 3 4", "lugares"], ["ENTER", "comeca"], ["ESC", "fecha a sala"]]
		"client":
			items = [["", "Aguardando o host."], ["ESC", "sai da sala"]]
		"ip":
			items = [["ENTER", "conecta"], ["ESC", "cancela"]]
		"jogo":
			items = [["WASD", "anda"], ["E", "senta na cadeira verde"], ["SHIFT / L", "rasteira"], ["ESPACO", "pulo"]]
		"fora_local":
			items = [["CLIQUE", "joga um objeto na sala"], ["F", "acelera"], ["ESC", "sai"]]
		"fora_net":
			items = [["CLIQUE", "joga um objeto na sala"], ["ESC", "sai da sala"]]
		"demo":
			items = [["", "Demonstracao: so robos."], ["ESC", "sai"]]
		"assiste":
			items = [["", "Assistindo. Voce entra na proxima partida."], ["ESC", "sai da sala"]]
		"fim_local":
			items = [["R", "joga de novo"], ["ESC", "volta pro menu"]]
		"fim_host":
			items = [["R", "volta pra sala com todo mundo"], ["ESC", "fecha a sala"]]
		"fim_client":
			items = [["", "Aguardando o host voltar pra sala."], ["ESC", "sai da sala"]]
	UI.set_keys(keys_bar, items)


func _hud_play(on: bool) -> void:
	play_root.visible = on
	if not on:
		l_you.visible = false
		for b in belt_bars:
			b[0].visible = false
			b[1].visible = false


func _show_setup() -> void:
	state = SETUP
	state_t = 0.0
	Engine.time_scale = 1.0
	if music != null:
		music.stop()
	_clear_match()
	var n: int = SIZES[size_i]
	if absf(_radius_for(n) - room_r) > 0.01:
		_build_room(_radius_for(n))
	_hud_play(false)
	reticle.visible = false
	UI.set_stamp(stamp, "")
	stamp_text = ""
	champ_text = ""
	_say("", "")
	UI.set_banner(end_banner, "", "")
	_setup_text()


# Tela de espera: sozinho (escolhe jogar com robos, abrir sala ou conectar), host ou cliente.
# Tela de espera: sozinho (escolhe jogar com robos, abrir sala ou conectar), host ou cliente.
func _setup_text() -> void:
	if state != SETUP:
		return
	setup_root.visible = true
	f_status.text = status
	ip_root.visible = typing_ip
	modes_root.visible = false
	sizes_root.visible = false
	f_head.position.y = 292.0
	f_body.position.y = 326.0
	f_head.text = ""
	f_body.text = ""
	var marked := size_i
	if net_mode == "host":
		var seats := _seats()
		l_round.text = "SALA ABERTA  -  PORTA %d" % port
		sizes_root.visible = true
		f_sizes.text = "LUGARES  (robos completando: %d)" % (seats - lobby.size())
		if seats != SIZES[size_i]:
			marked = -1
			f_sizes.text = "LUGARES: %d  (tem mais gente que o escolhido; robos: 0)" % seats
		f_head.position.y = 410.0
		f_body.position.y = 442.0
		f_head.text = "NA SALA (%d)" % lobby_names.size()
		f_body.text = "%s\nPasse seu IP (o do Radmin) pros amigos e aperte ENTER quando todos chegarem." % ", ".join(lobby_names)
		_keys("host")
	elif net_mode == "client":
		l_round.text = "SALA DE ESPERA"
		if lobby_names.is_empty():
			f_head.text = "CONECTANDO..."
			f_body.text = "Se demorar, confira o IP e se o host abriu a sala."
		else:
			f_head.text = "PARTIDA EM ANDAMENTO. VOCE ENTRA NA PROXIMA." if lobby_playing else "CONECTADO. AGUARDANDO O HOST COMECAR."
			f_body.text = "Na sala (%d): %s\n\nLugares: %d (robos completam)" % [lobby_names.size(), ", ".join(lobby_names), lobby_seats]
		_keys("client")
	elif typing_ip:
		l_round.text = "CONECTAR NUMA SALA"
		f_head.text = "CONECTAR NUMA SALA"
		f_body.text = "Digite o IP do host (o do Radmin) e aperte ENTER."
		_keys("ip")
	else:
		l_round.text = "DANCA DAS CADEIRAS"
		sizes_root.visible = true
		modes_root.visible = true
		f_sizes.text = "VOLUNTARIOS"
		_keys("setup")
	for i in size_boxes.size():
		var on: bool = i == marked
		size_boxes[i].add_theme_stylebox_override("panel", UI.box(UI.WARN if on else Color(0, 0, 0, 0), UI.INK, 4 if on else 2, 3))


func _seats() -> int:
	var n: int = SIZES[size_i]
	return maxi(n, lobby.size())


# ---------------------------------------------------------------- partida

func _random_cfg(i: int) -> Dictionary:
	return {
		"skin": SKINS[randi() % SKINS.size()], "hair": HAIRS[randi() % HAIRS.size()], "wing": WINGS[i % WINGS.size()],
		"hair_style": STYLES[randi() % STYLES.size()], "number": "%04d" % (randi() % 10000),
		"mustache": randf() < 0.2, "glasses": randf() < 0.2, "detail": true,
	}


func _clear_match() -> void:
	for c in actors.get_children():
		c.queue_free()
	entrants.clear()
	chairs.clear()
	holes.clear()
	thrown.clear()
	fallen.clear()
	out_order.clear()
	peer_slot.clear()
	human_i = -1


func _my_id() -> int:
	return 1 if net_mode == "local" else multiplayer.get_unique_id()


# Host (ou jogo sozinho): monta a lista da partida. Gente primeiro, robos completam os lugares.
func _start_game() -> void:
	if net_mode == "client":
		return
	typing_ip = false
	var humans: Array = []
	if net_mode == "host":
		humans = lobby.duplicate()
	elif not bots_only:
		humans.append({"peer": 1, "name": str(HudScript.saved_name())})
	var n := maxi(SIZES[size_i], humans.size())
	var names := NAMES.duplicate()
	names.shuffle()
	roster = []
	for i in n:
		var cfg := _random_cfg(i)
		if i < humans.size():
			cfg["name"] = str(humans[i]["name"])
			roster.append({"name": cfg["name"], "peer": int(humans[i]["peer"]), "cfg": cfg})
		else:
			cfg["name"] = str(names[i % names.size()])
			roster.append({"name": cfg["name"], "peer": 0, "cfg": cfg})
		Roupas.veste(cfg, int(roster[i]["peer"]))
	_build_match(roster, {})
	if net_mode == "host":
		rpc("net_start", roster, {})
		_send_lobby()
	round_n = 0
	_next_round()


# Monta a sala, os bonecos e as cadeiras a partir da lista. Roda igual no host e no cliente
# (no cliente os bonecos sao marionetes). sync so vem pra quem entrou com a partida andando.
func _build_match(list: Array, sync: Dictionary) -> void:
	_clear_match()
	roster = list
	var n := list.size()
	if absf(_radius_for(n) - room_r) > 0.01:
		_build_room(_radius_for(n))
	var me := _my_id()
	var all: Array = []
	for i in n:
		var r: Dictionary = list[i]
		var cfg: Dictionary = r["cfg"]
		var peer := int(r["peer"])
		var p = SentScript.new()
		actors.add_child(p)
		p.setup(cfg)
		var a := TAU * float(i) / float(n)
		p.position = Vector3(cos(a), 0.0, sin(a)) * (room_r * 0.72) + Vector3.UP * 0.05
		p.facing = Vector3(-cos(a), 0.0, -sin(a))
		p.rotation.y = atan2(p.facing.x, p.facing.z)
		p.arena_r = room_r
		if net_mode == "client":
			p.make_puppet()
		all.append(p)
		var mine := peer == me and peer != 0 and not bots_only
		if mine:
			human_i = i
		if peer != 0:
			peer_slot[peer] = i
		entrants.append({"name": str(r["name"]), "cfg": cfg, "peer": peer, "human": mine, "alive": true, "p": p,
			"crowd": null, "slot": Vector3.ZERO, "ai": _new_ai(), "held": 0, "net_move": Vector2.ZERO, "net_held": 0,
			"throw_cd": 0.0})
	for p in all:
		p.others = all
	for i in n - 1:
		var a2 := TAU * float(i) / float(n - 1) + 0.4
		var rr := room_r * (0.18 if n <= 4 else (0.42 if i % 2 == 0 else 0.2))
		_add_chair(Vector2(cos(a2), sin(a2)) * rr, i)
	round_n = 0
	out_n = 0
	net_tick = 0
	_say("", "")
	UI.set_banner(end_banner, "", "")
	UI.set_stamp(stamp, "")
	setup_root.visible = false
	keys_mode = ""
	_hud_play(true)
	state = INTRO
	state_t = 0.0
	if not sync.is_empty():
		# entrou no meio: repete o que ja aconteceu
		var outs: Array = sync["outs"]
		for i in outs:
			_eliminate(int(i))
		_keep_chairs(sync["keep"])
		round_n = int(sync["round"])
		state = int(sync["state"])
		l_round.text = "PROPOSTA 0611  -  RODADA %d" % round_n
		if state == MUSIC:
			music.play()
	_update_list()


func _new_ai() -> Dictionary:
	return {"cool": randf_range(0.5, 1.5), "react": 0.0, "fav": -1, "fav_t": 0.0, "side": 0.0, "parry_in": -1.0,
		"jump_in": -1.0, "saw": "", "spin": 1.0 if randf() < 0.5 else -1.0}


func _add_chair(pos: Vector2, i: int) -> void:
	# a cadeira do modo corrida, reaproveitada: corpo rigido congelado e sem colisao
	var body := RigidBody3D.new()
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	body.freeze = true
	body.collision_layer = 0
	body.collision_mask = 0
	actors.add_child(body)
	Modelo.build_chair(body, CHAIR_COLS[i % CHAIR_COLS.size()])
	# luz de estado: lampada em cima do encosto e aro no chao
	var mat := _flat(C_LOCK)
	var bulb := SphereMesh.new()
	bulb.radius = 0.15
	bulb.height = 0.3
	bulb.radial_segments = 12
	bulb.rings = 6
	var bm := MeshInstance3D.new()
	bm.mesh = bulb
	bm.material_override = mat
	bm.position = Vector3(0.0, 1.88, 0.42)
	body.add_child(bm)
	Estilo.outline(bm, Estilo.W_ITEM)
	_ring(body, 0.6, 0.78, mat, 0.02)
	body.position = Vector3(pos.x, 0.0, pos.y)
	body.rotation.y = randf() * TAU
	var heading := randf() * TAU
	chairs.append({"id": i, "node": body, "pos": pos, "vel": Vector2.ZERO, "heading": heading, "turn": 0.0,
		"spin": randf_range(1.0, 2.2) * (1.0 if randf() < 0.5 else -1.0), "who": null, "mat": mat, "light": 0,
		"tpos": pos, "tyaw": body.rotation.y})


func _alive() -> Array:
	var out: Array = []
	for i in entrants.size():
		if entrants[i]["alive"]:
			out.append(i)
	return out


# ---- fases. So o host (ou o jogo sozinho) decide; _announce aplica aqui e avisa os clientes.

func _announce(s: int, info: Dictionary) -> void:
	_apply_phase(s, info)
	if net_mode == "host":
		rpc("net_phase", s, info)


func _next_round() -> void:
	var alive := _alive()
	if alive.size() <= 1:
		_announce(CHAMP, {"winner": alive[0] if alive.size() == 1 else -1})
		return
	# todo mundo levanta e sobra sempre uma cadeira a menos
	var ids: Array = []
	for c in chairs:
		if c["who"] != null:
			c["who"].stand()
			c["who"] = null
		ids.append(int(c["id"]))
	while ids.size() > alive.size() - 1:
		ids.remove_at(randi() % ids.size())
	chair_speed = minf(CHAIR_SPEED_MAX, CHAIR_SPEED + CHAIR_SPEED_UP * float(round_n))
	music_len = randf_range(MUSIC_MIN, MUSIC_MAX)
	for i in alive:
		var a: Dictionary = entrants[i]["ai"]
		a["react"] = randf_range(0.12, 0.6)
		a["fav"] = -1
	_announce(INTRO, {"round": round_n + 1, "keep": ids})


func _keep_chairs(keep: Array) -> void:
	var ids: Array = []
	for k in keep:
		ids.append(int(k))
	var kept: Array = []
	for c in chairs:
		if ids.has(int(c["id"])):
			kept.append(c)
		else:
			c["node"].queue_free()
	chairs = kept


func _eliminate(i: int) -> void:
	if i < 0 or i >= entrants.size():
		return
	var e = entrants[i]
	if not e["alive"]:
		return
	e["alive"] = false
	if e["p"] != null:
		# a lista `others` e a mesma pra todos: tira daqui e some pra todo mundo
		e["p"].others.erase(e["p"])
		e["p"].queue_free()
		e["p"] = null
	out_order.append(i)
	_to_gallery(i)


# O efeito de cada fase na tela e no som. Igual no host e no cliente.
func _apply_phase(s: int, info: Dictionary) -> void:
	state = s
	state_t = 0.0
	match s:
		INTRO:
			for h in holes:
				if is_instance_valid(h):
					h.queue_free()
			holes.clear()
			fallen.clear()
			round_n = int(info["round"])
			_keep_chairs(info["keep"])
			var alive_n := _alive().size()
			l_round.text = "PROPOSTA 0611  -  RODADA %d" % round_n
			_say("RODADA %d" % round_n if alive_n > 2 else "RODADA FINAL", "%d voluntarios, %d cadeira%s." % [alive_n, chairs.size(), "" if chairs.size() == 1 else "s"])
			_update_list()
		MUSIC:
			_say("", "")
			music.pitch_scale = 1.0
			music.play()
		STOP:
			stop_left = STOP_TIME
			last_beep = int(STOP_TIME) + 1
			music.stop()
			_play("freio", 1.0, -6.0)
			_say("SENTE-SE!", "A musica parou. Cadeiras de luz verde estao livres.", UI.GREEN.darkened(0.25))
		DROP:
			_play("estouro")
			_say("ALCAPAO ABERTO", "", UI.RED)
			var spots: Array = info["holes"]
			for at in spots:
				_open_hole(at)
			if spots.size() > 0:
				_play("grito", randf_range(0.85, 1.2))
		RESULT:
			music.stop()
			if info.get("void", false):
				round_n -= 1
				_say("ENSAIO ANULADO", "Nenhum voluntario sentou. A rodada sera repetida.", UI.RED)
				return
			var names: Array = []
			var outs: Array = info["out"]
			for i in outs:
				names.append(str(entrants[int(i)]["name"]).to_upper())
				_eliminate(int(i))
			var head := "%s DESLIGADO%s" % [", ".join(names), "" if names.size() == 1 else "S"]
			var foot := "Quadro reduzido. Agradecemos a colaboracao."
			if names.size() > 1 or head.length() > 24:
				head = "%d DESLIGADO%s" % [names.size(), "" if names.size() == 1 else "S"]
				foot = "%s. %s" % [", ".join(names), foot]
			_say(head, foot, UI.RED)
			_update_list()
		CHAMP:
			_champion(int(info["winner"]))


func _begin_music() -> void:
	_announce(MUSIC, {})


func _begin_stop() -> void:
	_announce(STOP, {})


func _begin_drop() -> void:
	var seated := 0
	for i in _alive():
		if entrants[i]["p"].state == "sentado":
			seated += 1
	if seated == 0:
		# ninguem sentou: nao da pra desligar a sala inteira, repete o ensaio
		_announce(RESULT, {"void": true})
		return
	var spots: Array = []
	for i in _alive():
		var p = entrants[i]["p"]
		if p.state == "sentado":
			# quem ja sentou fica: o cinto fecha na marra
			p.belt = 1.0
			p.belted = true
			continue
		fallen.append(i)
		spots.append(p.global_position)
		p.drop()
	_announce(DROP, {"holes": spots})


func _open_hole(at: Vector3) -> void:
	var h := Node3D.new()
	h.position = Vector3(at.x, 0.0, at.z)
	h.scale = Vector3(0.05, 1.0, 0.05)
	actors.add_child(h)
	var rim := _cyl(h, 0.92, 0.92, 0.01, Color(0.95, 0.76, 0.11), Vector3(0.0, 0.016, 0.0), 0.0, false)
	rim.material_override = _flat(Color(0.95, 0.76, 0.11))
	var pit := _cyl(h, 0.8, 0.8, 0.01, Color(0, 0, 0), Vector3(0.0, 0.022, 0.0), 0.0, false)
	pit.material_override = _flat(Color(0.02, 0.02, 0.03))
	holes.append(h)


func _end_drop() -> void:
	_announce(RESULT, {"out": fallen.duplicate()})


# O desligado reaparece na plateia, em cima da divisoria do fundo.
func _to_gallery(i: int) -> void:
	var e = entrants[i]
	var total := maxi(1, entrants.size() - 1)
	# a plateia enche do meio pras pontas, alternando os lados
	var side := 1.0 if out_n % 2 == 0 else -1.0
	var a := deg_to_rad(270.0 + side * (float(out_n >> 1) + 0.5) * 116.0 / float(total))
	out_n += 1
	var slot := Vector3(cos(a) * (room_r + 0.55), 2.2, sin(a) * (room_r + 0.55))
	var cfg: Dictionary = e["cfg"].duplicate()
	cfg["detail"] = false
	var m = VolScript.new()
	actors.add_child(m)
	m.build(cfg)
	m.position = slot
	m.rotation.y = atan2(-slot.x, -slot.z)
	e["crowd"] = m
	e["slot"] = slot


func _champion(i: int) -> void:
	state = CHAMP
	state_t = 0.0
	Engine.time_scale = 1.0
	music.stop()
	_hud_play(false)
	reticle.visible = false
	l_round.text = "PROPOSTA 0611  -  RESULTADO"
	stamp_text = "APROVADO PARA USO NA POPULACAO"
	UI.set_stamp(stamp, stamp_text)
	_say("", "")
	var who := "Ninguem"
	if i >= 0 and i < entrants.size():
		who = str(entrants[i]["name"])
	champ_text = "%s manteve o assento. Pena reduzida em 1 dia.\nOs demais %d voluntarios foram desligados sem custo rescisorio." % [who, entrants.size() - 1]
	UI.set_banner(end_banner, "", champ_text)
	_keys("fim_host" if net_mode == "host" else ("fim_client" if net_mode == "client" else "fim_local"))


# Quadro de pessoal: quem e gente, quem e robo, quem e voce e quem ja foi desligado (x).
# Nome repetido ganha o numero do macacao do lado.
func _update_list() -> void:
	var seen := {}
	for e in entrants:
		seen[e["name"]] = int(seen.get(e["name"], 0)) + 1
	var s := ""
	var alive_n := 0
	for e in entrants:
		var nm := str(e["name"])
		if int(seen[e["name"]]) > 1:
			nm += " #%s" % str(e["cfg"].get("number", "?"))
		var tag := ""
		if e["human"]:
			tag = " (voce)"
		elif int(e["peer"]) == 0:
			tag = " (robo)"
		if e["alive"]:
			alive_n += 1
		s += "%s%s%s\n" % ["    " if e["alive"] else "x  ", nm, tag]
	var title: Label = sheet["title"]
	title.text = "QUADRO DE PESSOAL  %d/%d" % [alive_n, entrants.size()]
	UI.set_sheet(sheet, s)


# ---------------------------------------------------------------- comandos

# O que esta apertado agora: [direcao, bits] (2 sentar, 4 rasteira, 8 pulo). Soco e parry nao existem neste jogo.
# E isso que o cliente manda pro host; quem transforma "apertado" em "acabou de apertar" e o host.
func _read_keys() -> Array:
	if test_keys != null:
		return test_keys
	if typing_ip:
		return [Vector2.ZERO, 0]
	var mv := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		mv.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		mv.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		mv.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		mv.y += 1.0
	var bits := 0
	if Input.is_physical_key_pressed(KEY_E):
		bits |= 2
	if Input.is_physical_key_pressed(KEY_SHIFT) or Input.is_physical_key_pressed(KEY_L):
		bits |= 4
	if Input.is_physical_key_pressed(KEY_SPACE):
		bits |= 8
	return [mv, bits]


# Comando do voluntario i neste passo: robo, teclado daqui ou o que o cliente mandou.
func _entrant_cmd(i: int, delta: float) -> Dictionary:
	var e = entrants[i]
	var peer := int(e["peer"])
	if peer == 0 or (peer == 1 and bots_only):
		e["sit"] = true      # robo senta sozinho ao encostar
		var bc := _bot_cmd(i, delta)
		# neste jogo so existe rasteira: o que o robo faria no soco vira rasteira
		if bc["punch"]:
			bc["sweep"] = true
		bc["punch"] = false
		bc["parry"] = false
		return bc
	var mv: Vector2 = e["net_move"]
	var bits := int(e["net_held"])
	if peer == _my_id():
		var k := _read_keys()
		mv = k[0]
		bits = int(k[1])
	var was := int(e["held"])
	e["held"] = bits
	var fresh := bits & ~was
	e["sit"] = (bits & 2) != 0
	return {"move": mv, "punch": false, "parry": false, "sweep": (fresh & 4) != 0, "jump": (bits & 8) != 0}


func _flat_pos(n: Node3D) -> Vector2:
	return Vector2(n.global_position.x, n.global_position.z)


# Robo. Com musica: ronda uma cadeira de perto (sem encostar) e as vezes bate em quem passa.
# Sem musica: corre pra cadeira livre mais proxima; se nao sobrou nenhuma, vai arrancar
# alguem que ainda esta com o cinto aberto.
func _bot_cmd(i: int, delta: float) -> Dictionary:
	var out := {"move": Vector2.ZERO, "punch": false, "parry": false, "sweep": false, "jump": false}
	var p = entrants[i]["p"]
	var a: Dictionary = entrants[i]["ai"]
	if not p.on_foot():
		return out
	a["cool"] = float(a["cool"]) - delta
	var me := _flat_pos(p)
	# quem esta a pe mais perto
	var near = null
	var near_d := 99.0
	for j in entrants.size():
		if j == i or not entrants[j]["alive"]:
			continue
		var o = entrants[j]["p"]
		if not o.on_foot():
			continue
		var d := me.distance_to(_flat_pos(o))
		if d < near_d:
			near_d = d
			near = o
	# reflexo: as vezes apara soco e pula rasteira
	var near_state: String = near.state if near != null else ""
	if near_state != a["saw"]:
		a["saw"] = near_state
		if near_state == "soco" and near_d < 2.0 and randf() < 0.3:
			a["parry_in"] = 0.1
		if near_state == "rasteira" and near_d < 3.5 and randf() < 0.3:
			a["jump_in"] = 0.08
	if float(a["parry_in"]) >= 0.0:
		a["parry_in"] = float(a["parry_in"]) - delta
		if float(a["parry_in"]) < 0.0:
			out["parry"] = true
	if float(a["jump_in"]) >= 0.0:
		a["jump_in"] = float(a["jump_in"]) - delta
		if float(a["jump_in"]) < 0.0:
			out["jump"] = true

	var hunting := state == STOP
	if hunting:
		a["react"] = float(a["react"]) - delta
		if float(a["react"]) > 0.0:
			hunting = false
	if not hunting:
		if state == DROP or state == RESULT or chairs.is_empty():
			return out
		a["fav_t"] = float(a["fav_t"]) - delta
		var fav: int = a["fav"]
		if fav < 0 or fav >= chairs.size() or float(a["fav_t"]) <= 0.0:
			fav = randi() % chairs.size()
			a["fav"] = fav
			a["fav_t"] = randf_range(2.5, 5.0)
			a["side"] = randf() * TAU
		var side: float = a["side"]
		var cpos: Vector2 = chairs[fav]["pos"]
		var goal := cpos + Vector2.from_angle(side) * 1.9
		if goal.length() > room_r - 1.0:
			goal = goal.normalized() * (room_r - 1.0)
		var mv := goal - me
		mv = mv.normalized() if mv.length() > 0.6 else Vector2.ZERO
		for c in chairs:
			var away: Vector2 = me - c["pos"]
			var l := away.length()
			if l < 1.7 and l > 0.01:
				mv += away / l * (1.7 - l) * 3.0
		out["move"] = mv.limit_length(1.0)
		if float(a["cool"]) <= 0.0:
			a["cool"] = randf_range(0.9, 2.4)
			var roll := randf()
			if near != null and near_d < 1.35 and roll < 0.4:
				out["punch"] = true
			elif near != null and near_d < 2.8 and roll > 0.88:
				out["move"] = (_flat_pos(near) - me).normalized()
				out["sweep"] = true
		return out

	# a musica parou
	var best = null
	var best_d := 99.0
	for c in chairs:
		if c["who"] != null:
			continue
		var d2 := me.distance_to(c["pos"])
		if d2 < best_d:
			best_d = d2
			best = c
	if best != null:
		var to: Vector2 = best["pos"] - me
		out["move"] = to.normalized()
		if float(a["cool"]) <= 0.0:
			if best_d > 2.6 and p.sweep_cd <= 0.0 and randf() < 0.5:
				out["sweep"] = true      # rasteira serve de arrancada
				a["cool"] = 0.6
			elif near != null and near_d < 1.2 and best_d < 3.0 and randf() < 0.35:
				out["punch"] = true      # tira o concorrente do caminho
				a["cool"] = 0.7
			else:
				a["cool"] = 0.25
		return out
	# sem cadeira livre: procura alguem de cinto aberto
	var victim = null
	var victim_d := 99.0
	for j in entrants.size():
		if j == i or not entrants[j]["alive"]:
			continue
		var o2 = entrants[j]["p"]
		if o2.state != "sentado" or o2.belted:
			continue
		var d3 := me.distance_to(_flat_pos(o2))
		if d3 < victim_d:
			victim_d = d3
			victim = o2
	if victim != null:
		var to2 := _flat_pos(victim) - me
		out["move"] = to2.normalized() if victim_d > 0.9 else Vector2.ZERO
		if victim_d < 1.35 and float(a["cool"]) <= 0.0:
			out["punch"] = true
			a["cool"] = 0.3
		elif victim_d > 2.6 and victim_d < 4.5 and p.sweep_cd <= 0.0 and float(a["cool"]) <= 0.0:
			out["sweep"] = true
			a["cool"] = 0.5
		return out
	# todo mundo de cinto fechado: desespero, corre em circulo
	var spin: float = a["spin"]
	var tang := Vector2(-me.y, me.x).normalized() * spin
	out["move"] = (tang - me.normalized() * 0.3).normalized() if me.length() > 1.0 else Vector2(1.0, 0.0)
	return out


# ---------------------------------------------------------------- cadeiras

func _update_chairs(delta: float) -> void:
	var lim := room_r - 0.95
	var rolling := state == MUSIC
	for c in chairs:
		var node: Node3D = c["node"]
		var who = c["who"]
		# o ocupante foi arrancado (ou caiu): a cadeira volta a ficar livre
		if who != null and (not is_instance_valid(who) or who.seat != node):
			c["who"] = null
			who = null
		var vel: Vector2 = c["vel"]
		var pos: Vector2 = c["pos"]
		if rolling:
			var heading: float = c["heading"]
			var turn: float = c["turn"]
			turn = clampf(turn + randf_range(-4.0, 4.0) * delta, -1.4, 1.4)
			heading += turn * delta
			vel = vel.move_toward(Vector2.from_angle(heading) * chair_speed, 6.0 * delta)
			pos += vel * delta
			if pos.length() > lim:
				pos = pos.normalized() * lim
				heading = (-pos).angle() + randf_range(-0.9, 0.9)
				vel = Vector2.from_angle(heading) * chair_speed * 0.6
			c["heading"] = heading
			c["turn"] = turn
			var spin: float = c["spin"]
			node.rotation.y += spin * delta
		else:
			vel = vel.move_toward(Vector2.ZERO, 7.0 * delta)
			pos += vel * delta
			if pos.length() > lim:
				pos = pos.normalized() * lim
		c["vel"] = vel
		c["pos"] = pos
	# cadeira com cadeira: se afastam e trocam de rumo
	for i in chairs.size():
		for j in range(i + 1, chairs.size()):
			var pa: Vector2 = chairs[i]["pos"]
			var pb: Vector2 = chairs[j]["pos"]
			var d := pb - pa
			var l := d.length()
			if l >= CHAIR_R * 2.0:
				continue
			var n := d / l if l > 0.001 else Vector2(1.0, 0.0)
			var fix := (CHAIR_R * 2.0 - l) * 0.5
			var a_free: bool = chairs[i]["who"] == null
			var b_free: bool = chairs[j]["who"] == null
			if a_free:
				chairs[i]["pos"] = pa - n * fix
			if b_free:
				chairs[j]["pos"] = pb + n * fix
			if rolling:
				chairs[i]["heading"] = (-n).angle() + randf_range(-0.5, 0.5)
				chairs[j]["heading"] = n.angle() + randf_range(-0.5, 0.5)
	for c in chairs:
		var node2: Node3D = c["node"]
		var p2: Vector2 = c["pos"]
		node2.position = Vector3(p2.x, 0.0, p2.y)
		var who2 = c["who"]
		if state == CHAMP and who2 != null:
			# o vencedor vira de frente pra camera
			node2.rotation.y = lerp_angle(node2.rotation.y, PI, clampf(delta * 3.0, 0.0, 1.0))
		if who2 != null:
			c["light"] = 3 if who2.belted else 2
		else:
			c["light"] = 1 if state == STOP else 0
	_paint_chairs()


# Luz de cada cadeira: 0 travada (vermelha), 1 livre (verde), 2 cinto aberto (amarela piscando), 3 segura (azul).
func _paint_chairs() -> void:
	var blink := fmod(clock, 0.5) < 0.3
	for c in chairs:
		var mat: StandardMaterial3D = c["mat"]
		match int(c["light"]):
			0:
				mat.albedo_color = C_LOCK
			1:
				mat.albedo_color = C_FREE
			2:
				mat.albedo_color = C_BUSY if blink else C_BUSY.darkened(0.45)
			_:
				mat.albedo_color = C_SAFE


# Cadeira e voluntario: choque nas travadas, sentar nas livres, e ninguem atravessa cadeira.
func _chairs_vs_players() -> void:
	for c in chairs:
		var cpos: Vector2 = c["pos"]
		var node: Node3D = c["node"]
		var sitter = null
		var sit_d := SIT_DIST
		for i in entrants.size():
			if not entrants[i]["alive"]:
				continue
			var p = entrants[i]["p"]
			if not p.on_foot():
				continue
			var d := _flat_pos(p) - cpos
			var l := d.length()
			var n := d / l if l > 0.01 else Vector2(1.0, 0.0)
			if state == STOP and c["who"] == null:
				if l < sit_d and p.can_sit() and entrants[i].get("sit", true):
					sit_d = l
					sitter = p
				continue
			if l < ZAP_DIST and p.position.y < 1.0:
				if c["who"] == null and state == MUSIC and (p.state == "livre" or p.state == "soco" or p.state == "parry" or p.state == "rasteira" or p.state == "levanta"):
					# cadeira travada: joga longe
					p.stun(0.5, Vector3(n.x, 0.0, n.y) * 6.0 + Vector3.UP * 3.0)
					_sfx("zap", randf_range(0.9, 1.2), -8.0)
				else:
					p.position.x = cpos.x + n.x * ZAP_DIST
					p.position.z = cpos.y + n.y * ZAP_DIST
		if sitter != null:
			sitter.sit(node)
			c["who"] = sitter
			c["vel"] = Vector2.ZERO


# ---------------------------------------------------------------- objetos da plateia

# Host (ou jogo sozinho): o desligado i joga um objeto em `to`, se o tempo de espera dele ja passou.
func _host_throw(i: int, to: Vector3) -> void:
	if i < 0 or i >= entrants.size() or (state != MUSIC and state != STOP):
		return
	var e = entrants[i]
	if e["alive"] or e["crowd"] == null or float(e["throw_cd"]) > 0.0:
		return
	e["throw_cd"] = THROW_CD
	var flat := Vector2(to.x, to.z)
	if flat.length() > room_r - 0.5:
		flat = flat.normalized() * (room_r - 0.5)
	var from: Vector3 = e["slot"] + Vector3.UP * 1.9
	var kind := randi() % 4
	var at := Vector3(flat.x, 0.0, flat.y)
	_throw(from, at, kind)
	if net_mode == "host":
		rpc("net_throw", from, at, kind)


func _throw(from: Vector3, to: Vector3, kind: int) -> void:
	var mesh: Mesh
	var col := Color(0.95, 0.95, 0.93)
	if kind == 0:      # caneca
		var c := CylinderMesh.new()
		c.top_radius = 0.16
		c.bottom_radius = 0.13
		c.height = 0.3
		mesh = c
	elif kind == 1:    # grampeador
		var b := BoxMesh.new()
		b.size = Vector3(0.45, 0.16, 0.14)
		mesh = b
		col = Color(0.2, 0.22, 0.27)
	elif kind == 2:    # cone
		var c2 := CylinderMesh.new()
		c2.top_radius = 0.03
		c2.bottom_radius = 0.22
		c2.height = 0.5
		mesh = c2
		col = Color(0.95, 0.4, 0.11)
	else:              # teclado
		var b2 := BoxMesh.new()
		b2.size = Vector3(0.7, 0.06, 0.26)
		mesh = b2
		col = Color(0.55, 0.57, 0.62)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Estilo.toon(col, false)
	Estilo.outline(mi, Estilo.W_ITEM)
	mi.position = from
	actors.add_child(mi)
	thrown.append({"node": mi, "from": from, "to": to, "t": 0.0, "dur": 0.9, "landed": false})
	_play("tchau", randf_range(0.9, 1.2), -14.0)


func _update_thrown(delta: float) -> void:
	var keep: Array = []
	for t in thrown:
		var node: MeshInstance3D = t["node"]
		if not is_instance_valid(node):
			continue
		t["t"] = float(t["t"]) + delta
		var k := float(t["t"]) / float(t["dur"])
		if k < 1.0:
			var from: Vector3 = t["from"]
			var to: Vector3 = t["to"]
			node.position = from.lerp(to, k) + Vector3.UP * sin(k * PI) * 3.5
			node.rotation += Vector3(7.0, 3.0, 5.0) * delta
			keep.append(t)
			continue
		if not t["landed"]:
			t["landed"] = true
			var at: Vector3 = t["to"]
			node.position = at + Vector3.UP * 0.1
			if net_mode != "client" and (state == MUSIC or state == STOP):
				for i in entrants.size():
					if not entrants[i]["alive"]:
						continue
					var p = entrants[i]["p"]
					if not p.hittable() or p.immune > 0.0:
						continue
					var d: Vector3 = p.global_position - at
					d.y = 0.0
					if d.length() < 1.2:
						var away := d.normalized() if d.length() > 0.05 else Vector3(1.0, 0.0, 0.0)
						if p.state == "sentado":
							p.dump(away * 4.5 + Vector3.UP * 3.0)
						else:
							p.stun(0.35, away * 4.0 + Vector3.UP * 2.0)
						_sfx("bonk", randf_range(0.9, 1.15))
		if float(t["t"]) > float(t["dur"]) + 3.0:
			node.queue_free()
		else:
			keep.append(t)
	thrown = keep


func _bot_throws(delta: float) -> void:
	bot_throw -= delta
	if bot_throw > 0.0:
		return
	bot_throw = randf_range(1.6, 3.2)
	var outs: Array = []
	var targets: Array = []
	for i in entrants.size():
		var e = entrants[i]
		if not e["alive"]:
			if int(e["peer"]) == 0 and e["crowd"] != null:
				outs.append(i)
		elif e["p"].on_foot() or not e["p"].belted:
			targets.append(i)
	if outs.is_empty() or targets.is_empty():
		return
	var who: int = outs[randi() % outs.size()]
	var tgt: int = targets[randi() % targets.size()]
	var jit := Vector3(randf_range(-1.6, 1.6), 0.0, randf_range(-1.6, 1.6))
	var to: Vector3 = entrants[tgt]["p"].global_position + jit
	entrants[who]["throw_cd"] = 0.0
	_host_throw(who, to)


func _mouse_on_floor() -> Vector3:
	var mp := get_viewport().get_mouse_position()
	var o := cam.project_ray_origin(mp)
	var d := cam.project_ray_normal(mp)
	if absf(d.y) < 0.001:
		return Vector3.ZERO
	var p := o + d * (-o.y / d.y)
	var flat := Vector2(p.x, p.z)
	if flat.length() > room_r - 0.5:
		flat = flat.normalized() * (room_r - 0.5)
	return Vector3(flat.x, 0.0, flat.y)


func _human_out() -> bool:
	return human_i >= 0 and human_i < entrants.size() and not entrants[human_i]["alive"]


# ---------------------------------------------------------------- laco

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.physical_keycode
		if key == KEY_ESCAPE:
			Engine.time_scale = 1.0
			if typing_ip:
				typing_ip = false
				ip_box.release_focus()
				_setup_text()
			elif net_mode != "local":
				_leave_net("Sala fechada." if net_mode == "host" else "Voce saiu da sala.")
			else:
				get_tree().change_scene_to_file("res://main.tscn")
			return
		if state == SETUP and net_mode != "client" and not typing_ip:
			if key >= KEY_1 and key <= KEY_4:
				size_i = key - KEY_1
				if net_mode == "host":
					_send_lobby()
				else:
					_show_setup()
			elif key == KEY_ENTER or key == KEY_KP_ENTER:
				_start_game()
			elif key == KEY_H and net_mode == "local":
				_host()
			elif key == KEY_C and net_mode == "local":
				typing_ip = true
				status = ""
				ip_box.text = str(HudScript.load_config().get("last_ip", ""))
				_setup_text()
				ip_box.grab_focus()
				ip_box.caret_column = ip_box.text.length()
				get_viewport().set_input_as_handled()
		elif state == CHAMP and key == KEY_R and net_mode != "client":
			_back_to_lobby()
		elif key == KEY_F and state != CHAMP and net_mode == "local" and _human_out():
			Engine.time_scale = 1.0 if Engine.time_scale > 1.0 else 3.0
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if (state == MUSIC or state == STOP) and _human_out() and throw_cd <= 0.0:
			throw_cd = THROW_CD
			if net_mode == "client":
				rpc_id(1, "net_throw_req", _mouse_on_floor())
			else:
				_host_throw(human_i, _mouse_on_floor())


func _physics_process(delta: float) -> void:
	_net_pump()
	state_t += delta
	clock += delta
	throw_cd = maxf(0.0, throw_cd - delta)
	if state == SETUP:
		return
	_update_thrown(delta)
	if state == DROP:
		for h in holes:
			h.scale = h.scale.lerp(Vector3.ONE, clampf(delta * 16.0, 0.0, 1.0))
	if net_mode == "client":
		_client_tick(delta)
		_update_hud()
		return
	match state:
		INTRO:
			if state_t > INTRO_TIME:
				_begin_music()
		MUSIC:
			_bot_throws(delta)
			if state_t > music_len:
				_begin_stop()
		STOP:
			_bot_throws(delta)
			stop_left = maxf(0.0, STOP_TIME - state_t)
			_stop_beeps()
			if stop_left <= 0.0:
				_begin_drop()
		DROP:
			if state_t > DROP_TIME:
				_end_drop()
		RESULT:
			if state_t > RESULT_TIME:
				_say("", "")
				_next_round()
	if state == SETUP:
		return
	_update_chairs(delta)
	if state == MUSIC or state == STOP or state == INTRO:
		_chairs_vs_players()
	for i in entrants.size():
		var e = entrants[i]
		e["throw_cd"] = maxf(0.0, float(e["throw_cd"]) - delta)
		if e["alive"]:
			var p = e["p"]
			p.cmd = _entrant_cmd(i, delta)
			p.step(delta)
			for ev in p.events:
				_on_event(str(ev))
			p.events.clear()
	_animate_crowd(delta)
	if net_mode == "host":
		_host_send()
	_update_hud()


func _stop_beeps() -> void:
	var sec := int(ceil(stop_left))
	if sec < last_beep and sec <= 3 and sec > 0:
		_play("bipe", 1.0, -8.0)
	last_beep = sec


func _animate_crowd(delta: float) -> void:
	for e in entrants:
		if not e["alive"] and e["crowd"] != null:
			e["crowd"].animate(delta, "triste" if state == CHAMP else ("torcida" if state == STOP or state == DROP else "parado"))


# ---------------------------------------------------------------- rede: sala

func _host() -> void:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		status = "Nao deu pra abrir a porta %d (erro %d). Outro jogo aberto?" % [port, err]
		_setup_text()
		return
	multiplayer.multiplayer_peer = peer
	net_mode = "host"
	status = ""
	lobby = []
	if not bots_only:
		lobby.append({"peer": 1, "name": str(HudScript.saved_name())})
	_send_lobby()


func _on_ip_key(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		typing_ip = false
		ip_box.release_focus()
		ip_box.accept_event()
		_setup_text()


func _on_ip_submitted(text: String) -> void:
	typing_ip = false
	ip_box.release_focus()
	_join(text)


func _join(address: String) -> void:
	var ip := address.strip_edges()
	if ip == "":
		ip = "127.0.0.1"
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		status = "Endereco invalido: %s" % ip
		_setup_text()
		return
	multiplayer.multiplayer_peer = peer
	net_mode = "client"
	lobby_names = []
	status = "Conectando em %s..." % ip
	if test_keys == null:
		HudScript.save_config_value("last_ip", ip)
	_setup_text()


func _leave_net(msg: String) -> void:
	multiplayer.multiplayer_peer = null
	net_mode = "local"
	lobby = []
	lobby_names = []
	lobby_playing = false
	lag_q.clear()
	sfx_out = PackedByteArray()
	status = msg
	typing_ip = false
	_show_setup()


func _on_connected() -> void:
	status = ""
	rpc_id(1, "net_hello", str(HudScript.saved_name()), net_version_n)
	rpc_id(1, "net_roupa", Roupas.carrega())
	_setup_text()


func _on_connection_failed() -> void:
	_leave_net("Nao consegui conectar. Confere o IP e se o host abriu a sala.")


func _on_server_lost() -> void:
	_leave_net("O host fechou a sala.")


func _on_peer_connected(_id: int) -> void:
	pass       # o cliente se apresenta com net_hello; so entra na sala depois disso


func _on_peer_disconnected(id: int) -> void:
	if net_mode != "host":
		return
	for i in lobby.size():
		if int(lobby[i]["peer"]) == id:
			lobby.remove_at(i)
			break
	# no meio da partida um robo assume o boneco de quem caiu
	if peer_slot.has(id):
		var k: int = peer_slot[id]
		peer_slot.erase(id)
		if k < entrants.size():
			entrants[k]["peer"] = 0
			entrants[k]["ai"] = _new_ai()
			_update_list()
		if k < roster.size():
			roster[k]["peer"] = 0
	_send_lobby()


func _send_lobby() -> void:
	lobby_names = []
	for l in lobby:
		lobby_names.append(str(l["name"]))
	lobby_seats = _seats()
	lobby_playing = state != SETUP
	if net_mode == "host":
		for l in lobby:
			if int(l["peer"]) != 1:
				rpc_id(int(l["peer"]), "net_lobby", lobby_names, lobby_seats, lobby_playing)
	_setup_text()


func _back_to_lobby() -> void:
	if net_mode == "host":
		rpc("net_to_lobby")
	_show_setup()
	if net_mode == "host":
		_send_lobby()


# Teste de atraso: tudo que chega pela rede passa por aqui e espera debug_lag segundos.
func _lagged(fn: Callable) -> void:
	if debug_lag <= 0.0:
		fn.call()
	else:
		lag_q.append([Time.get_ticks_msec() + int(debug_lag * 1000.0), fn])


func _net_pump() -> void:
	if lag_q.is_empty():
		return
	var now := Time.get_ticks_msec()
	while lag_q.size() > 0 and int(lag_q[0][0]) <= now:
		var item: Array = lag_q.pop_front()
		var fn: Callable = item[1]
		fn.call()


@rpc("any_peer", "call_remote", "reliable")
func net_hello(player_name: String, version: int) -> void:
	if net_mode != "host":
		return
	var id := multiplayer.get_remote_sender_id()
	if version != net_version_n:
		rpc_id(id, "net_refuse", "Versao diferente da do host (host %d, voce %d). Atualize o jogo dos dois lados." % [net_version_n, version])
		return
	for l in lobby:
		if int(l["peer"]) == id:
			return
	lobby.append({"peer": id, "name": str(HudScript.clean_name(player_name))})
	_send_lobby()
	if state != SETUP and state != CHAMP:
		# partida andando: ele assiste e entra na proxima
		var keep: Array = []
		for c in chairs:
			keep.append(int(c["id"]))
		rpc_id(id, "net_start", roster, {"outs": out_order, "keep": keep, "round": round_n, "state": state})


# Roupa escolhida pelo cliente (guarda-roupa). Vem logo depois do net_hello; o host limpa o texto
# antes de guardar (roupas.gd) e usa na hora de montar a lista.
@rpc("any_peer", "call_remote", "reliable")
func net_roupa(code: String) -> void:
	if net_mode == "host":
		Roupas.recebe(multiplayer.get_remote_sender_id(), code)


@rpc("authority", "call_remote", "reliable")
func net_refuse(msg: String) -> void:
	if net_mode == "client":
		_leave_net(msg)


@rpc("authority", "call_remote", "reliable")
func net_lobby(names: Array, seats: int, playing: bool) -> void:
	if net_mode != "client":
		return
	lobby_names = names
	lobby_seats = seats
	lobby_playing = playing
	_setup_text()


@rpc("authority", "call_remote", "reliable")
func net_to_lobby() -> void:
	if net_mode == "client":
		_lagged(_show_setup)


# ---------------------------------------------------------------- rede: partida

@rpc("authority", "call_remote", "reliable")
func net_start(list: Array, sync: Dictionary) -> void:
	if net_mode == "client":
		_lagged(_build_match.bind(list, sync))


@rpc("authority", "call_remote", "reliable")
func net_phase(s: int, info: Dictionary) -> void:
	if net_mode == "client":
		_lagged(_client_phase.bind(s, info))


func _client_phase(s: int, info: Dictionary) -> void:
	if entrants.is_empty():
		return      # ainda na sala de espera (entrou com o carimbo na tela)
	_apply_phase(s, info)


@rpc("authority", "call_remote", "reliable")
func net_throw(from: Vector3, to: Vector3, kind: int) -> void:
	if net_mode == "client":
		_lagged(_client_throw.bind(from, to, kind))


func _client_throw(from: Vector3, to: Vector3, kind: int) -> void:
	if state != SETUP:
		_throw(from, to, kind)


@rpc("authority", "call_remote", "reliable")
func net_sfx(data: PackedByteArray) -> void:
	if net_mode == "client":
		_lagged(_client_sfx.bind(data))


func _client_sfx(data: PackedByteArray) -> void:
	if state == SETUP:
		return
	var k := 0
	while k + 1 < data.size():
		if data[k] < SOUNDS.size():
			_play(SOUNDS[data[k]], randf_range(0.9, 1.2), -float(data[k + 1]))
		k += 2


# O cliente manda o que esta apertado; o host guarda e usa no proximo passo.
@rpc("any_peer", "call_remote", "unreliable_ordered")
func net_cmd(mv: Vector2, bits: int) -> void:
	if net_mode != "host":
		return
	_lagged(_host_cmd.bind(multiplayer.get_remote_sender_id(), mv, bits))


func _host_cmd(id: int, mv: Vector2, bits: int) -> void:
	if not peer_slot.has(id):
		return
	var k: int = peer_slot[id]
	if k < entrants.size():
		entrants[k]["net_move"] = mv.limit_length(1.0)
		entrants[k]["net_held"] = bits & 15


@rpc("any_peer", "call_remote", "reliable")
func net_throw_req(to: Vector3) -> void:
	if net_mode != "host":
		return
	_lagged(_host_throw_req.bind(multiplayer.get_remote_sender_id(), to))


func _host_throw_req(id: int, to: Vector3) -> void:
	if peer_slot.has(id):
		_host_throw(int(peer_slot[id]), to)


func _host_send() -> void:
	if sfx_out.size() > 0:
		rpc("net_sfx", sfx_out)
		sfx_out = PackedByteArray()
	net_tick += 1
	if net_tick % SNAP_EVERY == 0:
		var data := _encode()
		snap_bytes = data.size()
		rpc("net_snap", data)


# Retrato do estado. 8 bytes de cabecalho + 10 por voluntario + 6 por cadeira.
# Posicao em centimetros (s16), angulo em 1/256 de volta, tempos e cinto em 1 byte.
func _encode() -> PackedByteArray:
	var n := entrants.size()
	var m := chairs.size()
	var b := PackedByteArray()
	b.resize(8 + n * 10 + m * 6)
	snap_seq = (snap_seq + 1) & 0xFFFF
	b[0] = state
	b[1] = clampi(round_n, 0, 255)
	b[2] = n
	b[3] = m
	b.encode_u16(4, int(clampf(stop_left, 0.0, 600.0) * 100.0))
	b.encode_u16(6, snap_seq)
	var o := 8
	for e in entrants:
		var p = e["p"]
		if e["alive"] and p != null:
			var f := 0x80 | maxi(0, STATES.find(p.state))
			if p.belted:
				f |= 0x40
			if p.is_on_floor():
				f |= 0x20
			if p.out:
				f |= 0x10
			b[o] = f
			b.encode_s16(o + 1, clampi(roundi(p.position.x * 100.0), -32000, 32000))
			b.encode_s16(o + 3, clampi(roundi(p.position.y * 100.0), -32000, 32000))
			b.encode_s16(o + 5, clampi(roundi(p.position.z * 100.0), -32000, 32000))
			b[o + 7] = roundi(wrapf(p.rotation.y, 0.0, TAU) / TAU * 256.0) & 255
			b[o + 8] = clampi(int(p.st * 50.0), 0, 255)
			b[o + 9] = clampi(roundi(p.belt * 255.0), 0, 255)
		o += 10
	for c in chairs:
		var node: Node3D = c["node"]
		var cp: Vector2 = c["pos"]
		b.encode_s16(o, clampi(roundi(cp.x * 100.0), -32000, 32000))
		b.encode_s16(o + 2, clampi(roundi(cp.y * 100.0), -32000, 32000))
		b[o + 4] = roundi(wrapf(node.rotation.y, 0.0, TAU) / TAU * 256.0) & 255
		b[o + 5] = int(c["light"])
		o += 6
	return b


@rpc("authority", "call_remote", "unreliable_ordered")
func net_snap(data: PackedByteArray) -> void:
	if net_mode == "client":
		_lagged(_client_snap.bind(data))


func _client_snap(b: PackedByteArray) -> void:
	if state == SETUP or b.size() < 8:
		return
	var n := int(b[2])
	var m := int(b[3])
	if n != entrants.size() or b.size() != 8 + n * 10 + m * 6:
		return
	snap_bytes = b.size()
	snap_count += 1
	stop_left = float(b.decode_u16(4)) / 100.0
	var dt := clampf(clock - last_snap_clock, 0.01, 0.2)
	last_snap_clock = clock
	var o := 8
	for e in entrants:
		var p = e["p"]
		var f := int(b[o])
		if e["alive"] and p != null and (f & 0x80) != 0:
			var pos := Vector3(float(b.decode_s16(o + 1)), float(b.decode_s16(o + 3)), float(b.decode_s16(o + 5))) * 0.01
			p.net_apply(STATES[mini(f & 15, STATES.size() - 1)], pos, float(b[o + 7]) / 256.0 * TAU, float(b[o + 8]) / 50.0,
				float(b[o + 9]) / 255.0, (f & 0x40) != 0, (f & 0x20) != 0, (f & 0x10) != 0, dt)
		o += 10
	if m != chairs.size():
		return      # o aviso da rodada (quais cadeiras ficam) ainda nao chegou
	for c in chairs:
		c["tpos"] = Vector2(float(b.decode_s16(o)), float(b.decode_s16(o + 2))) * 0.01
		c["tyaw"] = float(b[o + 4]) / 256.0 * TAU
		c["light"] = int(b[o + 5])
		o += 6


# Cliente: nao simula nada. Puxa cadeiras e bonecos pro ultimo retrato e manda o teclado.
func _client_tick(delta: float) -> void:
	if state == STOP:
		_stop_beeps()
	var k := 1.0 - exp(-delta * 18.0)
	for c in chairs:
		var node: Node3D = c["node"]
		var cp: Vector2 = c["pos"]
		var tp: Vector2 = c["tpos"]
		cp = tp if cp.distance_to(tp) > 3.0 else cp.lerp(tp, k)
		c["pos"] = cp
		node.position = Vector3(cp.x, 0.0, cp.y)
		var ty: float = c["tyaw"]
		node.rotation.y = lerp_angle(node.rotation.y, ty, k)
	_paint_chairs()
	for e in entrants:
		if e["alive"] and e["p"] != null:
			e["p"].puppet_step(delta)
	_animate_crowd(delta)
	if human_i >= 0 and entrants[human_i]["alive"] and state != CHAMP:
		var keys := _read_keys()
		rpc_id(1, "net_cmd", keys[0], int(keys[1]))


func _on_event(ev: String) -> void:
	match ev:
		"soco", "rasteira", "bloqueio":
			_sfx("bonk", randf_range(0.9, 1.2), -6.0)
		"sentou":
			_sfx("pop", randf_range(0.95, 1.25), -6.0)
		"cinto":
			_sfx("cinto", 1.0, -5.0)
		"derrubado":
			_sfx("bonk", 0.8)
			_sfx("ai", randf_range(0.85, 1.25))


func _update_hud() -> void:
	if state == SETUP or state == CHAMP:
		return
	var alive := _alive()
	l_count.text = "VOLUNTARIOS %d     CADEIRAS %d" % [alive.size(), chairs.size()]
	# barras de cinto em cima de quem esta sentado
	var used := 0
	l_you.visible = false
	for i in alive:
		var p = entrants[i]["p"]
		if p.out:
			continue
		if entrants[i]["human"] and not cam.is_position_behind(p.global_position):
			var top := cam.unproject_position(p.global_position + Vector3.UP * 2.25)
			l_you.position = top - Vector2(60.0, 30.0)
			l_you.visible = true
		if p.state != "sentado" or used >= belt_bars.size():
			continue
		var at := cam.unproject_position(p.global_position + Vector3.UP * 1.95)
		var back: ColorRect = belt_bars[used][0]
		var bar: ColorRect = belt_bars[used][1]
		used += 1
		back.visible = true
		bar.visible = true
		back.position = at - Vector2(33.0, 7.0)
		bar.position = at - Vector2(30.0, 4.0)
		bar.size.x = 60.0 * p.belt
		bar.color = C_FREE if p.belted else C_BUSY
	for k in range(used, belt_bars.size()):
		belt_bars[k][0].visible = false
		belt_bars[k][1].visible = false
	# fase
	var music_on := state == MUSIC
	for k in eq.size():
		var e: ColorRect = eq[k]
		e.visible = music_on
		if music_on:
			var h := 5.0 + 23.0 * absf(sin(clock * (7.0 + float(k) * 1.3) + float(k)))
			e.size.y = h
			e.position.y = 95.0 - h
	for sp in speakers:
		var s := 1.0 + (0.25 * absf(sin(clock * 15.7)) if music_on else 0.0)
		sp.scale = Vector3(s, 1.0, s)
	UI.show_bar(count_bar, state == STOP)
	var hint := ""
	match state:
		INTRO:
			l_phase.text = "PREPARAR"
			l_phase.add_theme_color_override("font_color", UI.PAPER)
			hint = "Cadeiras travadas (luz vermelha)."
		MUSIC:
			l_phase.text = "MUSICA TOCANDO"
			l_phase.add_theme_color_override("font_color", UI.WARN)
			hint = "Cadeiras travadas (luz vermelha): quem encosta leva choque. Fique por perto."
		STOP:
			l_phase.text = "SENTE-SE!   %d" % int(ceil(stop_left))
			l_phase.add_theme_color_override("font_color", C_FREE if stop_left > 3.0 else C_LOCK)
			hint = "Luz verde = livre.   Amarela piscando = cinto aberto, da pra arrancar.   Azul = seguro."
			UI.set_bar(count_bar, stop_left / STOP_TIME, UI.GREEN if stop_left > 3.0 else UI.RED)
			if state_t > 1.0:
				_say("", "")
		DROP:
			l_phase.text = "ALCAPAO ABERTO"
			l_phase.add_theme_color_override("font_color", C_LOCK)
			if state_t > 0.9:
				_say("", "")
		RESULT:
			l_phase.text = "MUSICA PARADA"
			l_phase.add_theme_color_override("font_color", UI.LIGHT)
	l_hint.text = hint
	hint_root.visible = hint != ""
	# recado pro jogador
	var out := _human_out()
	reticle.visible = out and (state == MUSIC or state == STOP)
	if reticle.visible:
		reticle.position = _mouse_on_floor() + Vector3.UP * 0.03
	var msg := ""
	var msg_col := UI.WARN
	if human_i < 0:
		_keys("demo" if net_mode == "local" else "assiste")
	elif out:
		_keys("fora_local" if net_mode == "local" else "fora_net")
		if throw_cd > 0.0:
			msg = "VOCE FOI DESLIGADO.  PROXIMO OBJETO EM %d s" % int(ceil(throw_cd))
			msg_col = UI.LIGHT
		else:
			msg = "VOCE FOI DESLIGADO.  CLIQUE NA SALA PRA JOGAR UM OBJETO"
	else:
		_keys("jogo")
		var me = entrants[human_i]["p"]
		if me.state == "sentado":
			if me.belted:
				msg = "CINTO FECHADO. VOCE ESTA SEGURO."
				msg_col = C_SAFE.lightened(0.35)
			else:
				msg = "FECHANDO O CINTO...  %d%%" % int(me.belt * 100.0)
				msg_col = C_BUSY
		elif state == STOP:
			var free := 0
			for c in chairs:
				if int(c["light"]) == 1:
					free += 1
			msg = "CADEIRA VERDE: APERTE E PRA SENTAR!" if free > 0 else "SEM CADEIRA LIVRE: RASTEIRA EM ALGUEM DE LUZ AMARELA!"
			msg_col = C_FREE if free > 0 else C_BUSY
	l_me.text = msg
	l_me.add_theme_color_override("font_color", msg_col)
	me_root.visible = msg != ""


func _process(delta: float) -> void:
	# camera: enquadra quem ainda esta na sala (e puxa um pouco pro jogador)
	var mid := Vector3.ZERO
	var spread := room_r
	if state != SETUP and state != CHAMP:
		var pts: Array = []
		for i in entrants.size():
			if entrants[i]["alive"] and not entrants[i]["p"].out and entrants[i]["p"].state != "caindo":
				pts.append(entrants[i]["p"].global_position)
		for c in chairs:
			pts.append(c["node"].global_position)
		if pts.size() > 0:
			for pt in pts:
				mid += pt
			mid /= float(pts.size())
			mid.y = 0.0
			spread = 0.0
			for pt in pts:
				var v: Vector3 = pt
				spread = maxf(spread, Vector2(v.x - mid.x, v.z - mid.z).length())
			if human_i >= 0 and entrants[human_i]["alive"]:
				var hp: Vector3 = entrants[human_i]["p"].global_position
				mid = mid.lerp(Vector3(hp.x, 0.0, hp.z), 0.35)
	elif state == CHAMP:
		for i in entrants.size():
			if entrants[i]["alive"] and entrants[i]["p"] != null:
				mid = entrants[i]["p"].global_position
				mid.y = 0.0
				spread = 2.0
	var reach := clampf(spread + 1.6, 3.4, room_r + 0.5)
	var want := mid * 0.7 + Vector3(0.0, reach * 1.12, reach * 1.52)
	var k := clampf(delta * 3.0, 0.0, 1.0)
	cam.position = cam.position.lerp(want, k)
	# no resultado a camera olha mais pra cima: o vencedor desce na tela e o carimbo nao tapa o rosto
	var aim := Vector3(0.0, 1.3, 0.0) if state == CHAMP else Vector3(0.0, 0.4, 1.0)
	cam.look_at(cam.position + (mid * 0.7 + aim - want), Vector3.UP)
