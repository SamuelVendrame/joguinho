extends Node3D
# PROPOSTA 0733 - AUDITORIA DE PATRIMONIO (prop hunt, treino sem rede).
# Um almoxarifado cheio de itens repetidos. Os escondidos viram copia de um item e
# podem se arrastar disfarcados. O auditor (cacador) confere os itens no soco: bater em
# item de verdade custa vida ("dano ao patrimonio"), bater em gente disfarcada machuca.
# O apito de auditoria faz todo escondido tremer e fazer barulho por um instante.
# Boneco e regras do corpo em auditado.gd; itens em prophunt_props.gd.
#
# Rede (mesmo modelo da danca das cadeiras): o host simula tudo. Os clientes mandam o que
# esta apertado + pra onde a camera olha, recebem retratos ~30 vezes por segundo e os
# avisos importantes (comeco, caca, apito, acerto, dano, fim) por canal confiavel.
# A sala vai inteira no aviso de comeco, entao e identica em todas as maquinas.

const CharScript = preload("res://auditado.gd")
const Roupas = preload("res://roupas.gd")
const Props = preload("res://prophunt_props.gd")
const Estilo = preload("res://estilo.gd")
const HudScript = preload("res://hud.gd")
const SoundsScript = preload("res://sounds.gd")
const UI = preload("res://ui.gd")

# ---- Numeros para brincar ----
const ROOM_X := 12.0           # meia largura da sala (m)
const ROOM_Z := 9.0            # meia fundura
const WALL_H := 3.6
const HIDE_TIME := 15.0        # auditor de olho fechado
const ROUND_TIME := 150.0
const PROP_COST := 10.0        # vida que o auditor perde por soco em item de verdade
const KILL_HEAL := 10.0        # vida que o auditor ganha por escondido eliminado
const FIRST_WHISTLE := 6.0     # o apito so libera depois disso
const PUNCH_REACH := 1.0       # folga entre o auditor e a borda do item
const USE_REACH := 2.0
const BOT_NOTICE := 0.3       # chance do robo auditor reparar num item que tremeu na frente dele
const BOT_HEAR := 0.45         # chance dele ir atras de um barulho que nao viu
const FLOAT_FAR := 16.0        # alem disso (m) o texto do acontecimento nao aparece
const CAM_MIN := 2.0           # a camera tenta nao ficar mais perto que isso
const CAM_HIDE := 1.25         # mais perto que isso, o proprio boneco some pra nao tampar a tela
const L_CAM := 8               # camada de colisao que so a camera enxerga
const EmoteWheel = preload("res://emotes.gd")
const NET_VERSION := 4         # muda quando o formato da rede muda; versoes diferentes nao jogam juntas
const NET_PORT := 24565        # a mesma porta da corrida e das cadeiras (o pessoal ja liberou)
const MAX_CLIENTS := 15
const SNAP_EVERY := 2          # um retrato a cada N passos de fisica (60 / 2 = 30 por segundo)
const SNAP_HEAD := 8
const SNAP_CHAR := 13
const CELL := 0.5              # grade de caminho dos robos
const GW := 48
const GH := 36
const SIZES := [4, 8, 12, 16]
const NAMES := ["Jorge", "Marta", "Cleber", "Sueli", "Edson", "Rita", "Valdir", "Neide", "Odair", "Ivone",
	"Gilson", "Dirce", "Nelson", "Zuleica", "Ademir", "Solange", "Lourival", "Marlene"]
const WINGS := [Color(0.24, 0.55, 0.95), Color(0.84, 0.2, 0.42), Color(0.18, 0.66, 0.43), Color(0.56, 0.36, 0.88),
	Color(0.95, 0.76, 0.11), Color(0.1, 0.72, 0.75), Color(0.93, 0.93, 0.9), Color(0.35, 0.38, 0.45)]
const SKINS := [Color(0.94, 0.82, 0.72), Color(0.89, 0.79, 0.68), Color(0.84, 0.67, 0.53), Color(0.79, 0.6, 0.45),
	Color(0.54, 0.35, 0.24), Color(0.36, 0.23, 0.15)]
const HAIRS := [Color(0.11, 0.11, 0.12), Color(0.29, 0.17, 0.09), Color(0.42, 0.29, 0.17), Color(0.7, 0.26, 0.12),
	Color(0.85, 0.7, 0.29), Color(0.73, 0.73, 0.71)]
const STYLES := ["curto", "curto", "comprido", "coque", "careca"]
const HIDER_SOUNDS := ["quack", "squeak", "ai", "pop2"]
const CLEAR_ZONE := Rect2(-3.0, 5.6, 6.0, 3.4)     # entrada: sem itens

enum { SETUP, HIDE, HUNT, END }

var state := SETUP
var state_t := 0.0
var size_i := 1
var role_i := 0                # 0 = cacador, 1 = escondido
var total_override := 0        # teste: qualquer total de 2 a 16
var bots_only := false         # teste: ninguem e humano, a camera segue o auditor
var hunt_t := 0.0
var winner := ""

var chars: Array = []
var hunters: Array = []
var hiders: Array = []
var me = null
var spec_i := 0
var ai := {}
var props: Array = []          # {type, node, vis, pos, r, rect, shake}
var blocks: Array = []         # Rect2 (x, z) de estante, divisoria e pilar
var grid: AStarGrid2D
var inputs := {}               # boneco -> {move, bits, yaw, held}: o que cada pessoa esta apertando
var net_mode := "local"        # "local", "host" ou "client"
var port := NET_PORT
var net_version_n := NET_VERSION
var lobby: Array = []          # host: {peer, name} de quem esta na sala (ele incluso)
var lobby_names: Array = []
var lobby_seats := 8
var lobby_playing := false
var lobby_mode := 0
var status := ""
var roster: Array = []         # {name, peer, cfg, role} da rodada
var round_info := {}           # o aviso de comeco (lista + sala), guardado pra quem chega atrasado
var peer_slot := {}            # host: peer -> indice em chars
var hunter_mode := 0           # host: 0 = sorteio entre as pessoas (rodando a vez), 1 = so robos cacam
var last_hunters: Array = []   # peers que cacaram na rodada passada
var layout_hash := ""          # resumo da sala: tem que ser igual em todas as maquinas
var net_tick := 0
var snap_seq := 0
var snap_bytes := 0
var snap_count := 0
var last_snap_clock := 0.0
var clock := 0.0
var debug_lag := 0.0           # teste: atrasa tudo que chega pela rede (s)
var lag_q: Array = []
var test_keys = null           # teste: [Vector2 no mundo, bits, yaw] no lugar do teclado
var typing_ip := false
var wheel: Control = null
var my_target := -1            # o que a minha mira marca agora: item = indice; boneco = 1000 + indice; -1 = nada
var floaters: Array = []
var rings: Array = []
var pending_snd: Array = []
var snd := {}
var players3d: Array = []
var next_pl := 0
var found := 0
var hunter_cols: Array = []
var damages := 0

var cam: Camera3D
var cam_yaw := 0.0
var cam_pitch := 0.42
var cam_dist := 3.9
var focus_s := Vector3.ZERO
var prop_root: Node3D
var char_root: Node3D
var marker: MeshInstance3D

var cover_root: Control
var l_cover_n: Label
var setup_root: Control
var size_boxes: Array = []
var role_boxes: Array = []
var role_labels: Array = []
var role_caps: Array = []
var l_setup_info: Label
var l_role_info: Label
var sizes_root: Control
var role_root: Control
var modes_root: Control
var ip_root: Control
var ip_box: LineEdit
var f_sizes: Label
var f_role: Label
var f_head: Label
var f_body: Label
var f_status: Label
var play_root: Control
var timer_root: Control
var status_root: Control
var cards: Array = []
var l_round: Label
var l_timer: Label
var l_count: Label
var l_hint: Label
var l_status: Label
var sheet := {}
var banner := {}
var result := {}
var stamp := {}
var keys_bar: Control
var keys_mode := ""
var say_big := ""              # ultimo aviso (os testes leem)
var end_head := ""
var end_text := ""
var cam_lift := 0.0            # quanto a camera sobe pra desviar de obstaculo
var cam_d := 3.9               # distancia de verdade da camera (suavizada)
var cam_body: StaticBody3D
var hidden_char = null         # boneco escondido por estar colado na camera
var flash_t := 0.0


func _ready() -> void:
	randomize()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_sounds()
	_build_world()
	_build_hud()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_lost)
	_place_props()
	add_child(preload("res://sons_prop.gd").new())      # passos, deslize, soco, relogio: o no observa a rodada sozinho
	_show_setup()


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# fecha a sala ao sair da cena, senao os outros modos nao conseguem abrir a deles depois
	if net_mode != "local":
		multiplayer.multiplayer_peer = null


# ---------------------------------------------------------------- som

func _build_sounds() -> void:
	var sb = SoundsScript.new()
	snd["bonk"] = sb._bonk()
	snd["ai"] = sb._voice(0.28, 600.0, 680.0, 420.0, 0.2)
	snd["grito"] = sb._voice(0.8, 520.0, 760.0, 230.0, 0.55)
	snd["quack"] = sb._quack()
	snd["squeak"] = sb._sweep(0.2, 1400.0, 2700.0, 1.0)
	snd["pop"] = sb._sweep(0.09, 280.0, 950.0, 0.0)
	snd["pop2"] = sb._sweep(0.3, 900.0, 1900.0, 0.0)
	sb.free()
	snd["apito"] = _whistle_wav()
	for i in 20:
		var pl := AudioStreamPlayer3D.new()
		pl.unit_size = 5.0
		pl.max_distance = 40.0
		add_child(pl)
		players3d.append(pl)


# Apito de juiz: nota aguda com a bolinha tremendo.
func _whistle_wav() -> AudioStreamWAV:
	var rate := 22050
	var n := int(0.75 * rate)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	for i in n:
		var t := float(i) / float(rate)
		var u := float(i) / float(n)
		var f := 2550.0 + 90.0 * sin(TAU * 27.0 * t)
		phase += TAU * f / float(rate)
		var s := (sin(phase) + 0.3 * sin(phase * 2.0)) * (0.62 + 0.38 * sin(TAU * 27.0 * t))
		s += randf_range(-1.0, 1.0) * 0.08
		s *= minf(u * 30.0, 1.0) * minf((1.0 - u) * 12.0, 1.0) * 0.6
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav


# Som posicional (3D): quem esta longe ouve baixo e do lado certo.
func _play(sound: String, at: Vector3, pitch: float = 1.0) -> void:
	if not snd.has(sound):
		return
	var pl: AudioStreamPlayer3D = players3d[next_pl]
	next_pl = (next_pl + 1) % players3d.size()
	pl.position = at
	pl.stream = snd[sound]
	pl.pitch_scale = pitch
	pl.play()


# ---------------------------------------------------------------- sala

func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, col: Color, w: float, shadows: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Estilo.toon(col, shadows)
	mi.position = pos
	parent.add_child(mi)
	if w > 0.0:
		Estilo.outline(mi, w)
	return mi


func _vbox(parent: Node3D, size: Vector3, pos: Vector3, col: Color, w: float = 0.0, shadows: bool = true) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mesh(parent, mesh, pos, col, w, shadows)


func _solid(body: StaticBody3D, size: Vector3, pos: Vector3) -> void:
	var bs := BoxShape3D.new()
	bs.size = size
	var cs := CollisionShape3D.new()
	cs.shape = bs
	cs.position = pos
	body.add_child(cs)


func _sign(text: String, pos: Vector3, yaw: float, font: int, col: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = font
	l.pixel_size = 0.005
	l.modulate = col
	l.outline_size = 0
	l.position = pos
	l.rotation.y = yaw
	add_child(l)


func _build_world() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-68.0, -24.0, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 40.0
	sun.light_energy = 0.8
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.07, 0.08, 0.1)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.86, 0.88, 0.92)
	env.ambient_light_energy = 0.42
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	cam = Camera3D.new()
	cam.fov = 62.0
	cam.near = 0.08
	add_child(cam)
	cam.current = true

	var body := StaticBody3D.new()
	body.collision_layer = CharScript.L_WORLD
	body.collision_mask = 0
	add_child(body)
	var wall_lo := Color(0.42, 0.56, 0.5)
	var wall_hi := Color(0.86, 0.84, 0.76)
	# chao
	_vbox(self, Vector3(ROOM_X * 2.0, 0.2, ROOM_Z * 2.0), Vector3(0.0, -0.1, 0.0), Color(0.5, 0.52, 0.52))
	_solid(body, Vector3(ROOM_X * 2.0 + 2.0, 1.0, ROOM_Z * 2.0 + 2.0), Vector3(0.0, -0.5, 0.0))
	for i in 5:
		for j in 4:
			if (i + j) % 2 == 0:
				_vbox(self, Vector3(4.8, 0.01, 4.5), Vector3(-9.6 + float(i) * 4.8, 0.004, -6.75 + float(j) * 4.5), Color(0.57, 0.59, 0.58))
	# paredes: faixa verde embaixo, bege em cima; nao fazem sombra (a luz vem "do teto")
	var walls := [
		[Vector3(ROOM_X * 2.0 + 0.6, WALL_H, 0.3), Vector3(0.0, WALL_H * 0.5, -ROOM_Z - 0.15)],
		[Vector3(ROOM_X * 2.0 + 0.6, WALL_H, 0.3), Vector3(0.0, WALL_H * 0.5, ROOM_Z + 0.15)],
		[Vector3(0.3, WALL_H, ROOM_Z * 2.0), Vector3(-ROOM_X - 0.15, WALL_H * 0.5, 0.0)],
		[Vector3(0.3, WALL_H, ROOM_Z * 2.0), Vector3(ROOM_X + 0.15, WALL_H * 0.5, 0.0)],
	]
	for w in walls:
		var sz: Vector3 = w[0]
		var ps: Vector3 = w[1]
		_solid(body, sz, ps)
		var hi := _vbox(self, Vector3(sz.x, WALL_H - 1.1, sz.z), Vector3(ps.x, 1.1 + (WALL_H - 1.1) * 0.5, ps.z), wall_hi)
		hi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var lo := _vbox(self, Vector3(sz.x + 0.02, 1.1, sz.z + 0.02), Vector3(ps.x, 0.55, ps.z), wall_lo)
		lo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# teto com luminarias
	var ceil := _vbox(self, Vector3(ROOM_X * 2.0 + 0.6, 0.2, ROOM_Z * 2.0 + 0.6), Vector3(0.0, WALL_H + 0.1, 0.0), Color(0.8, 0.8, 0.78))
	ceil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_solid(body, Vector3(ROOM_X * 2.0, 0.2, ROOM_Z * 2.0), Vector3(0.0, WALL_H + 0.1, 0.0))
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(1.0, 1.0, 0.94)
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in 4:
		for j in 3:
			var lm := BoxMesh.new()
			lm.size = Vector3(2.2, 0.06, 0.5)
			var li := MeshInstance3D.new()
			li.mesh = lm
			li.material_override = glow
			li.position = Vector3(-9.0 + float(i) * 6.0, WALL_H - 0.03, -6.0 + float(j) * 6.0)
			li.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(li)
	# porta da auditoria (parede sul) e placas
	var door := _vbox(self, Vector3(1.7, 2.4, 0.08), Vector3(0.0, 1.2, ROOM_Z - 0.03), Color(0.3, 0.32, 0.38), Estilo.W_CHAR)
	door.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vbox(self, Vector3(0.08, 0.3, 0.1), Vector3(0.6, 1.15, ROOM_Z - 0.08), Color(0.95, 0.76, 0.11))
	var ink := Color(0.12, 0.13, 0.16)
	_sign("AUDITORIA", Vector3(0.0, 2.85, ROOM_Z - 0.02), PI, 96, ink)
	_sign("ALMOXARIFADO 3-B", Vector3(-5.0, 2.7, -ROOM_Z + 0.02), 0.0, 120, ink)
	_sign("PATRIMONIO NAO TEM SENTIMENTOS", Vector3(6.0, 2.7, -ROOM_Z + 0.02), 0.0, 64, Color(0.7, 0.14, 0.1))
	_sign("PROIBIDO SE MEXER", Vector3(-ROOM_X + 0.02, 2.6, 2.0), PI / 2.0, 96, Color(0.7, 0.14, 0.1))
	_sign("ITEM QUE RECLAMA\nNAO CONSTA NO INVENTARIO", Vector3(ROOM_X - 0.02, 2.6, 3.5), -PI / 2.0, 64, ink)

	# parede invisivel so pra camera: por cima de estante e divisoria ela nao passa
	# (senao a prateleira de cima tampava a tela e dava pra espiar por cima)
	cam_body = StaticBody3D.new()
	cam_body.collision_layer = L_CAM
	cam_body.collision_mask = 0
	add_child(cam_body)
	# estantes: fazem os corredores
	_shelf(body, Vector2(-8.0, -3.5), 6.0, false)
	_shelf(body, Vector2(-4.5, -3.5), 6.0, false)
	_shelf(body, Vector2(-8.0, 3.2), 5.0, true)
	_shelf(body, Vector2(6.0, 4.2), 5.0, false)
	_shelf(body, Vector2(7.6, -3.6), 5.0, true)
	# divisorias e pilares
	_partition(body, Rect2(1.4, -9.0, 0.16, 4.6))
	_partition(body, Rect2(8.8, 0.6, 3.2, 0.16))
	_partition(body, Rect2(-1.6, 1.6, 0.16, 3.0))
	_pillar(body, Vector2(-1.2, -2.2))
	_pillar(body, Vector2(2.8, 1.6))

	prop_root = Node3D.new()
	add_child(prop_root)
	char_root = Node3D.new()
	add_child(char_root)

	# anel no chao: mostra em que item o soco (ou o disfarce) vai pegar
	var tm := TorusMesh.new()
	tm.inner_radius = 0.86
	tm.outer_radius = 1.0
	tm.rings = 32
	tm.ring_segments = 6
	marker = MeshInstance3D.new()
	marker.mesh = tm
	var mm := StandardMaterial3D.new()
	mm.albedo_color = Color(1.0, 0.85, 0.1)
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker.material_override = mm
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.visible = false
	add_child(marker)


# Estante de aco com pastas. center em (x, z); along_x = comprida no eixo X.
func _shelf(body: StaticBody3D, center: Vector2, length: float, along_x: bool) -> void:
	var root := Node3D.new()
	root.position = Vector3(center.x, 0.0, center.y)
	if not along_x:
		root.rotation.y = PI / 2.0
	add_child(root)
	var steel := Color(0.4, 0.43, 0.5)
	var depth := 0.6
	var height := 2.3
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_vbox(root, Vector3(0.07, height, 0.07), Vector3(sx * (length * 0.5 - 0.035), height * 0.5, sz * (depth * 0.5 - 0.035)), steel, Estilo.W_CHAR)
	_vbox(root, Vector3(length - 0.1, height - 0.1, 0.03), Vector3(0.0, height * 0.5, 0.0), steel.darkened(0.25))
	var folder_cols := [Color(0.2, 0.3, 0.55), Color(0.55, 0.2, 0.2), Color(0.2, 0.45, 0.3), Color(0.25, 0.25, 0.3), Color(0.6, 0.5, 0.2)]
	for i in 4:
		var y := 0.14 + float(i) * 0.7
		_vbox(root, Vector3(length, 0.05, depth), Vector3(0.0, y, 0.0), steel, Estilo.W_CHAR)
		if i == 3:
			continue
		for side in [-1.0, 1.0]:
			var x := -length * 0.5 + 0.15
			while x < length * 0.5 - 0.5:
				var wd := randf_range(0.3, 0.7)
				if randf() < 0.8:
					var hh := randf_range(0.3, 0.48)
					var fc: Color = folder_cols[randi() % folder_cols.size()]
					_vbox(root, Vector3(wd, hh, 0.22), Vector3(x + wd * 0.5, y + 0.025 + hh * 0.5, side * 0.17), fc, Estilo.W_CHAR)
				x += wd + 0.06
	var size := Vector3(length, height, depth)
	var rect := Rect2(center.x - length * 0.5, center.y - depth * 0.5, length, depth)
	if not along_x:
		size = Vector3(depth, height, length)
		rect = Rect2(center.x - depth * 0.5, center.y - length * 0.5, depth, length)
	_solid(body, size, Vector3(center.x, height * 0.5, center.y))
	_solid(cam_body, Vector3(size.x, WALL_H - height, size.z), Vector3(center.x, (WALL_H + height) * 0.5, center.y))
	blocks.append(rect)


func _partition(body: StaticBody3D, rect: Rect2) -> void:
	var c := rect.get_center()
	_vbox(self, Vector3(rect.size.x, 2.2, rect.size.y), Vector3(c.x, 1.1, c.y), Color(0.78, 0.76, 0.7), Estilo.W_PROP)
	_vbox(self, Vector3(rect.size.x + 0.06, 0.1, rect.size.y + 0.06), Vector3(c.x, 2.25, c.y), Color(0.3, 0.32, 0.38), Estilo.W_CHAR)
	_solid(body, Vector3(rect.size.x, 2.3, rect.size.y), Vector3(c.x, 1.15, c.y))
	_solid(cam_body, Vector3(rect.size.x, WALL_H - 2.3, rect.size.y), Vector3(c.x, (WALL_H + 2.3) * 0.5, c.y))
	blocks.append(rect)


func _pillar(body: StaticBody3D, c: Vector2) -> void:
	_vbox(self, Vector3(0.7, WALL_H, 0.7), Vector3(c.x, WALL_H * 0.5, c.y), Color(0.7, 0.7, 0.66), Estilo.W_PROP)
	_vbox(self, Vector3(0.74, 1.1, 0.74), Vector3(c.x, 0.55, c.y), Color(0.95, 0.76, 0.11))
	_solid(body, Vector3(0.7, WALL_H, 0.7), Vector3(c.x, WALL_H * 0.5, c.y))
	blocks.append(Rect2(c.x - 0.35, c.y - 0.35, 0.7, 0.7))


# ---------------------------------------------------------------- itens

func _place_props() -> void:
	for c in prop_root.get_children():
		c.queue_free()
	props.clear()
	var order: Array = []
	for t in Props.TYPES:
		var info: Dictionary = Props.INFO[t]
		for i in int(info["n"]):
			order.append(t)
	order.shuffle()
	for t in order:
		var type: String = t
		var sz := Props.size(type)
		for attempt in 60:
			var roll := randf()
			var pos := Vector2.ZERO
			var yaw := 0.0
			var hugging := false
			if roll < 0.5:
				hugging = true
			elif roll < 0.75:
				var same := _props_of(type)
				if same.is_empty():
					continue
				var base: Dictionary = same[randi() % same.size()]
				var bp: Vector3 = base["pos"]
				var a := randf() * TAU
				var d := maxf(sz.x, sz.z) * randf_range(1.0, 1.6)
				pos = Vector2(bp.x + cos(a) * d, bp.z + sin(a) * d)
				yaw = randf() * TAU
			else:
				pos = Vector2(randf_range(-ROOM_X + 0.6, ROOM_X - 0.6), randf_range(-ROOM_Z + 0.6, ROOM_Z - 0.6))
				yaw = randf() * TAU
			if hugging:
				var res := _hug_spot(sz)
				pos = Vector2(res.x, res.y)
				yaw = res.z
			var ext := _extents(sz, yaw)
			var rect := Rect2(pos.x - ext.x, pos.y - ext.y, ext.x * 2.0, ext.y * 2.0)
			if not _rect_ok(rect):
				continue
			_add_prop(type, pos, yaw, rect)
			break
	_build_grid()


# A sala em bytes (7 por item: tipo, x e z em cm, giro em 1/10000 rad). E isso que vai pros
# clientes; o host tambem remonta a partir daqui, pra todo mundo ter os mesmos numeros.
func _encode_layout() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(props.size() * 7)
	var o := 0
	for p in props:
		var pp: Vector3 = p["pos"]
		var node: Node3D = p["node"]
		b[o] = maxi(0, Props.TYPES.find(p["type"]))
		b.encode_s16(o + 1, roundi(pp.x * 100.0))
		b.encode_s16(o + 3, roundi(pp.z * 100.0))
		b.encode_s16(o + 5, roundi(wrapf(node.rotation.y, -PI, PI) * 10000.0))
		o += 7
	return b


func _props_from(b: PackedByteArray) -> void:
	for c in prop_root.get_children():
		c.queue_free()
	props.clear()
	var o := 0
	while o + 7 <= b.size():
		var type: String = Props.TYPES[mini(int(b[o]), Props.TYPES.size() - 1)]
		var pos := Vector2(float(b.decode_s16(o + 1)), float(b.decode_s16(o + 3))) * 0.01
		var yaw := float(b.decode_s16(o + 5)) / 10000.0
		var ext := _extents(Props.size(type), yaw)
		_add_prop(type, pos, yaw, Rect2(pos.x - ext.x, pos.y - ext.y, ext.x * 2.0, ext.y * 2.0))
		o += 7
	if net_mode != "client":
		_build_grid()
	layout_hash = _layout_hash()


# Resumo do que esta montado de verdade na cena (nao dos bytes que chegaram).
func _layout_hash() -> String:
	var a := PackedInt32Array()
	for p in props:
		var pp: Vector3 = p["pos"]
		var node: Node3D = p["node"]
		a.append(Props.TYPES.find(p["type"]))
		a.append(roundi(node.position.x * 100.0))
		a.append(roundi(pp.z * 100.0))
		a.append(roundi(node.rotation.y * 10000.0))
	return a.to_byte_array().hex_encode().md5_text().substr(0, 10)


func _props_of(type: String) -> Array:
	var out: Array = []
	for p in props:
		if p["type"] == type:
			out.append(p)
	return out


# Meia largura e meia fundura (no mundo) da base de um item girado.
func _extents(sz: Vector3, yaw: float) -> Vector2:
	var c := absf(cos(yaw))
	var s := absf(sin(yaw))
	return Vector2(c * sz.x * 0.5 + s * sz.z * 0.5, s * sz.x * 0.5 + c * sz.z * 0.5)


# Lugar encostado numa parede, estante ou divisoria, de costas pra ela. Devolve (x, z, yaw).
func _hug_spot(sz: Vector3) -> Vector3:
	var r := Rect2(-ROOM_X, -ROOM_Z, ROOM_X * 2.0, ROOM_Z * 2.0)
	var inside := true
	if randf() < 0.55 and blocks.size() > 0:
		r = blocks[randi() % blocks.size()]
		inside = false
	var side := randi() % 4
	var jit := randf_range(-0.1, 0.1)
	var gap := 0.03
	var out := Vector3.ZERO
	# de dentro da sala o item fica do lado de dentro da parede; num movel, do lado de fora
	var sgn := 1.0 if inside else -1.0
	match side:
		0:      # lado de z minimo
			var yaw := (0.0 if inside else PI) + jit
			var e := _extents(sz, yaw)
			out = Vector3(randf_range(r.position.x + e.x, r.end.x - e.x), r.position.y + sgn * (e.y + gap), yaw)
		1:      # lado de z maximo
			var yaw1 := (PI if inside else 0.0) + jit
			var e1 := _extents(sz, yaw1)
			out = Vector3(randf_range(r.position.x + e1.x, r.end.x - e1.x), r.end.y - sgn * (e1.y + gap), yaw1)
		2:      # lado de x minimo
			var yaw2 := (PI / 2.0 if inside else -PI / 2.0) + jit
			var e2 := _extents(sz, yaw2)
			out = Vector3(r.position.x + sgn * (e2.x + gap), randf_range(r.position.y + e2.y, r.end.y - e2.y), yaw2)
		_:      # lado de x maximo
			var yaw3 := (-PI / 2.0 if inside else PI / 2.0) + jit
			var e3 := _extents(sz, yaw3)
			out = Vector3(r.end.x - sgn * (e3.x + gap), randf_range(r.position.y + e3.y, r.end.y - e3.y), yaw3)
	return out


func _rect_ok(rect: Rect2) -> bool:
	if rect.position.x < -ROOM_X + 0.02 or rect.end.x > ROOM_X - 0.02:
		return false
	if rect.position.y < -ROOM_Z + 0.02 or rect.end.y > ROOM_Z - 0.02:
		return false
	if rect.intersects(CLEAR_ZONE):
		return false
	for b in blocks:
		var br: Rect2 = b
		if rect.intersects(br.grow(0.01)):
			return false
	for p in props:
		var pr: Rect2 = p["rect"]
		if rect.intersects(pr.grow(0.08)):
			return false
	return true


func _add_prop(type: String, pos: Vector2, yaw: float, rect: Rect2) -> void:
	var sz := Props.size(type)
	var body := StaticBody3D.new()
	body.collision_layer = CharScript.L_PROPS
	body.collision_mask = 0
	body.position = Vector3(pos.x, 0.0, pos.y)
	body.rotation.y = yaw
	prop_root.add_child(body)
	_solid(body, sz, Vector3(0.0, sz.y * 0.5, 0.0))
	var vis := Props.build(type)
	body.add_child(vis)
	props.append({"type": type, "node": body, "vis": vis, "pos": Vector3(pos.x, 0.0, pos.y), "r": Props.pick_r(type), "rect": rect, "shake": 0.0})


# ---------------------------------------------------------------- grade de caminho

func _build_grid() -> void:
	grid = AStarGrid2D.new()
	grid.region = Rect2i(0, 0, GW, GH)
	grid.cell_size = Vector2(CELL, CELL)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for cx in GW:
		for cz in GH:
			var p := _cell_pos(Vector2i(cx, cz))
			var pt := Vector2(p.x, p.z)
			var solid := cx == 0 or cz == 0 or cx == GW - 1 or cz == GH - 1
			if not solid:
				for b in blocks:
					var br: Rect2 = b
					if br.grow(0.3).has_point(pt):
						solid = true
						break
			if not solid:
				for pr in props:
					var rr: Rect2 = pr["rect"]
					if rr.grow(0.27).has_point(pt):
						solid = true
						break
			if solid:
				grid.set_point_solid(Vector2i(cx, cz), true)


func _cell(pos: Vector3) -> Vector2i:
	return Vector2i(clampi(int(floor((pos.x + ROOM_X) / CELL)), 0, GW - 1), clampi(int(floor((pos.z + ROOM_Z) / CELL)), 0, GH - 1))


func _cell_pos(c: Vector2i) -> Vector3:
	return Vector3(-ROOM_X + (float(c.x) + 0.5) * CELL, 0.0, -ROOM_Z + (float(c.y) + 0.5) * CELL)


# Celula livre mais perto (a propria, se estiver livre). (-1, -1) se nao achar.
func _free_cell(c: Vector2i) -> Vector2i:
	if not grid.is_point_solid(c):
		return c
	for ring in range(1, 6):
		var best := Vector2i(-1, -1)
		var best_d := 999.0
		for dx in range(-ring, ring + 1):
			for dz in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dz)) != ring:
					continue
				var n := Vector2i(c.x + dx, c.y + dz)
				if n.x < 0 or n.y < 0 or n.x >= GW or n.y >= GH or grid.is_point_solid(n):
					continue
				var d := Vector2(dx, dz).length()
				if d < best_d:
					best_d = d
					best = n
		if best.x >= 0:
			return best
	return Vector2i(-1, -1)


# Caminho em pontos do mundo. Vazio = nao da pra chegar. exact = o ultimo ponto e o destino exato.
func _path_to(from: Vector3, to: Vector3, exact: bool) -> Array:
	var out: Array = []
	var a := _free_cell(_cell(from))
	var b := _free_cell(_cell(to))
	if a.x < 0 or b.x < 0:
		return out
	var ids := grid.get_id_path(a, b)
	if ids.is_empty():
		return out
	for i in ids.size():
		if i == 0 and ids.size() > 1:
			continue
		out.append(_cell_pos(ids[i]))
	if exact:
		out.append(Vector3(to.x, 0.0, to.z))
	return out


func _random_free_pos() -> Vector3:
	for i in 40:
		var c := Vector2i(randi_range(1, GW - 2), randi_range(1, GH - 2))
		if not grid.is_point_solid(c):
			return _cell_pos(c)
	return Vector3(0.0, 0.0, 5.0)


# ---------------------------------------------------------------- tela

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	# espera do auditor: tela tampada com um aviso de papel
	cover_root = Control.new()
	cover_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	cover_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover_root.visible = false
	layer.add_child(cover_root)
	var dark := ColorRect.new()
	dark.color = Color(0.05, 0.055, 0.07)
	dark.set_anchors_preset(Control.PRESET_FULL_RECT)
	dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover_root.add_child(dark)
	UI.hazard(cover_root, Vector2(0.0, 176.0), Vector2(1280.0, 14.0))
	UI.hazard(cover_root, Vector2(0.0, 546.0), Vector2(1280.0, 14.0))
	UI.panel(cover_root, Vector2(340.0, 196.0), Vector2(600.0, 330.0), "paper")
	UI.hazard(cover_root, Vector2(342.0, 198.0), Vector2(596.0, 10.0))
	UI.text(cover_root, "SEU PAPEL NESTA RODADA: AUDITOR (CACADOR)", Vector2(370.0, 220.0), Vector2(540.0, 26.0), 17, UI.MUTED)
	UI.text(cover_root, "AGUARDE NA PORTA", Vector2(370.0, 240.0), Vector2(540.0, 62.0), 50, UI.INK)
	var cd := UI.text(cover_root, "Os itens estao sendo catalogados. E proibido olhar pra dentro do almoxarifado antes do fim da contagem.",
		Vector2(370.0, 306.0), Vector2(540.0, 56.0), 19, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, false)
	UI.wrap_text(cd, Vector2(540.0, 56.0))
	UI.text(cover_root, "A AUDITORIA COMECA EM", Vector2(370.0, 380.0), Vector2(540.0, 24.0), 16, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	l_cover_n = UI.text(cover_root, "", Vector2(370.0, 400.0), Vector2(540.0, 110.0), 92, UI.INK, HORIZONTAL_ALIGNMENT_CENTER)

	UI.hazard(layer, Vector2(0.0, 0.0), Vector2(1280.0, 8.0))
	l_round = UI.chip(layer, "", Vector2(440.0, 22.0), Vector2(400.0, 30.0), 18, UI.WARN)
	timer_root = Control.new()
	timer_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(timer_root)
	l_timer = UI.chip(timer_root, "", Vector2(585.0, 58.0), Vector2(110.0, 50.0), 36, UI.PAPER)
	play_root = Control.new()
	play_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(play_root)
	for i in 2:
		cards.append(UI.card(play_root, Vector2(28.0, 24.0 + float(i) * 74.0), Vector2(290.0, 64.0), "", UI.ORANGE, true, false))
	l_count = UI.chip(play_root, "", Vector2(972.0, 22.0), Vector2(280.0, 34.0), 20, UI.PAPER)
	sheet = UI.sheet(layer, Vector2(1066.0, 68.0), Vector2(186.0, 460.0), "LISTA DE PRESENCA")
	status_root = Control.new()
	status_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(status_root)
	l_status = UI.chip(status_root, "", Vector2(340.0, 632.0), Vector2(600.0, 34.0), 19, UI.WARN)
	# dica colada na mira: unico texto solto em cima do 3D
	l_hint = UI.text(layer, "", Vector2(340.0, 470.0), Vector2(600.0, 36.0), 24, UI.WARN, HORIZONTAL_ALIGNMENT_CENTER, true, 8)
	banner = UI.banner(layer, 124.0, 640.0)
	result = UI.banner(layer, 244.0, 820.0)
	stamp = UI.stamp(layer, Vector2(560.0, 150.0), 860.0)
	keys_bar = UI.keys(layer, [])

	# formulario da tela inicial / sala de espera
	var center := HORIZONTAL_ALIGNMENT_CENTER
	setup_root = _group(layer)
	UI.panel(setup_root, Vector2(230.0, 92.0), Vector2(820.0, 568.0), "paper")
	UI.hazard(setup_root, Vector2(232.0, 94.0), Vector2(816.0, 10.0))
	UI.text(setup_root, "PROPOSTA 0733  -  EM HOMOLOGACAO", Vector2(260.0, 116.0), Vector2(760.0, 26.0), 17, UI.MUTED)
	UI.text(setup_root, "AUDITORIA DE PATRIMONIO", Vector2(260.0, 134.0), Vector2(760.0, 64.0), 54, UI.INK)
	var d := UI.text(setup_root, "Um auditor confere o almoxarifado no soco. Bater em item de verdade e dano ao patrimonio. Os outros voluntarios viram item e ficam quietos; o apito de auditoria faz todo item irregular tremer.",
		Vector2(260.0, 200.0), Vector2(760.0, 56.0), 18, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, false)
	UI.wrap_text(d, Vector2(760.0, 56.0))
	sizes_root = _group(setup_root)
	f_sizes = UI.text(sizes_root, "VOLUNTARIOS", Vector2(260.0, 266.0), Vector2(760.0, 24.0), 16, UI.MUTED)
	for i in SIZES.size():
		var pos := Vector2(260.0 + float(i) * 112.0, 292.0)
		var p := UI.panel(sizes_root, pos, Vector2(100.0, 60.0), "line")
		UI.text(sizes_root, str(SIZES[i]), pos, Vector2(100.0, 60.0), 36, UI.INK, center)
		UI.text(sizes_root, "tecla %d" % (i + 1), pos + Vector2(0.0, 62.0), Vector2(100.0, 20.0), 14, UI.MUTED, center, false)
		size_boxes.append(p)
	l_setup_info = UI.text(sizes_root, "", Vector2(724.0, 292.0), Vector2(300.0, 60.0), 18, UI.INK, HORIZONTAL_ALIGNMENT_LEFT, false)
	role_root = _group(setup_root)
	f_role = UI.text(role_root, "SEU PAPEL", Vector2(260.0, 388.0), Vector2(760.0, 24.0), 16, UI.MUTED)
	for i in 2:
		var pos2 := Vector2(260.0 + float(i) * 224.0, 414.0)
		var p2 := UI.panel(role_root, pos2, Vector2(212.0, 56.0), "line")
		role_labels.append(UI.text(role_root, "", pos2, Vector2(212.0, 56.0), 30, UI.INK, center))
		role_caps.append(UI.text(role_root, "", pos2 + Vector2(0.0, 58.0), Vector2(212.0, 20.0), 14, UI.MUTED, center, false))
		role_boxes.append(p2)
	l_role_info = UI.text(role_root, "", Vector2(724.0, 414.0), Vector2(300.0, 56.0), 17, UI.INK, HORIZONTAL_ALIGNMENT_LEFT, false)
	modes_root = _group(setup_root)
	UI.text(modes_root, "COMO JOGAR", Vector2(260.0, 506.0), Vector2(760.0, 24.0), 16, UI.MUTED)
	var modes := [["ENTER", "Sozinho com robos"], ["H", "Abrir sala (host)"], ["C", "Conectar numa sala"]]
	for i in modes.size():
		var pos3 := Vector2(260.0 + float(i) * 256.0, 532.0)
		UI.panel(modes_root, pos3, Vector2(244.0, 56.0), "line")
		var cw := 74.0 if i == 0 else 40.0
		var cap := UI.panel(modes_root, pos3 + Vector2(10.0, 10.0), Vector2(cw, 36.0), "line")
		cap.add_theme_stylebox_override("panel", UI.box(UI.INK, UI.INK, 2, 4))
		UI.text(modes_root, str(modes[i][0]), pos3 + Vector2(10.0, 10.0), Vector2(cw, 36.0), 18, UI.PAPER, center)
		UI.text(modes_root, str(modes[i][1]), pos3 + Vector2(cw + 20.0, 0.0), Vector2(224.0 - cw - 20.0, 56.0), 18, UI.INK, HORIZONTAL_ALIGNMENT_LEFT, true)
	f_head = UI.text(setup_root, "", Vector2(260.0, 266.0), Vector2(760.0, 30.0), 22, UI.INK)
	f_body = UI.text(setup_root, "", Vector2(260.0, 300.0), Vector2(760.0, 100.0), 19, UI.INK, HORIZONTAL_ALIGNMENT_LEFT, false)
	UI.wrap_text(f_body, Vector2(760.0, 100.0))
	f_status = UI.text(setup_root, "", Vector2(260.0, 600.0), Vector2(760.0, 50.0), 18, UI.RED)
	UI.wrap_text(f_status, Vector2(760.0, 50.0))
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


	wheel = EmoteWheel.new()
	layer.add_child(wheel)


# Um no vazio pra esconder varias pecas do kit de uma vez.
func _group(parent: Node) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c


# Aviso na faixa de papel do alto da tela; some sozinho depois de `secs`.
func _say(big: String, sub: String = "", col: Color = UI.INK, secs: float = 1.8) -> void:
	say_big = big
	UI.set_banner(banner, big, sub, col)
	flash_t = secs


func _set_status(txt: String, col: Color = UI.WARN) -> void:
	status_root.visible = txt != ""
	if l_status.text != txt:
		l_status.text = txt
		l_status.add_theme_color_override("font_color", col)


# Tira de teclas do pe da tela. So remonta quando a situacao muda.
func _keys(mode: String) -> void:
	if mode == keys_mode:
		return
	keys_mode = mode
	var items: Array = []
	match mode:
		"setup":
			items = [["1 2 3 4", "quantos"], ["TAB", "papel"], ["ENTER", "joga sozinho"], ["H", "abre sala"], ["C", "conecta"], ["ESC", "volta pro menu"]]
		"host":
			items = [["1 2 3 4", "lugares"], ["TAB", "quem caca"], ["ENTER", "comeca"], ["ESC", "fecha a sala"]]
		"client":
			items = [["", "Aguardando o host."], ["ESC", "sai da sala"]]
		"ip":
			items = [["ENTER", "conecta"], ["ESC", "cancela"]]
		"assiste":
			items = [["", "Assistindo. Voce entra na proxima rodada."], ["CLIQUE", "troca quem voce assiste"], ["ESC", "sai da sala"]]
		"fim_host":
			items = [["R", "volta pra sala com todo mundo"], ["ESC", "fecha a sala"]]
		"fim_client":
			items = [["", "Aguardando o host voltar pra sala."], ["ESC", "sai da sala"]]
		"cacador":
			items = [["WASD", "anda"], ["MOUSE", "olha"], ["CLIQUE ESQ / J", "soco no item marcado"], ["CLIQUE DIR / Q", "apito"], ["ESPACO", "pulo"], ["SHIFT", "desliza"], ["B", "emotes"]]
		"porta":
			items = [["", "Aguardando a contagem dos itens."], ["ESC", "sai"]]
		"escondido":
			items = [["WASD", "anda"], ["MOUSE", "olha"], ["E / CLIQUE ESQ", "vira o item marcado"], ["ESPACO", "pulinho"], ["SHIFT", "desliza (a pe)"], ["B", "emotes (a pe)"]]
		"fora":
			items = [["", "Voce saiu da rodada."], ["CLIQUE", "troca quem voce assiste"], ["MOUSE", "olha"], ["ESC", "sai"]]
		"robos":
			items = [["", "Rodada so de robos."], ["ESC", "sai"]]
		"fim":
			items = [["R", "joga de novo"], ["ESC", "volta pro menu"]]
	UI.set_keys(keys_bar, items)


func _hud_play(on: bool) -> void:
	play_root.visible = on
	timer_root.visible = on
	for i in cards.size():
		cards[i]["root"].visible = on and i < hunters.size()
	if not on:
		_set_status("")
		l_hint.text = ""


func _total() -> int:
	if total_override >= 2:
		return mini(total_override, 16)
	return SIZES[size_i]


func _hunter_count(n: int) -> int:
	return 1 if n <= 6 else 2


func _show_setup() -> void:
	state = SETUP
	state_t = 0.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hud_play(false)
	_unhide()
	cover_root.visible = false
	UI.set_stamp(stamp, "")
	UI.set_banner(result, "", "")
	_say("", "", UI.INK, 0.0)
	marker.visible = false
	sheet["root"].visible = false
	end_head = ""
	end_text = ""
	cam.position = Vector3(10.6, 3.25, 8.0)
	cam.look_at(Vector3(-2.0, 0.6, -2.5), Vector3.UP)
	_setup_text()


# Tela de espera: sozinho (joga com robos, abre sala ou conecta), host ou cliente.
func _setup_text() -> void:
	if state != SETUP:
		return
	setup_root.visible = true
	f_status.text = status
	ip_root.visible = typing_ip
	sizes_root.visible = false
	role_root.visible = false
	modes_root.visible = false
	f_head.position.y = 266.0
	f_body.position.y = 300.0
	f_head.text = ""
	f_body.text = ""
	var marked := size_i if total_override < 2 else -1
	var role_mark := role_i
	var n := _total()
	if net_mode == "host":
		n = _seats()
		var hc := _hunter_count(n)
		l_round.text = "SALA ABERTA  -  PORTA %d" % port
		sizes_root.visible = true
		role_root.visible = true
		f_sizes.text = "LUGARES  (robos completando: %d)" % (n - lobby.size())
		if n != SIZES[size_i]:
			marked = -1
			f_sizes.text = "LUGARES: %d  (tem mais gente que o escolhido; robos: 0)" % n
		l_setup_info.text = "%d auditor%s e %d escondidos.\n2 auditores a partir de 7." % [hc, "es" if hc > 1 else "", n - hc]
		f_role.text = "QUEM CACA  (TAB troca)"
		role_labels[0].text = "SORTEIO"
		role_labels[1].text = "SO ROBOS"
		role_caps[0].text = "as pessoas se revezam"
		role_caps[1].text = "todo mundo se esconde"
		l_role_info.text = "O papel de cada um aparece\nquando a rodada comeca."
		role_mark = hunter_mode
		f_head.position.y = 500.0
		f_body.position.y = 530.0
		f_head.text = "NA SALA (%d)" % lobby_names.size()
		f_body.text = "%s\nPasse seu IP (o do Radmin) pros amigos e aperte ENTER quando todos chegarem." % ", ".join(lobby_names)
		_keys("host")
	elif net_mode == "client":
		l_round.text = "SALA DE ESPERA"
		if lobby_names.is_empty():
			f_head.text = "CONECTANDO..."
			f_body.text = "Se demorar, confira o IP e se o host abriu a sala."
		else:
			f_head.text = "RODADA EM ANDAMENTO. VOCE ENTRA NA PROXIMA." if lobby_playing else "CONECTADO. AGUARDANDO O HOST COMECAR."
			f_body.text = "Na sala (%d): %s\n\nLugares: %d (robos completam).  Quem caca: %s." % [lobby_names.size(), ", ".join(lobby_names), lobby_seats,
				"sorteio entre as pessoas" if lobby_mode == 0 else "so robos"]
		_keys("client")
	elif typing_ip:
		l_round.text = "CONECTAR NUMA SALA"
		f_head.text = "CONECTAR NUMA SALA"
		f_body.text = "Digite o IP do host (o do Radmin) e aperte ENTER."
		_keys("ip")
	else:
		var hc2 := _hunter_count(n)
		l_round.text = "AUDITORIA DE PATRIMONIO"
		sizes_root.visible = true
		role_root.visible = true
		modes_root.visible = true
		f_sizes.text = "VOLUNTARIOS"
		l_setup_info.text = "%d auditor%s e %d escondidos.\n2 auditores a partir de 7." % [hc2, "es" if hc2 > 1 else "", n - hc2]
		f_role.text = "SEU PAPEL (JOGANDO SOZINHO)  -  TAB troca"
		role_labels[0].text = "CACADOR"
		role_labels[1].text = "ESCONDIDO"
		role_caps[0].text = "confere no soco, usa o apito"
		role_caps[1].text = "vira item e nao se mexe"
		l_role_info.text = "Em sala com amigos o host\nescolhe quem caca."
		_keys("setup")
	for i in size_boxes.size():
		var on: bool = i == marked
		size_boxes[i].add_theme_stylebox_override("panel", UI.box(UI.WARN if on else Color(0, 0, 0, 0), UI.INK, 4 if on else 2, 3))
	for i in role_boxes.size():
		var on2: bool = i == role_mark
		role_boxes[i].add_theme_stylebox_override("panel", UI.box(UI.WARN if on2 else Color(0, 0, 0, 0), UI.INK, 4 if on2 else 2, 3))


func _seats() -> int:
	return mini(16, maxi(_total(), lobby.size()))


func _my_id() -> int:
	return 1 if net_mode == "local" else multiplayer.get_unique_id()


# ---------------------------------------------------------------- rodada

func _random_cfg(i: int) -> Dictionary:
	return {
		"skin": SKINS[randi() % SKINS.size()], "hair": HAIRS[randi() % HAIRS.size()], "wing": WINGS[i % WINGS.size()],
		"hair_style": STYLES[randi() % STYLES.size()], "number": "%04d" % (randi() % 10000),
		"mustache": randf() < 0.2, "glasses": randf() < 0.2, "detail": true,
	}


# Host (ou jogo sozinho): decide quem joga, quem caca e como e a sala; _build_round monta.
func _start_round() -> void:
	if net_mode == "client":
		return
	typing_ip = false
	var humans: Array = []
	if net_mode == "host":
		humans = lobby.duplicate()
	elif not bots_only:
		humans.append({"peer": 1, "name": str(HudScript.saved_name())})
	var n := mini(16, maxi(_total(), humans.size()))
	var hc := _hunter_count(n)
	# quem caca. Na sala: sorteio entre as pessoas, sem repetir quem cacou na rodada passada
	# (se sobrar vaga de auditor, um robo completa). Sozinho: o papel escolhido na tela.
	var hunt_peers: Array = []
	if net_mode == "host":
		if hunter_mode == 0:
			var pool: Array = []
			for h in humans:
				if not last_hunters.has(int(h["peer"])):
					pool.append(int(h["peer"]))
			if humans.size() == 1:
				pool = [int(humans[0]["peer"])] if randf() < 0.5 else []
			pool.shuffle()
			hunt_peers = pool.slice(0, hc)
		last_hunters = hunt_peers.duplicate()
	elif humans.size() > 0 and role_i == 0:
		hunt_peers = [1]
	var hum_h: Array = []
	var hum_e: Array = []
	for h in humans:
		if hunt_peers.has(int(h["peer"])):
			hum_h.append(h)
		else:
			hum_e.append(h)
	while hum_e.size() > n - hc:      # mais gente que vaga de escondido: o resto caca
		hum_h.append(hum_e.pop_back())
	var names := NAMES.duplicate()
	names.shuffle()
	roster = []
	for i in n:
		var cfg := _random_cfg(i)
		var is_h := i < hc
		var src = null
		if is_h and hum_h.size() > 0:
			src = hum_h.pop_front()
		elif not is_h and hum_e.size() > 0:
			src = hum_e.pop_front()
		var peer := 0
		cfg["name"] = str(names[i % names.size()])
		if src != null:
			peer = int(src["peer"])
			cfg["name"] = str(src["name"])
		roster.append({"name": cfg["name"], "peer": peer, "cfg": cfg, "role": "cacador" if is_h else "escondido"})
		Roupas.veste(cfg, peer, "cacador" if is_h else "escondido")
	_place_props()
	round_info = {"roster": roster, "layout": _encode_layout()}
	_build_round(round_info, {})
	if net_mode == "host":
		rpc("net_start", round_info, {})
		_send_lobby()


func _new_ai(c, i: int) -> Dictionary:
	if c.role == "cacador":
		return {"path": [], "pi": 0, "mode": "olha", "t": 0.5, "sus": null, "sus_pos": Vector3.ZERO, "sus_lost": 0.0, "hot": 0.0,
			"watch": {}, "heard": {}, "ign": {}, "stuck_n": 0, "hint": null, "guess": null, "guess_t": 0.0, "punch_cd": 0.0, "see_t": 0.0, "repath": 0.0,
			"chk_t": 0.0, "chk_pos": c.position, "stuck": false}
	return {"path": [], "pi": 0, "phase": "escolhe", "t": randf_range(0.0, 1.2), "goal": null, "spot": c.position,
		"chk_t": 0.0, "chk_pos": c.position, "stuck": false, "sound": HIDER_SOUNDS[i % HIDER_SOUNDS.size()], "pitch": 0.8 + 0.07 * float(i % 7)}


func _clear_round() -> void:
	for c in char_root.get_children():
		c.queue_free()
	for f in floaters:
		f["node"].queue_free()
	floaters.clear()
	for r in rings:
		r["node"].queue_free()
	rings.clear()
	pending_snd.clear()
	chars.clear()
	hunters.clear()
	hiders.clear()
	hunter_cols.clear()
	ai.clear()
	inputs.clear()
	peer_slot.clear()
	me = null
	hidden_char = null
	found = 0
	damages = 0
	winner = ""
	net_tick = 0


# Monta a rodada a partir do aviso de comeco. Roda igual no host e no cliente (no cliente
# os bonecos sao marionetes). sync so vem pra quem entrou com a rodada andando.
func _build_round(info: Dictionary, sync: Dictionary) -> void:
	_clear_round()
	round_info = info
	roster = info["roster"]
	_props_from(info["layout"])
	var my_id := _my_id()
	var used: Array = []
	for i in roster.size():
		var r: Dictionary = roster[i]
		var cfg: Dictionary = r["cfg"]
		var peer := int(r["peer"])
		var is_hunter: bool = str(r["role"]) == "cacador"
		var c = CharScript.new()
		char_root.add_child(c)
		c.setup(cfg, "cacador" if is_hunter else "escondido")
		c.human = peer != 0
		if peer != 0:
			peer_slot[peer] = i
			if peer == my_id and not bots_only:
				me = c
		if is_hunter:
			c.position = Vector3(-1.2 + 2.4 * float(hunters.size()), 0.05, 6.6)
			c.frozen = true
			hunters.append(c)
			hunter_cols.append(cfg["wing"])
		else:
			var sp := Vector3(0.0, 0.0, -2.0)
			if net_mode != "client":
				for attempt in 60:
					sp = _random_free_pos()
					var ok := sp.z < 3.5
					for u in used:
						var up: Vector3 = u
						if up.distance_to(sp) < 1.3:
							ok = false
					if ok:
						break
				used.append(sp)
			c.position = sp + Vector3.UP * 0.05
			c.facing = Vector3(0.0, 0.0, 1.0)
			hiders.append(c)
		ai[c] = _new_ai(c, i)
		inputs[c] = {"move": Vector2.ZERO, "bits": 0, "yaw": 0.0, "held": 0, "tgt": -1, "net_tgt": -1}
		c.rotation.y = atan2(c.facing.x, c.facing.z)
		if net_mode == "client":
			c.make_puppet()
		chars.append(c)
	state = HIDE
	state_t = 0.0
	hunt_t = 0.0
	spec_i = 0
	keys_mode = ""
	UI.set_stamp(stamp, "")
	UI.set_banner(result, "", "")
	_say("", "", UI.INK, 0.0)
	setup_root.visible = false
	sheet["root"].visible = true
	l_round.text = "PROPOSTA 0733  -  AUDITORIA DE PATRIMONIO"
	_hud_play(true)
	cam_lift = 0.0
	cam_d = cam_dist
	for i in hunters.size():
		if i < cards.size():
			cards[i]["strip"].color = hunter_cols[i]
	cam_yaw = 0.0
	cam_pitch = 0.42
	var v = _view_char()
	if v != null:
		focus_s = v.position + Vector3.UP * 1.4
	if not bots_only and test_keys == null:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if net_mode == "local" and not bots_only:
		Engine.time_scale = 1.0
	if not sync.is_empty() and int(sync["state"]) == HUNT:
		_fx_caca()
		_say("ASSISTINDO", "A rodada ja comecou. Voce entra na proxima.", UI.INK, 3.0)
	elif me != null and me.role == "escondido":
		_say("SEU PAPEL: ESCONDIDO", "Chegue num item, aperte E pra virar copia dele e fique parado.", UI.INK, 4.0)
	elif me == null and net_mode == "client":
		_say("ASSISTINDO", "Voce entra na proxima rodada.", UI.INK, 3.0)
	_update_list()


func _begin_hunt() -> void:
	for h in hunters:
		h.frozen = false
		h.whistle_cd = FIRST_WHISTLE
	_emit("caca", {})


# ---- avisos. So o host (ou o jogo sozinho) decide; _emit mostra aqui e manda pros clientes.

func _emit(kind: String, a: Dictionary) -> void:
	_apply_fx(kind, a)
	if net_mode == "host":
		rpc("net_fx", kind, a)


# Host (ou jogo sozinho): o boneco i pediu o emote k. So vale a pe (disfarcado de item nao danca).
func _host_emote(i: int, k: int) -> void:
	if i < 0 or i >= chars.size() or EmoteWheel.id_of(k) == "" or state == SETUP:
		return
	var c = chars[i]
	if c.dead or c.disguise != "" or c.state != "livre":
		return
	_emit("emote", {"i": i, "k": k})


func _apply_fx(kind: String, a: Dictionary) -> void:
	match kind:
		"emote":
			var ei := int(a.get("i", -1))
			if ei >= 0 and ei < chars.size():
				chars[ei].emote = EmoteWheel.id_of(int(a.get("k", -1)))
				chars[ei].emote_t = EmoteWheel.time_of(int(a.get("k", -1)))
		"caca":
			_fx_caca()
		"apito":
			_fx_apito(a)
		"acerto":
			_fx_acerto(a)
		"dano":
			_fx_dano(a)
		"fim":
			_fx_fim(a)


func _fx_caca() -> void:
	state = HUNT
	state_t = 0.0
	hunt_t = 0.0
	cover_root.visible = false
	sheet["root"].visible = true
	_say("AUDITORIA INICIADA", "Todo item sera conferido.")


func _alive_hiders() -> int:
	var n := 0
	for h in hiders:
		if not h.dead:
			n += 1
	return n


func _check_end() -> void:
	hunt_t += get_physics_process_delta_time()
	var hunters_alive := 0
	for h in hunters:
		if not h.dead:
			hunters_alive += 1
	if _alive_hiders() == 0:
		_finish("cacador", "Todos os itens irregulares foram baixados do inventario.")
	elif hunters_alive == 0:
		_finish("escondido", "A auditoria foi suspensa por excesso de dano ao patrimonio.")
	elif hunt_t >= ROUND_TIME:
		_finish("escondido", "O expediente acabou. %d item(ns) irregular(es) seguem no inventario." % _alive_hiders())


func _finish(who: String, reason: String) -> void:
	_emit("fim", {"who": who, "reason": reason, "found": found, "damages": damages})


func _fx_fim(a: Dictionary) -> void:
	var who := str(a["who"])
	winner = who
	found = int(a["found"])
	damages = int(a["damages"])
	state = END
	state_t = 0.0
	if net_mode == "local":
		Engine.time_scale = 1.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	cover_root.visible = false
	sheet["root"].visible = true
	marker.visible = false
	for h in hiders:
		if not h.dead:
			h.undisguise()
			h.pose = "torcida"
	for h in hunters:
		if not h.dead:
			h.pose = "torcida" if who == "cacador" else "triste"
	_hud_play(false)
	_say("", "", UI.INK, 0.0)
	l_round.text = "PROPOSTA 0733  -  RESULTADO"
	UI.set_stamp(stamp, "APROVADO PARA USO NA POPULACAO")
	end_head = "VITORIA DO AUDITOR" if who == "cacador" else "VITORIA DOS ESCONDIDOS"
	if hunters.size() > 1 and who == "cacador":
		end_head = "VITORIA DOS AUDITORES"
	end_text = "%s\nItens irregulares encontrados: %d      Danos ao patrimonio: %d" % [str(a["reason"]), found, damages]
	if me != null:
		var won: bool = (me.role == "cacador") == (who == "cacador")
		end_text += "\nVoce %s. Pena %s em 1 dia." % ["venceu" if won else "perdeu", "reduzida" if won else "acrescida"]
	UI.set_banner(result, end_head, end_text)
	_keys("fim" if net_mode == "local" else ("fim_host" if net_mode == "host" else "fim_client"))
	_update_list()


# ---------------------------------------------------------------- comandos

func _blank() -> Dictionary:
	return {"move": Vector2.ZERO, "jump": false, "punch": false, "use": false, "whistle": false, "aim": Vector3.ZERO}


func _cam_forward() -> Vector3:
	return Vector3(-sin(cam_yaw), 0.0, -cos(cam_yaw))


# O que esta apertado agora: [direcao no mundo, bits, giro da camera, alvo marcado na tela].
# bits: 1 soco, 2 usar (disfarce), 4 apito, 8 pulo, 16 deslize. E isso que o cliente manda pro host;
# quem transforma "apertado" em "acabou de apertar" e quem confere distancia e mira e o host.
func _read_keys() -> Array:
	if test_keys != null:
		return test_keys
	if typing_ip:
		return [Vector2.ZERO, 0, cam_yaw, -1]
	var mx := 0.0
	var mf := 0.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		mx -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		mx += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		mf += 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		mf -= 1.0
	var fwd := _cam_forward()
	var right := Vector3(cos(cam_yaw), 0.0, -sin(cam_yaw))
	var w := right * mx + fwd * mf
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var lmb: bool = captured and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	var rmb: bool = captured and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	var bits := 0
	if lmb or Input.is_physical_key_pressed(KEY_J):
		bits |= 1
	if lmb or Input.is_physical_key_pressed(KEY_E):
		bits |= 2
	if rmb or Input.is_physical_key_pressed(KEY_Q):
		bits |= 4
	if Input.is_physical_key_pressed(KEY_SPACE):
		bits |= 8
	if Input.is_physical_key_pressed(KEY_SHIFT) or Input.is_physical_key_pressed(KEY_L):
		bits |= 16
	return [Vector2(w.x, w.z), bits, cam_yaw, my_target]


# Transforma o que a pessoa esta apertando no comando do boneco dela (roda no host).
func _cmd_from(c, k: Array) -> Dictionary:
	var out := _blank()
	var io: Dictionary = inputs[c]
	var bits := int(k[1])
	var fresh := bits & ~int(io["held"])
	io["held"] = bits
	var mv: Vector2 = k[0]
	var yaw := float(k[2])
	io["tgt"] = int(k[3]) if k.size() > 3 else -1
	out["move"] = mv.limit_length(1.0)
	out["aim"] = Vector3(-sin(yaw), 0.0, -cos(yaw))
	out["punch"] = (fresh & 1) != 0
	out["use"] = (fresh & 2) != 0
	out["whistle"] = (fresh & 4) != 0
	out["jump"] = (bits & 8) != 0
	out["slide"] = (bits & 16) != 0
	return out


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


# Segue o caminho guardado em a["path"]. Devolve a direcao; zero = chegou.
func _follow(c, a: Dictionary) -> Vector2:
	var path: Array = a["path"]
	var i: int = a["pi"]
	while i < path.size():
		var p: Vector3 = path[i]
		var d := _flat(p - c.global_position)
		var near := 0.14 if i == path.size() - 1 else 0.4
		if d.length() < near:
			i += 1
			continue
		a["pi"] = i
		return Vector2(d.x, d.z).normalized()
	a["pi"] = i
	return Vector2.ZERO


func _arrived(a: Dictionary) -> bool:
	var path: Array = a["path"]
	var i: int = a["pi"]
	return i >= path.size()


# Uma vez por segundo: andou menos de 25 cm querendo andar = travado.
func _stuck_check(c, a: Dictionary, delta: float, moving: bool) -> void:
	a["stuck"] = false
	a["chk_t"] = float(a["chk_t"]) + delta
	if float(a["chk_t"]) >= 1.0:
		var last: Vector3 = a["chk_pos"]
		a["stuck"] = moving and _flat(c.global_position - last).length() < 0.25
		a["chk_t"] = 0.0
		a["chk_pos"] = c.global_position


# Da pra ver? (so parede, estante e divisoria tampam; item baixo nao)
func _los(from_c, to_c) -> bool:
	var a: Vector3 = from_c.global_position + Vector3.UP * 1.5
	var b: Vector3 = to_c.global_position + Vector3.UP * minf(to_c.height() * 0.7, 1.0)
	var q := PhysicsRayQueryParameters3D.create(a, b, CharScript.L_WORLD)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _nearest_hunter(pos: Vector3):
	var best = null
	var best_d := 999.0
	for h in hunters:
		if h.dead:
			continue
		var d: float = h.global_position.distance_to(pos)
		if d < best_d:
			best_d = d
			best = h
	return best


# ---- robo escondido

# Lugar livre pra estacionar perto de itens (de preferencia do mesmo tipo do disfarce).
func _park_spot(c, near, max_d: float, avoid):
	var same := _props_of(c.disguise)
	var own_r := Props.col_r(c.disguise) if c.disguise != "" else 0.32
	for attempt in 50:
		var base: Dictionary = props[randi() % props.size()]
		if same.size() > 0 and randf() < 0.7:
			base = same[randi() % same.size()]
		var bp: Vector3 = base["pos"]
		if near != null:
			var np: Vector3 = near
			if bp.distance_to(np) > max_d:
				continue
		if avoid != null:
			var ap: Vector3 = avoid
			if bp.distance_to(ap) < 8.0:
				continue
		var ang := randf() * TAU
		var br: float = base["r"]
		var d := br + own_r + randf_range(0.25, 1.0)
		var pos := Vector3(bp.x + cos(ang) * d, 0.0, bp.z + sin(ang) * d)
		if not _spot_free(pos, own_r + 0.06, c):
			continue
		if _path_to(c.global_position, pos, true).is_empty():
			continue
		return pos
	return null


func _spot_free(pos: Vector3, r: float, who) -> bool:
	var rect := Rect2(pos.x - r, pos.z - r, r * 2.0, r * 2.0)
	if not _rect_ok(rect):
		return false
	for h in hiders:
		if h == who or h.dead:
			continue
		var a: Dictionary = ai[h]
		var sp: Vector3 = a["spot"]
		if _flat(sp - pos).length() < 1.0 or _flat(h.global_position - pos).length() < 1.0:
			return false
	return true


func _go_park(c, a: Dictionary, near, max_d: float, avoid) -> void:
	var spot = _park_spot(c, near, max_d, avoid)
	if spot == null:
		a["phase"] = "parado"
		a["t"] = randf_range(8.0, 16.0)
		return
	var sp: Vector3 = spot
	a["spot"] = sp
	a["path"] = _path_to(c.global_position, sp, true)
	a["pi"] = 0
	a["phase"] = "ir_vaga"
	a["t"] = 14.0


func _bot_hider(c, delta: float) -> Dictionary:
	var out := _blank()
	var a: Dictionary = ai[c]
	a["t"] = float(a["t"]) - delta
	var phase: String = a["phase"]
	match phase:
		"escolhe":
			if float(a["t"]) <= 0.0:
				a["t"] = 0.4
				for attempt in 12:
					var p: Dictionary = props[randi() % props.size()]
					var pp: Vector3 = p["pos"]
					var path := _path_to(c.global_position, pp, false)
					if path.is_empty():
						continue
					a["goal"] = p
					a["path"] = path
					a["pi"] = 0
					a["phase"] = "ir_prop"
					a["t"] = 9.0
					break
		"ir_prop":
			var g: Dictionary = a["goal"]
			var gp: Vector3 = g["pos"]
			var gr: float = g["r"]
			var d := _flat(gp - c.global_position)
			out["aim"] = d.normalized()
			if c.disguise != "":
				_go_park(c, a, null, 0.0, null)
			elif d.length() - gr < 1.3:
				out["use"] = true
			else:
				var mv := _follow(c, a)
				if mv == Vector2.ZERO:
					mv = Vector2(d.x, d.z).normalized()
				out["move"] = mv
				_stuck_check(c, a, delta, true)
				if float(a["t"]) <= 0.0 or a["stuck"]:
					a["phase"] = "escolhe"
					a["t"] = 0.0
		"ir_vaga":
			out["move"] = _follow(c, a)
			_stuck_check(c, a, delta, true)
			if _arrived(a) or a["stuck"] or float(a["t"]) <= 0.0:
				a["phase"] = "parado"
				a["spot"] = c.global_position
				a["t"] = randf_range(16.0, 40.0)
		"fuga":
			var hn = _nearest_hunter(c.global_position)
			_go_park(c, a, null, 0.0, hn.global_position if hn != null else null)
			a["t"] = 7.0
		_:
			if float(a["t"]) <= 0.0 and state == HUNT:
				var watched := false
				for hx in hunters:
					if not hx.dead and hx.global_position.distance_to(c.global_position) < 15.0 and _los(hx, c):
						watched = true
				if watched:
					a["t"] = 4.0
				elif randf() < 0.45:
					_go_park(c, a, c.global_position, 7.0, null)
				else:
					a["t"] = randf_range(10.0, 22.0)
	return out


# ---- robo auditor

func _hunter_see(c, a: Dictionary, dt: float) -> void:
	var watch: Dictionary = a["watch"]
	var heard: Dictionary = a["heard"]
	var ign: Dictionary = a["ign"]
	for h in hiders:
		if h.dead:
			continue
		if ign.has(h):
			# desistiu desse por um tempo (nao conseguiu chegar nele)
			ign[h] = float(ign[h]) - dt
			if float(ign[h]) > 0.0 and h.reveal_t <= 0.0:
				continue
			ign.erase(h)
		var dist: float = h.global_position.distance_to(c.global_position)
		var vis: bool = dist < 16.0 and _los(c, h)
		var notice := false
		if vis:
			if h.disguise == "" or h.reveal_t > 0.0:
				notice = true
			elif h.wobble_t > 0.0 and heard.get(h, false):
				notice = true
			elif h.speed() > 0.5:
				watch[h] = float(watch.get(h, 0.0)) + dt
				if float(watch[h]) > 0.5:
					notice = true
			else:
				watch[h] = maxf(0.0, float(watch.get(h, 0.0)) - dt * 0.5)
		if notice:
			var cur = a["sus"]
			if cur == null or not is_instance_valid(cur) or cur.dead or dist < cur.global_position.distance_to(c.global_position) - 1.0:
				a["sus"] = h
				a["sus_lost"] = 0.0
				a["guess"] = null
		if a["sus"] == h and (vis or float(a["hot"]) > 0.0):
			a["sus_pos"] = h.global_position
			a["sus_lost"] = 0.0


func _new_waypoint(c, a: Dictionary, around) -> void:
	for attempt in 12:
		var p := _random_free_pos()
		if around != null:
			var ar: Vector3 = around
			p = ar + Vector3(randf_range(-2.5, 2.5), 0.0, randf_range(-2.5, 2.5))
		elif p.distance_to(c.global_position) < 5.0:
			continue
		var path := _path_to(c.global_position, p, false)
		if path.is_empty():
			continue
		a["path"] = path
		a["pi"] = 0
		a["mode"] = "anda"
		a["t"] = 12.0
		return
	a["mode"] = "olha"
	a["t"] = 0.5


# Chute: escolhe uma coisa por perto pra conferir no soco.
func _pick_guess(c, a: Dictionary) -> void:
	var hint = a["hint"]
	a["hint"] = null
	if hint != null and is_instance_valid(hint) and not hint.dead and hint.global_position.distance_to(c.global_position) < 4.5 and randf() < 0.4:
		a["guess"] = {"char": hint}
		a["guess_t"] = 6.0
		return
	var near: Array = []
	for p in props:
		var pp: Vector3 = p["pos"]
		if pp.distance_to(c.global_position) < 3.5:
			near.append({"prop": p})
	for h in hiders:
		if not h.dead and h.disguise != "" and h.global_position.distance_to(c.global_position) < 3.5:
			near.append({"char": h})
	if near.size() > 0:
		a["guess"] = near[randi() % near.size()]
		a["guess_t"] = 6.0


func _bot_hunter(c, delta: float) -> Dictionary:
	var out := _blank()
	var a: Dictionary = ai[c]
	if c.frozen:
		return out
	a["t"] = float(a["t"]) - delta
	a["punch_cd"] = float(a["punch_cd"]) - delta
	a["hot"] = float(a["hot"]) - delta
	a["sus_lost"] = float(a["sus_lost"]) + delta
	a["repath"] = float(a["repath"]) - delta
	if c.whistle_cd <= 0.0:
		out["whistle"] = true
	a["see_t"] = float(a["see_t"]) - delta
	if float(a["see_t"]) <= 0.0:
		a["see_t"] = 0.15
		_hunter_see(c, a, 0.15)
	var sus = a["sus"]
	if sus != null and (not is_instance_valid(sus) or sus.dead):
		sus = null
		a["sus"] = null
	# 1) tem suspeito: vai nele e bate
	if sus != null:
		var tp: Vector3 = a["sus_pos"]
		var d := _flat(tp - c.global_position)
		var gap: float = d.length() - sus.pick_r()
		if float(a["sus_lost"]) > 3.5 and (gap < 1.2 or float(a["sus_lost"]) > 9.0):
			a["sus"] = null
			a["mode"] = "olha"
			a["t"] = 0.4
		elif gap < 0.8 and float(a["sus_lost"]) < 0.6:
			out["aim"] = d.normalized()
			a["stuck_n"] = 0
			if float(a["punch_cd"]) <= 0.0 and c.state == "livre":
				out["punch"] = true
				a["punch_cd"] = randf_range(0.85, 1.35)
		else:
			if float(a["repath"]) <= 0.0:
				a["repath"] = 0.4
				a["path"] = _path_to(c.global_position, tp, false)
				a["pi"] = 0
			var mv := _follow(c, a)
			if mv == Vector2.ZERO and d.length() > 0.1:
				mv = Vector2(d.x, d.z).normalized()
			out["move"] = mv
			_stuck_check(c, a, delta, true)
			if a["stuck"]:
				a["stuck_n"] = int(a["stuck_n"]) + 1
				if int(a["stuck_n"]) >= 2:
					# nao tem como chegar: larga esse suspeito e volta pra ronda
					var ign: Dictionary = a["ign"]
					ign[sus] = 10.0
					a["sus"] = null
					a["stuck_n"] = 0
					_new_waypoint(c, a, null)
		return out
	# 2) chute em andamento
	var guess = a["guess"]
	if guess != null:
		var gd: Dictionary = guess
		a["guess_t"] = float(a["guess_t"]) - delta
		var gp := Vector3.ZERO
		var gr := 0.3
		var valid := true
		if gd.has("char"):
			var gc = gd["char"]
			if not is_instance_valid(gc) or gc.dead:
				valid = false
			else:
				gp = gc.global_position
				gr = gc.pick_r()
		else:
			var gprop: Dictionary = gd["prop"]
			gp = gprop["pos"]
			gr = gprop["r"]
		var d2 := _flat(gp - c.global_position)
		if not valid or float(a["guess_t"]) <= 0.0:
			a["guess"] = null
		elif d2.length() - gr < 0.75:
			out["aim"] = d2.normalized()
			if float(a["punch_cd"]) <= 0.0 and c.state == "livre":
				out["punch"] = true
				a["punch_cd"] = randf_range(0.9, 1.4)
				a["guess"] = null
				a["mode"] = "olha"
				a["t"] = 0.8
		else:
			if float(a["repath"]) <= 0.0:
				a["repath"] = 0.5
				a["path"] = _path_to(c.global_position, gp, false)
				a["pi"] = 0
			var mv2 := _follow(c, a)
			if mv2 == Vector2.ZERO:
				mv2 = Vector2(d2.x, d2.z).normalized()
			out["move"] = mv2
		return out
	# 3) ronda
	var mode: String = a["mode"]
	if mode == "anda":
		out["move"] = _follow(c, a)
		_stuck_check(c, a, delta, true)
		if a["stuck"]:
			# esbarrou em algo que nao estava no mapa: as vezes confere no soco
			if randf() < 0.5 and c.hp > 30.0:
				out["aim"] = c.facing
				out["punch"] = true
			_new_waypoint(c, a, null)
		elif _arrived(a) or float(a["t"]) <= 0.0:
			a["mode"] = "olha"
			a["t"] = randf_range(0.4, 1.0)
			var chance := 0.55 if a["hint"] != null else 0.22
			if c.hp > 40.0 and randf() < chance:
				_pick_guess(c, a)
	elif float(a["t"]) <= 0.0:
		_new_waypoint(c, a, null)
	return out


# ---------------------------------------------------------------- regras

func _score(from: Vector3, dir: Vector3, pos: Vector3, r: float, reach: float, min_dot: float) -> float:
	var d := _flat(pos - from)
	var dist := d.length()
	var gap := maxf(0.0, dist - r)
	if gap > reach:
		return 999.0
	var dot := 1.0
	if dist > 0.05:
		dot = dir.dot(d / dist)
	if dist > r + 0.2 and dot < min_dot:
		return 999.0
	return gap + (1.0 - dot) * 1.2


# Em que coisa a mira pega: {"prop": dic} ou {"char": boneco}; vazio = nada.
# Item real e gente disfarcada usam a mesma conta, entao a marca nao entrega ninguem.
func _pick(from: Vector3, dir: Vector3, reach: float, who, with_chars: bool, min_dot: float) -> Dictionary:
	var best := {}
	var best_s := 900.0
	for p in props:
		var pp: Vector3 = p["pos"]
		var pr: float = p["r"]
		var s := _score(from, dir, pp, pr, reach, min_dot)
		if s < best_s:
			best_s = s
			best = {"prop": p}
	if with_chars:
		for h in hiders:
			if h.dead or h == who:
				continue
			var s2 := _score(from, dir, h.global_position, h.pick_r(), reach, min_dot)
			if s2 < best_s:
				best_s = s2
				best = {"char": h}
	return best


# O alvo que a pessoa via marcado na tela dela, se ele for aceitavel daqui do host: tem que
# existir e estar ao alcance a partir de onde o boneco esta DE VERDADE (com uma folga pro
# atraso da rede). Fora disso devolve vazio e vale a mira calculada pelo host.
func _claimed(c, reach: float, with_chars: bool) -> Dictionary:
	if not inputs.has(c):
		return {}
	var io: Dictionary = inputs[c]
	var code := int(io["tgt"])
	if code < 0:
		return {}
	if code >= 1000:
		var ci := code - 1000
		if not with_chars or ci >= chars.size():
			return {}
		var t = chars[ci]
		if t == c or t.dead or t.role != "escondido":
			return {}
		if _flat(t.global_position - c.global_position).length() - t.pick_r() > reach:
			return {}
		return {"char": t}
	if code >= props.size():
		return {}
	var p: Dictionary = props[code]
	var pp: Vector3 = p["pos"]
	var pr: float = p["r"]
	if _flat(pp - c.global_position).length() - pr > reach:
		return {}
	return {"prop": p}


func _resolve_use(c) -> void:
	var aim: Vector3 = c.cmd["aim"]
	if aim.length() < 0.1:
		aim = c.facing
	var pk := _claimed(c, USE_REACH + 0.6, false)
	if pk.is_empty():
		pk = _pick(c.global_position, aim.normalized(), USE_REACH, c, false, -0.3)
	if pk.is_empty():
		return
	var p: Dictionary = pk["prop"]
	var type: String = p["type"]
	if c.disguise_as(type) and c == me:
		_play("pop", c.global_position, 1.1)


func _resolve_punch(h) -> void:
	var pk := _claimed(h, PUNCH_REACH + 0.5, true)
	if pk.is_empty():
		pk = _pick(h.global_position, h.facing, PUNCH_REACH, h, true, 0.3)
	if pk.is_empty():
		return
	if pk.has("char"):
		var t = pk["char"]
		if not t.receive_punch(h):
			return
		if t.dead:
			found += 1
			h.heal(KILL_HEAL)
		elif not t.human and ai.has(t):
			var ta: Dictionary = ai[t]
			ta["phase"] = "fuga"
		for o in hunters:
			if not o.dead and not o.human and ai.has(o) and (o == h or _los(o, t)):
				var oa: Dictionary = ai[o]
				oa["sus"] = t
				oa["sus_pos"] = t.global_position
				oa["sus_lost"] = 0.0
				oa["hot"] = 4.0
				oa["guess"] = null
		_emit("acerto", {"h": chars.find(h), "t": chars.find(t), "dead": t.dead})
	else:
		var p: Dictionary = pk["prop"]
		damages += 1
		h.damage(PROP_COST)
		_emit("dano", {"h": chars.find(h), "p": props.find(p), "dead": h.dead})


func _fx_acerto(a: Dictionary) -> void:
	var hi := int(a["h"])
	var ti := int(a["t"])
	if hi < 0 or ti < 0 or hi >= chars.size() or ti >= chars.size():
		return
	var h = chars[hi]
	var t = chars[ti]
	var at: Vector3 = t.global_position
	_ring(at + Vector3.UP * 0.6, null, 0.0, Color(0.95, 0.2, 0.15), 0.3, 1.6)
	if a["dead"]:
		if net_mode == "client":
			found += 1
			t.mark_dead()
		_play("grito", at, 0.9 + randf() * 0.3)
		_float_text("ITEM BAIXADO", at + Vector3.UP * 2.0, Color(1.0, 0.85, 0.1))
		_say("ITEM BAIXADO", "%s foi retirado do inventario pelo auditor %s." % [t.nome, h.nome], UI.INK, 2.4)
		_update_list()
	else:
		_play("ai", at, 0.9 + randf() * 0.3)
		_float_text("NAO CONSTA NO INVENTARIO!", at + Vector3.UP * 2.0, Color(1.0, 0.85, 0.1))
		if t == me:
			_say("VOCE FOI ENCONTRADO", "Corra: por uns segundos voce e mais rapido que o auditor.", UI.RED)
		elif h == _view_char():
			_say("NAO CONSTA!", "Item irregular localizado: nao esta no inventario. Confira de novo.")


func _fx_dano(a: Dictionary) -> void:
	var hi := int(a["h"])
	var pi := int(a["p"])
	if hi < 0 or pi < 0 or hi >= chars.size() or pi >= props.size():
		return
	var h = chars[hi]
	var p: Dictionary = props[pi]
	var pp: Vector3 = p["pos"]
	p["shake"] = 0.35
	if net_mode == "client":
		damages += 1
	_play("bonk", pp, 0.9 + randf() * 0.25)
	var top := Props.size(p["type"]).y
	_float_text("-%d  DANO AO PATRIMONIO" % int(PROP_COST), pp + Vector3.UP * (top + 0.5), Color(0.95, 0.25, 0.2))
	if a["dead"]:
		if net_mode == "client":
			h.mark_dead()
		_float_text("AUDITOR AFASTADO", h.global_position + Vector3.UP * 2.2, Color(0.95, 0.25, 0.2))
		_say("AUDITOR AFASTADO", "%s causou dano demais ao patrimonio." % h.nome, UI.RED, 2.4)
		_update_list()
	elif h == _view_char():
		_say("DANO AO PATRIMONIO", "Era um item de verdade: -%d de vida do auditor." % int(PROP_COST), UI.RED, 1.4)


func _do_whistle(h) -> void:
	for o in hunters:
		if o.human or not ai.has(o):
			continue
		var oa: Dictionary = ai[o]
		var heard := {}
		var unseen: Array = []
		for x in hiders:
			if x.dead:
				continue
			heard[x] = randf() < BOT_NOTICE and x.global_position.distance_to(o.global_position) < 11.0
			if not _los(o, x):
				unseen.append(x)
		oa["heard"] = heard
		# o que ele nao viu, ouviu mais ou menos de onde veio: vai conferir
		if oa["sus"] == null and unseen.size() > 0 and randf() < BOT_HEAR:
			var pickd = unseen[0]
			for u in unseen:
				if u.global_position.distance_to(o.global_position) < pickd.global_position.distance_to(o.global_position):
					pickd = u
			oa["hint"] = pickd
			oa["guess"] = null
			_new_waypoint(o, oa, pickd.global_position)
	var list: Array = []
	for x in hiders:
		if x.dead:
			continue
		x.wobble_t = CharScript.WOBBLE_TIME
		var xa: Dictionary = ai[x]
		list.append([chars.find(x), randf_range(0.05, 0.4), str(xa["sound"]), float(xa["pitch"])])
	_emit("apito", {"h": chars.find(h), "list": list})


# Apito em todas as telas: som e anel no auditor; cada escondido treme, faz barulho de onde
# esta (som 3D) e ganha anel e "!" (so aparece pra quem tem visao dele).
func _fx_apito(a: Dictionary) -> void:
	var hi := int(a["h"])
	if hi < 0 or hi >= chars.size():
		return
	var h = chars[hi]
	_play("apito", h.global_position + Vector3.UP * 1.5)
	_ring(h.global_position + Vector3.UP * 1.5, null, 0.0, Color(1.0, 1.0, 1.0), 0.3, 3.0)
	_say("APITO DE AUDITORIA!", "Todo item irregular treme e faz barulho.", UI.INK, 1.6)
	var list: Array = a["list"]
	for it in list:
		var xi := int(it[0])
		if xi < 0 or xi >= chars.size():
			continue
		var x = chars[xi]
		var delay := float(it[1])
		x.wobble_t = CharScript.WOBBLE_TIME
		pending_snd.append({"t": delay, "sound": str(it[2]), "char": x, "pitch": float(it[3])})
		for k in 3:
			_ring(Vector3.ZERO, x, delay + float(k) * 0.4, Color(1.0, 0.85, 0.1), 0.3, 1.5)
		_alert_mark(x, delay)


# ---------------------------------------------------------------- efeitos

# Texto que sobe no lugar do acontecimento. So aparece pra quem tem visao daquele ponto
# (parede e estante tampam) e some com a distancia, pra nao entregar acao longe.
func _float_text(text: String, at: Vector3, col: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = UI.font(true)
	l.font_size = 56
	l.fixed_size = true
	l.pixel_size = 0.00085
	l.outline_size = 14
	l.modulate = col
	l.outline_modulate = Color(0.05, 0.05, 0.07)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.position = at
	l.visible = false
	add_child(l)
	floaters.append({"node": l, "t": 0.0, "dur": 1.6, "follow": null, "src": Vector3(at.x, minf(at.y, 1.2), at.z)})


func _alert_mark(who, delay: float) -> void:
	var l := Label3D.new()
	l.text = "!"
	l.font_size = 96
	l.pixel_size = 0.006
	l.outline_size = 20
	l.modulate = Color(1.0, 0.85, 0.1)
	l.outline_modulate = Color(0.05, 0.05, 0.07)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.visible = false
	add_child(l)
	floaters.append({"node": l, "t": -delay, "dur": CharScript.WOBBLE_TIME - delay, "follow": who})


# Anel que abre (onda de som). follow = boneco que ele acompanha; delay = espera antes de aparecer.
func _ring(at: Vector3, follow, delay: float, col: Color, r0: float, r1: float) -> void:
	var tm := TorusMesh.new()
	tm.inner_radius = 0.84
	tm.outer_radius = 1.0
	tm.rings = 24
	tm.ring_segments = 5
	var mi := MeshInstance3D.new()
	mi.mesh = tm
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = at
	mi.visible = false
	add_child(mi)
	rings.append({"node": mi, "mat": m, "t": -delay, "dur": 0.55, "follow": follow, "r0": r0, "r1": r1, "col": col})


func _update_fx(delta: float) -> void:
	var keep: Array = []
	for f in floaters:
		var l: Label3D = f["node"]
		f["t"] = float(f["t"]) + delta
		if float(f["t"]) < 0.0:
			keep.append(f)
			continue
		var k := float(f["t"]) / float(f["dur"])
		var fw = f["follow"]
		var see := 1.0
		if fw == null:
			l.position.y += delta * 0.7
			var src: Vector3 = f["src"]
			var cp := cam.global_position
			var dist := cp.distance_to(src)
			see = clampf((FLOAT_FAR - dist) / 6.0, 0.0, 1.0)
			if see > 0.0:
				var fq := PhysicsRayQueryParameters3D.create(cp, src, CharScript.L_WORLD)
				if not get_world_3d().direct_space_state.intersect_ray(fq).is_empty():
					see = 0.0
			l.visible = see > 0.0
		elif is_instance_valid(fw):
			l.visible = not fw.dead
			l.position = fw.global_position + Vector3.UP * (fw.height() + 0.45 + absf(sin(float(f["t"]) * 12.0)) * 0.12)
		l.modulate.a = clampf((1.0 - k) * 3.0, 0.0, 1.0) * see
		l.outline_modulate.a = l.modulate.a
		if k >= 1.0:
			l.queue_free()
		else:
			keep.append(f)
	floaters = keep
	var keep_r: Array = []
	for r in rings:
		var mi: MeshInstance3D = r["node"]
		r["t"] = float(r["t"]) + delta
		var t: float = r["t"]
		if t < 0.0:
			keep_r.append(r)
			continue
		var k2 := t / float(r["dur"])
		if k2 >= 1.0:
			mi.queue_free()
			continue
		var fo = r["follow"]
		if fo != null and is_instance_valid(fo):
			mi.position = fo.global_position + Vector3.UP * (fo.height() * 0.5 + 0.1)
		mi.visible = true
		var rad := lerpf(float(r["r0"]), float(r["r1"]), k2)
		mi.scale = Vector3(rad, rad * 0.6, rad)
		var m: StandardMaterial3D = r["mat"]
		var col: Color = r["col"]
		col.a = 1.0 - k2 * k2
		m.albedo_color = col
		keep_r.append(r)
	rings = keep_r
	var keep_s: Array = []
	for s in pending_snd:
		s["t"] = float(s["t"]) - delta
		if float(s["t"]) > 0.0:
			keep_s.append(s)
			continue
		var ch = s["char"]
		if is_instance_valid(ch):
			_play(str(s["sound"]), ch.global_position + Vector3.UP * 0.5, float(s["pitch"]))
	pending_snd = keep_s
	for p in props:
		var sh: float = p["shake"]
		if sh <= 0.0:
			continue
		sh = maxf(0.0, sh - delta)
		p["shake"] = sh
		var vis: Node3D = p["vis"]
		vis.rotation = Vector3(sin(sh * 60.0) * 0.07, 0.0, sin(sh * 47.0) * 0.09) * (sh / 0.35)
		if sh <= 0.0:
			vis.rotation = Vector3.ZERO
	if flash_t > 0.0:
		flash_t -= delta
		if flash_t <= 0.0:
			say_big = ""
			UI.set_banner(banner, "", "")


# ---------------------------------------------------------------- laco

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and not event.echo and event.physical_keycode == KEY_B and not typing_ip:
		if event.pressed:
			if me != null and not me.dead and state != SETUP:
				wheel.open()
		elif wheel.visible:
			var pick: int = wheel.close()
			if pick >= 0 and me != null:
				if net_mode == "client":
					rpc_id(1, "net_emote_req", pick)
				else:
					_host_emote(chars.find(me), pick)
	if wheel.visible and (event is InputEventMouseMotion or event is InputEventMouseButton):
		if event is InputEventMouseMotion:
			wheel.feed(event.relative)
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		cam_yaw -= event.relative.x * 0.0032
		cam_pitch = clampf(cam_pitch + event.relative.y * 0.0026, -0.3, 1.25)
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_dist = maxf(2.2, cam_dist - 0.3)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_dist = minf(6.5, cam_dist + 0.3)
		elif event.button_index == MOUSE_BUTTON_LEFT and (state == HIDE or state == HUNT):
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not bots_only:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			elif me == null or me.dead:
				spec_i += 1
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.physical_keycode
		if key == KEY_ESCAPE:
			Engine.time_scale = 1.0
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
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
					_setup_text()
			elif key == KEY_TAB:
				if net_mode == "host":
					hunter_mode = 1 - hunter_mode
					_send_lobby()
				else:
					role_i = 1 - role_i
					_setup_text()
			elif key == KEY_ENTER or key == KEY_KP_ENTER:
				_start_round()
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
		elif state == END and key == KEY_R and net_mode != "client":
			_back_to_lobby()


func _physics_process(delta: float) -> void:
	_net_pump()
	state_t += delta
	clock += delta
	if state == SETUP:
		return
	_update_fx(delta)
	if net_mode == "client":
		_client_tick(delta)
		_update_hud()
		return
	match state:
		HIDE:
			_tick_chars(delta)
			if state_t >= HIDE_TIME:
				_begin_hunt()
		HUNT:
			_tick_chars(delta)
			_check_end()
		END:
			_tick_chars(delta)
	if net_mode == "host":
		_host_send()
	_update_hud()


func _tick_chars(delta: float) -> void:
	for c in chars:
		if state == END or c.dead:
			c.cmd = _blank()
		elif c == me:
			c.cmd = _cmd_from(c, _read_keys())
		elif c.human:
			var io: Dictionary = inputs[c]
			c.cmd = _cmd_from(c, [io["move"], io["bits"], io["yaw"], io["net_tgt"]])
		elif c.role == "cacador":
			c.cmd = _bot_hunter(c, delta)
		else:
			c.cmd = _bot_hider(c, delta)
		c.step(delta)
	for c in chars:
		if c.events.is_empty():
			continue
		var evs: Array = c.events.duplicate()
		c.events.clear()
		if state == END:
			continue
		for ev in evs:
			if ev == "soco":
				_resolve_punch(c)
			elif ev == "usar":
				_resolve_use(c)
			elif ev == "apito" and state == HUNT:
				_do_whistle(c)


# Quem a camera segue: voce; se voce saiu, alguem vivo (clique troca); so robos = o auditor.
func _view_char():
	if me != null and (not me.dead or state == END):
		return me
	var alive: Array = []
	for c in hunters:
		if not c.dead:
			alive.append(c)
	for c in hiders:
		if not c.dead:
			alive.append(c)
	if alive.is_empty():
		return chars[0] if chars.size() > 0 else null
	return alive[spec_i % alive.size()]


func _update_list() -> void:
	var s := "AUDITORIA\n"
	for h in hunters:
		s += "%s %s%s\n" % ["x" if h.dead else "  ", h.nome, "  (voce)" if h == me else ""]
	s += "VOLUNTARIOS\n"
	for h in hiders:
		s += "%s %s%s\n" % ["x" if h.dead else "  ", h.nome, "  (voce)" if h == me else ""]
	UI.set_sheet(sheet, s, 24.0)


func _update_hud() -> void:
	if state == SETUP or state == END:
		return
	for i in hunters.size():
		if i >= cards.size():
			break
		var h = hunters[i]
		var tag := "  (afastado)" if h.dead else ("  (voce)" if h == me else "")
		var nm := "%s%s" % [h.nome, tag]
		if cards[i]["name"].text != nm:
			cards[i]["name"].text = nm
		UI.set_bar(cards[i]["bar"], h.hp / CharScript.HUNTER_HP, UI.GREEN if h.hp > 35.0 else UI.RED)
	l_count.text = "ESCONDIDOS  %d / %d" % [_alive_hiders(), hiders.size()]
	var hunter_view: bool = me != null and me.role == "cacador"
	marker.visible = false
	my_target = -1
	var hint := ""
	if state == HIDE:
		var left := int(ceil(HIDE_TIME - state_t))
		l_timer.text = "%d" % left
		l_timer.add_theme_color_override("font_color", UI.WARN)
		if hunter_view:
			cover_root.visible = true
			sheet["root"].visible = false
			l_cover_n.text = "%d" % left
	else:
		var tl := maxf(0.0, ROUND_TIME - hunt_t)
		l_timer.text = "%d:%02d" % [int(tl) / 60, int(tl) % 60]
		l_timer.add_theme_color_override("font_color", UI.PAPER if tl > 20.0 else UI.RED)
	if me == null:
		_keys("robos" if net_mode != "client" else "assiste")
		_set_status("")
	elif me.dead:
		_keys("fora")
		var v = _view_char()
		var who := "" if v == null or v == me else "   -   ASSISTINDO: %s" % str(v.nome).to_upper()
		_set_status(("ITEM BAIXADO DO INVENTARIO" if me.role == "escondido" else "AFASTADO POR DANO AO PATRIMONIO") + who, UI.LIGHT)
	elif hunter_view:
		if state == HIDE:
			_keys("porta")
			_set_status("")
		else:
			_keys("cacador")
			if me.whistle_cd <= 0.0:
				_set_status("APITO PRONTO   -   CLIQUE DIREITO OU Q", UI.WARN)
			else:
				_set_status("APITO EM %d s" % int(ceil(me.whistle_cd)), UI.LIGHT)
			var pk := _pick(me.global_position, _cam_forward(), PUNCH_REACH, me, true, 0.3)
			_mark(pk)
			if not pk.is_empty():
				hint = "CLIQUE: CONFERIR NO SOCO"
	else:
		_keys("escondido")
		var dz := "A PE" if me.disguise == "" else Props.nome(me.disguise)
		var st := "DISFARCE: %s   -   TROCAS: %d   -   VIDA: %d / %d" % [dz, me.swaps, int(me.hp), CharScript.HIDER_HP]
		if state == HIDE:
			st = "O AUDITOR ENTRA EM %d s   -   DISFARCE: %s" % [int(ceil(HIDE_TIME - state_t)), dz]
		_set_status(st, UI.WARN if me.disguise == "" else UI.LIGHT)
		var can: bool = not me.disguised_once or me.swaps > 0
		if can:
			var pk2 := _pick(me.global_position, _cam_forward(), USE_REACH, me, false, -0.3)
			if not pk2.is_empty():
				var p: Dictionary = pk2["prop"]
				var type: String = p["type"]
				if type != me.disguise:
					_mark(pk2)
					hint = "E: VIRAR %s" % Props.nome(type)
		if me.wobble_t > 0.0:
			hint = "APITO! VOCE TREMEU E FEZ BARULHO"
	if l_hint.text != hint:
		l_hint.text = hint


func _mark(pk: Dictionary) -> void:
	if pk.is_empty():
		return
	var pos := Vector3.ZERO
	var r := 0.4
	if pk.has("char"):
		var c = pk["char"]
		pos = c.global_position
		r = c.pick_r()
		my_target = 1000 + chars.find(c)
	else:
		var p: Dictionary = pk["prop"]
		pos = p["pos"]
		r = p["r"]
		my_target = props.find(p)
	marker.visible = true
	marker.position = Vector3(pos.x, 0.03, pos.z)
	var rr := r + 0.25
	marker.scale = Vector3(rr, 0.12, rr)


func _unhide() -> void:
	if hidden_char != null and is_instance_valid(hidden_char):
		hidden_char.visible = true
	hidden_char = null


# Ate onde a camera pode ir nessa direcao sem entrar em parede, item ou gente.
func _cam_room(from: Vector3, dir: Vector3, want: float, skip: RID) -> float:
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * (want + 0.3), CharScript.L_WORLD | CharScript.L_PROPS | CharScript.L_CHARS | L_CAM)
	q.exclude = [skip]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return want
	var hp: Vector3 = hit["position"]
	return clampf(from.distance_to(hp) - 0.3, 0.25, want)


func _cam_dir(pitch: float) -> Vector3:
	return Vector3(sin(cam_yaw) * cos(pitch), sin(pitch), cos(cam_yaw) * cos(pitch))


func _process(delta: float) -> void:
	if state == SETUP:
		return
	# os corpos andam a 60 Hz: o desenho de cada um fica entre o passo anterior e o atual
	for c in chars:
		if is_instance_valid(c):
			c.smooth_visual()
	var v = _view_char()
	if v == null:
		return
	if me == null and bots_only:
		cam_yaw = lerp_angle(cam_yaw, atan2(-v.facing.x, -v.facing.z), clampf(delta * 2.0, 0.0, 1.0))
	var rid: RID = v.get_rid()
	# a camera segue a posicao desenhada (lisa), nao a do passo de fisica (aos degraus)
	var v_pos: Vector3 = v.smooth_visual()
	var head: Vector3 = v_pos + Vector3.UP * (1.6 if v.disguise == "" else v.height() + 0.45)
	if v.dead:
		head = v_pos + Vector3.UP * 0.8
	var focus := head
	if v.role == "cacador" and not v.dead:
		# camera por cima do ombro; o ombro nao pode entrar na estante do lado
		var side := Vector3(cos(cam_yaw), 0.0, -sin(cam_yaw))
		focus = head + side * minf(0.65, _cam_room(head, side, 0.65 + 0.2, rid) - 0.2)
	focus_s = focus_s.lerp(focus, clampf(delta * 16.0, 0.0, 1.0))
	# se atras esta apertado, a camera sobe (olha mais de cima) em vez de colar no boneco
	var want_lift := 0.0
	var best := -1.0
	for lift in [0.0, 0.2, 0.4, 0.6]:
		var p: float = minf(cam_pitch + lift, 1.4)
		var room := _cam_room(focus_s, _cam_dir(p), cam_dist, rid)
		if room >= minf(CAM_MIN, cam_dist):
			want_lift = p - cam_pitch
			best = room
			break
		if room > best + 0.15:
			best = room
			want_lift = p - cam_pitch
	if best < CAM_HIDE:
		want_lift = 0.0      # nao tem jeito: fica a visao de perto, reta, com o boneco escondido
	cam_lift = lerpf(cam_lift, want_lift, clampf(delta * 7.0, 0.0, 1.0))
	var dir := _cam_dir(minf(cam_pitch + cam_lift, 1.45))
	var room_now := _cam_room(focus_s, dir, cam_dist, rid)
	# encolhe na hora (nunca atravessa nada) e volta devagar
	cam_d = room_now if room_now < cam_d else lerpf(cam_d, room_now, clampf(delta * 6.0, 0.0, 1.0))
	cam.position = focus_s + dir * cam_d
	cam.look_at(focus_s, Vector3.UP)
	# colado demais: o proprio boneco some pra nao tampar a tela
	var too_close: bool = cam_d < CAM_HIDE and state != END
	if hidden_char != v:
		_unhide()
	if too_close:
		v.visible = false
		hidden_char = v
	elif hidden_char == v and cam_d > CAM_HIDE + 0.25:
		_unhide()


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
	last_hunters = []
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
	status = msg
	typing_ip = false
	_clear_round()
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
	# no meio da rodada um robo assume o boneco de quem caiu
	if peer_slot.has(id):
		var k: int = peer_slot[id]
		peer_slot.erase(id)
		if k < chars.size():
			var c = chars[k]
			c.human = false
			var na := _new_ai(c, k)
			if c.role == "escondido" and c.disguise != "":
				na["phase"] = "parado"
				na["t"] = randf_range(8.0, 20.0)
			ai[c] = na
			inputs[c] = {"move": Vector2.ZERO, "bits": 0, "yaw": 0.0, "held": 0, "tgt": -1, "net_tgt": -1}
		if k < roster.size():
			roster[k]["peer"] = 0
	_send_lobby()


func _send_lobby() -> void:
	lobby_names = []
	for l in lobby:
		lobby_names.append(str(l["name"]))
	lobby_seats = _seats()
	lobby_playing = state != SETUP
	lobby_mode = hunter_mode
	if net_mode == "host":
		for l in lobby:
			if int(l["peer"]) != 1:
				rpc_id(int(l["peer"]), "net_lobby", lobby_names, lobby_seats, lobby_playing, lobby_mode)
	_setup_text()


func _back_to_lobby() -> void:
	if net_mode == "host":
		rpc("net_to_lobby")
	_clear_round()
	_show_setup()
	if net_mode == "host":
		_send_lobby()


func _client_to_lobby() -> void:
	_clear_round()
	_show_setup()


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
	if state == HIDE or state == HUNT:
		# rodada andando: ele assiste e entra na proxima
		rpc_id(id, "net_start", round_info, {"state": state})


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
func net_lobby(names: Array, seats: int, playing: bool, mode: int) -> void:
	if net_mode != "client":
		return
	lobby_names = names
	lobby_seats = seats
	lobby_playing = playing
	lobby_mode = mode
	_setup_text()


@rpc("authority", "call_remote", "reliable")
func net_to_lobby() -> void:
	if net_mode == "client":
		_lagged(_client_to_lobby)


# ---------------------------------------------------------------- rede: rodada

@rpc("authority", "call_remote", "reliable")
func net_start(info: Dictionary, sync: Dictionary) -> void:
	if net_mode == "client":
		_lagged(_build_round.bind(info, sync))


@rpc("authority", "call_remote", "reliable")
func net_fx(kind: String, a: Dictionary) -> void:
	if net_mode == "client":
		_lagged(_client_fx.bind(kind, a))


func _client_fx(kind: String, a: Dictionary) -> void:
	if chars.is_empty() or state == SETUP:
		return      # ainda na sala de espera
	_apply_fx(kind, a)


@rpc("any_peer", "call_remote", "reliable")
func net_emote_req(k: int) -> void:
	if net_mode == "host" and peer_slot.has(multiplayer.get_remote_sender_id()):
		_lagged(_host_emote.bind(int(peer_slot[multiplayer.get_remote_sender_id()]), k))


# O cliente manda o que esta apertado, o giro da camera e o alvo marcado; o host guarda e usa no proximo passo.
@rpc("any_peer", "call_remote", "unreliable_ordered")
func net_cmd(mv: Vector2, bits: int, yaw: float, tgt: int) -> void:
	if net_mode != "host":
		return
	_lagged(_host_cmd.bind(multiplayer.get_remote_sender_id(), mv, bits, yaw, tgt))


func _host_cmd(id: int, mv: Vector2, bits: int, yaw: float, tgt: int) -> void:
	if not peer_slot.has(id):
		return
	var k: int = peer_slot[id]
	if k < chars.size() and is_finite(yaw) and mv.is_finite():
		var io: Dictionary = inputs[chars[k]]
		io["move"] = mv.limit_length(1.0)
		io["bits"] = bits & 31
		io["yaw"] = yaw
		io["net_tgt"] = tgt


func _host_send() -> void:
	net_tick += 1
	if net_tick % SNAP_EVERY == 0:
		var data := _encode()
		snap_bytes = data.size()
		rpc("net_snap", data)


# Retrato do estado: 8 bytes de cabecalho + 13 por boneco.
# Posicao em centimetros (s16), giro em 1/65536 de volta, tempos e vida em 1 byte.
func _encode() -> PackedByteArray:
	var n := chars.size()
	var b := PackedByteArray()
	b.resize(SNAP_HEAD + n * SNAP_CHAR)
	snap_seq = (snap_seq + 1) & 0xFFFF
	b[0] = state
	b[1] = n
	b.encode_u16(2, int(clampf(state_t if state != HUNT else hunt_t, 0.0, 650.0) * 100.0))
	b.encode_u16(4, snap_seq)
	b[6] = clampi(found, 0, 255)
	b[7] = clampi(damages, 0, 255)
	var o := SNAP_HEAD
	for c in chars:
		var f := 0
		if not c.dead:
			f |= 128
		if c.is_on_floor():
			f |= 64
		if c.reveal_t > 0.0:
			f |= 32
		if c.wobble_t > 0.0:
			f |= 16
		if c.at_rest():
			f |= 8
		f |= 2 if c.state == "ko" else (1 if c.state == "soco" else (3 if c.state == "desliza" else 0))
		b[o] = f
		b.encode_s16(o + 1, clampi(roundi(c.position.x * 100.0), -32000, 32000))
		b.encode_s16(o + 3, clampi(roundi(c.position.y * 100.0), -32000, 32000))
		b.encode_s16(o + 5, clampi(roundi(c.position.z * 100.0), -32000, 32000))
		b.encode_u16(o + 7, roundi(wrapf(c.rotation.y, 0.0, TAU) / TAU * 65536.0) & 0xFFFF)
		b[o + 9] = (Props.TYPES.find(c.disguise) + 1) | (clampi(c.swaps, 0, 3) << 4)
		b[o + 10] = clampi(roundi(c.hp), 0, 255)
		b[o + 11] = clampi(int(ceil(c.whistle_cd * 10.0)), 0, 255)
		b[o + 12] = clampi(int(c.st * 50.0), 0, 255)
		o += SNAP_CHAR
	return b


@rpc("authority", "call_remote", "unreliable_ordered")
func net_snap(data: PackedByteArray) -> void:
	if net_mode == "client":
		_lagged(_client_snap.bind(data))


func _client_snap(b: PackedByteArray) -> void:
	if state == SETUP or b.size() < SNAP_HEAD:
		return
	var n := int(b[1])
	if n != chars.size() or b.size() != SNAP_HEAD + n * SNAP_CHAR:
		return
	snap_bytes = b.size()
	snap_count += 1
	var t := float(b.decode_u16(2)) / 100.0
	if int(b[0]) == state:
		if state == HUNT:
			hunt_t = t
		elif state == HIDE:
			state_t = t
	found = int(b[6])
	damages = int(b[7])
	var dt := clampf(clock - last_snap_clock, 0.01, 0.2)
	last_snap_clock = clock
	var o := SNAP_HEAD
	var was := "" if me == null else str(me.disguise)
	for c in chars:
		var f := int(b[o])
		var pos := Vector3(float(b.decode_s16(o + 1)), float(b.decode_s16(o + 3)), float(b.decode_s16(o + 5))) * 0.01
		var ti := (int(b[o + 9]) & 15) - 1
		var type := "" if ti < 0 or ti >= Props.TYPES.size() else str(Props.TYPES[ti])
		var was_dead: bool = c.dead
		c.net_apply(f, pos, float(b.decode_u16(o + 7)) / 65536.0 * TAU, float(b[o + 12]) / 50.0, type,
			float(b[o + 10]), (int(b[o + 9]) >> 4) & 3, float(b[o + 11]) / 10.0, dt)
		if c.dead and not was_dead:
			_update_list()
		o += SNAP_CHAR
	if me != null and me.disguise != was and me.disguise != "" and state != END:
		_play("pop", me.global_position, 1.1)


# Cliente: nao simula nada. Puxa os bonecos pro ultimo retrato e manda o teclado e a mira.
func _client_tick(delta: float) -> void:
	if state == HUNT:
		hunt_t += delta
	for c in chars:
		c.puppet_step(delta)
	if me != null and not me.dead and (state == HIDE or state == HUNT):
		var k := _read_keys()
		var mv: Vector2 = k[0]
		rpc_id(1, "net_cmd", mv, int(k[1]), float(k[2]), int(k[3]) if k.size() > 3 else -1)
