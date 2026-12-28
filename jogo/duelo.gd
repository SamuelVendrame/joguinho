extends Node3D
# Duelo: campeonato mata-mata numa ilha, um duelo por vez. Sozinho contra robos ou em rede.
# Quem luta ve em primeira pessoa; quem espera ou foi eliminado ve de cima e joga objeto na ilha.
# Soco, parry e rasteira estao em lutador.gd; o boneco em voluntario.gd.
#
# Rede (igual a corrida e as cadeiras: ENet, host manda em tudo, porta 24565): o host simula
# os dois lutadores, a ilha e os objetos. O cliente so manda o que esta apertando e pra onde
# olha (net_cmd) e desenha o que chega: retrato ~30x por segundo (net_snap, sem garantia) e os
# avisos que nao podem se perder (net_start, net_duel, net_fight, net_result, net_champ,
# net_throw, net_act).

const LutScript = preload("res://lutador.gd")
const EmoteWheel = preload("res://emotes.gd")
const FpArms = preload("res://fparms.gd")
const VolScript = preload("res://voluntario.gd")
const Roupas = preload("res://roupas.gd")
const Estilo = preload("res://estilo.gd")
const HudScript = preload("res://hud.gd")
const UI = preload("res://ui.gd")

# ---- Primeira pessoa (quem esta lutando ve pelos olhos do boneco) ----
const MOUSE_SENS := 0.0026     # radianos por pixel de mouse
const PITCH_MAX := 1.22        # limite de olhar pra cima/baixo (~70 graus)
const FP_FOV := 90.0           # aberto: a luta e colada (menos de 1 m) e os bracos precisam caber na tela
const FP_EYE := 1.66           # altura dos olhos em pe
const FP_AHEAD := 0.08         # um tico na frente do eixo do corpo
const FP_PITCH := -0.18        # olhar inicial, levemente pra baixo
const OVER_FOV := 46.0         # camera de cima (plateia)

const ISLAND_R := 7.0
const MIN_R := 2.2
const SHRINK_START := 40.0     # a ilha comeca a encolher (s)
const DUEL_TIME := 60.0        # teto do duelo: aqui a ilha ja esta no minimo
const FALL_Y := -3.0
const THROW_CD := 2.0
const SIZES := [2, 4, 8, 16]
const NAMES := ["Jorge", "Marta", "Cleber", "Sueli", "Edson", "Rita", "Valdir", "Neide", "Odair", "Ivone",
	"Gilson", "Dirce", "Nelson", "Zuleica", "Ademir", "Solange", "Lourival", "Marlene"]
const WINGS := [Color(0.24, 0.55, 0.95), Color(0.84, 0.2, 0.42), Color(0.18, 0.66, 0.43), Color(0.56, 0.36, 0.88),
	Color(0.95, 0.76, 0.11), Color(0.1, 0.72, 0.75), Color(0.93, 0.93, 0.9), Color(0.35, 0.38, 0.45)]
const SKINS := [Color(0.94, 0.82, 0.72), Color(0.89, 0.79, 0.68), Color(0.84, 0.67, 0.53), Color(0.79, 0.6, 0.45),
	Color(0.54, 0.35, 0.24), Color(0.36, 0.23, 0.15)]
const HAIRS := [Color(0.11, 0.11, 0.12), Color(0.29, 0.17, 0.09), Color(0.42, 0.29, 0.17), Color(0.7, 0.26, 0.12),
	Color(0.85, 0.7, 0.29), Color(0.73, 0.73, 0.71)]
const STYLES := ["curto", "curto", "comprido", "coque", "careca"]
const NET_VERSION := 6         # muda quando o formato da rede muda; versoes diferentes nao jogam juntas
const NET_PORT := 24565        # a mesma porta da corrida e das cadeiras
const MAX_CLIENTS := 15
const SNAP_EVERY := 2          # um retrato a cada N passos de fisica (60 / 2 = 30 por segundo)
const PING_EVERY := 30         # o host mede o atraso de cada cliente a cada N passos
const GRACE_MAX := 0.12        # teto da folga de parry pra quem defende de longe (s)
const STATES := ["livre", "soco", "parry", "rasteira", "levanta", "atordoado", "caido", "ko", "voadora", "pouso", "pisao"]

enum { SETUP, INTRO, FIGHT, RESULT, CHAMP }

var state := SETUP
var state_t := 0.0
var size_i := 2
var entrants: Array = []       # {name, cfg, peer, human, alive, crowd, slot, held, net_move, net_held, net_yaw, throw_cd}
var net_mode := "local"        # "local", "host" ou "client"
var port := NET_PORT
var net_version_n := NET_VERSION
var bots_only := false         # teste: ninguem no teclado deste processo
var fixed_order := false       # teste: nao embaralha a chave (gente primeiro, na ordem em que entrou)
var parry_comp := 1.0          # folga de parry = essa fracao do vai-e-volta do cliente (0 desliga; ver GRACE_MAX)
var lobby: Array = []          # host: {peer, name} de quem esta na sala (ele incluso)
var lobby_names: Array = []
var lobby_seats := 8
var lobby_playing := false
var status := ""
var roster: Array = []         # {name, peer, cfg} do campeonato atual
var peer_slot := {}            # host: peer -> indice em entrants
var rtt := {}                  # host: peer -> vai-e-volta medido (s)
var round_count := 0
var net_tick := 0
var snap_now := false
var snap_bytes := 0
var snap_count := 0
var last_snap_ms := 0
var seen := {}                 # host: ultimo estado de cada lutador que foi avisado
var debug_lag := 0.0           # teste: atrasa tudo que chega pela rede (s)
var lag_q: Array = []
var test_keys = null           # teste: [Vector2, bits, olhar] no lugar do teclado e do mouse
var debug_events := false      # teste: guarda em ev_log o que aconteceu com cada lutador
var ev_log: Array = []
var typing_ip := false
var champ_text := ""
var look_yaw := 0.0            # pra onde o jogador daqui esta olhando (primeira pessoa)
var look_pitch := FP_PITCH
var fp_on := false
var fp_eye := Vector3.ZERO
var fp_roll := 0.0
var fp_h := 1.66
var fp_dip := 0.0
var fp_bob := 0.0
var fp_step := 0.0
var fp_kick := 0.0
var fp_kick_side := 1.0
var fp_state := ""
var fp_was_floor := true
var fp_last_look := Vector2.ZERO
# O corpo anda no passo de fisica (60 Hz) e a camera e desenhada na taxa do monitor: guarda a
# posicao do corpo nos dois ultimos passos e desenha no meio do caminho entre eles.
var fp_p0 := Vector3.ZERO
var fp_p1 := Vector3.ZERO
var fp_tick := -1
var fp_h_v := 0.0              # velocidade da altura dos olhos (mola: agacha e levanta sem estalo)
var fp_fall := 0.0             # velocidade vertical do corpo no ar, pra medir o tranco do pouso
var fp_sway := 0.0             # balanco lateral do passo
var fp_kick_s := 0.0           # tranco de apanhar ja amaciado
var smooth := {}               # lutador -> [posicao no passo anterior, no atual, numero do passo]
var fp_arms: Node3D = null     # bracos e pernas da primeira pessoa (filho da camera)
var hit_flash := 0.0
var hit_rect: ColorRect = null
var fp_out := false            # dancando: a camera sai dos olhos e mostra o proprio boneco de frente
var wheel: Control = null
var cross: Control
var round_list: Array = []
var winners: Array = []
var duel_i := 0
var duel_n := 0
var fa = null
var fb = null
var ia := -1
var ib := -1
var human_i := -1
var fight_t := 0.0
var end_wait := 0.0
var death := {}
var ai := {}
var thrown: Array = []
var throw_cd := 0.0
var bot_throw := 2.0
var radius := ISLAND_R

var cam: Camera3D
var island_shape: CylinderShape3D
var island_vis: Node3D
var reticle: MeshInstance3D
var crowd_root: Node3D
var l_round: Label
var l_timer: Label
var timer_root: Control
var cards: Array = []          # crachas dos dois lutadores (UI.card)
var banner: Dictionary
var stamp: Dictionary
var sheet: Dictionary
var keys_bar: Control
var keys_mode := ""
var setup_root: Control
var sizes_root: Control
var modes_root: Control
var ip_root: Control
var ip_box: LineEdit
var f_sizes: Label
var f_head: Label
var f_body: Label
var f_status: Label
var size_boxes: Array = []


func _ready() -> void:
	randomize()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_world()
	_build_hud()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_lost)
	add_child(preload("res://sons_luta.gd").new())      # sons: o no observa a luta sozinho (ver sons_luta.gd)
	_show_setup()


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# fecha a sala ao sair da cena, senao os outros modos nao conseguem abrir a deles depois
	if net_mode != "local":
		multiplayer.multiplayer_peer = null


# ---------------------------------------------------------------- mundo

func _build_world() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, -28.0, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0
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

	cam = Camera3D.new()
	cam.fov = 46.0
	cam.near = 0.04
	cam.position = Vector3(0.0, 6.4, 9.6)
	add_child(cam)
	cam.look_at(Vector3(0.0, 0.8, 0.0), Vector3.UP)
	cam.current = true

	# ilha: o chao de verdade e um cilindro que encolhe; o visual acompanha por escala
	var body := StaticBody3D.new()
	add_child(body)
	island_shape = CylinderShape3D.new()
	island_shape.radius = ISLAND_R
	island_shape.height = 1.0
	var cs := CollisionShape3D.new()
	cs.shape = island_shape
	cs.position.y = -0.5
	body.add_child(cs)
	island_vis = Node3D.new()
	add_child(island_vis)
	_cyl(island_vis, ISLAND_R, ISLAND_R, 1.0, Color(0.56, 0.59, 0.64), Vector3(0.0, -0.5, 0.0), Estilo.W_BIG, true)
	_cyl(island_vis, ISLAND_R * 0.86, ISLAND_R * 0.6, 14.0, Color(0.33, 0.35, 0.4), Vector3(0.0, -8.0, 0.0), 0.0, true)
	var ring := TorusMesh.new()
	ring.inner_radius = ISLAND_R - 0.35
	ring.outer_radius = ISLAND_R - 0.05
	var rm := MeshInstance3D.new()
	rm.mesh = ring
	rm.material_override = Estilo.toon(Color(0.95, 0.76, 0.11))
	rm.scale.y = 0.06
	rm.position.y = 0.01
	island_vis.add_child(rm)
	var dot := _cyl(island_vis, 0.5, 0.5, 0.02, Color(0.95, 0.4, 0.11), Vector3(0.0, 0.005, 0.0), 0.0, true)
	dot.name = "Centro"
	# fundo do poco
	_cyl(self, 70.0, 70.0, 1.0, Color(0.12, 0.13, 0.16), Vector3(0.0, -15.0, 0.0), 0.0, true)

	crowd_root = Node3D.new()
	add_child(crowd_root)
	var rt := TorusMesh.new()
	rt.inner_radius = 0.55
	rt.outer_radius = 0.7
	reticle = MeshInstance3D.new()
	reticle.mesh = rt
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.9, 0.15, 0.1)
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	reticle.material_override = rmat
	reticle.scale.y = 0.1
	reticle.visible = false
	add_child(reticle)


func _cyl(parent: Node3D, r_top: float, r_bottom: float, h: float, col: Color, pos: Vector3, outline_w: float, shadows: bool) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r_top
	mesh.bottom_radius = r_bottom
	mesh.height = h
	mesh.radial_segments = 14 if maxf(r_top, r_bottom) < 1.0 else 40
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Estilo.toon(col, shadows)
	mi.position = pos
	parent.add_child(mi)
	if outline_w > 0.0:
		Estilo.outline(mi, outline_w)
	return mi


# ---------------------------------------------------------------- tela

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	UI.hazard(layer, Vector2(0.0, 0.0), Vector2(1280.0, 8.0))
	cards.append(UI.card(layer, Vector2(28.0, 26.0), Vector2(390.0, 70.0), "", UI.ORANGE, true, false))
	cards.append(UI.card(layer, Vector2(862.0, 26.0), Vector2(390.0, 70.0), "", UI.ORANGE, true, true))
	l_round = UI.chip(layer, "", Vector2(440.0, 22.0), Vector2(400.0, 30.0), 18, UI.WARN)
	timer_root = Control.new()
	timer_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(timer_root)
	l_timer = UI.chip(timer_root, "", Vector2(590.0, 58.0), Vector2(100.0, 50.0), 36, UI.PAPER)
	sheet = UI.sheet(layer, Vector2(1016.0, 116.0), Vector2(236.0, 420.0), "CHAVE")
	banner = UI.banner(layer, 250.0)
	stamp = UI.stamp(layer, Vector2(640.0, 170.0))
	keys_bar = UI.keys(layer, [])
	# mira da primeira pessoa
	cross = _group(layer)
	var dot_back := ColorRect.new()
	dot_back.color = UI.INK
	dot_back.position = Vector2(636.0, 356.0)
	dot_back.size = Vector2(8.0, 8.0)
	dot_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cross.add_child(dot_back)
	var dot_in := ColorRect.new()
	dot_in.color = UI.PAPER
	dot_in.position = Vector2(638.0, 358.0)
	dot_in.size = Vector2(4.0, 4.0)
	dot_in.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cross.add_child(dot_in)
	cross.visible = false
	# clarao vermelho de quando apanha (so na primeira pessoa)
	hit_rect = ColorRect.new()
	hit_rect.color = Color(0.85, 0.08, 0.05, 0.0)
	hit_rect.size = Vector2(1280.0, 720.0)
	hit_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hit_rect.visible = false
	layer.add_child(hit_rect)
	layer.move_child(hit_rect, 0)
	wheel = EmoteWheel.new()
	layer.add_child(wheel)
	# formulario da tela inicial / sala de espera
	var center := HORIZONTAL_ALIGNMENT_CENTER
	setup_root = _group(layer)
	UI.panel(setup_root, Vector2(230.0, 96.0), Vector2(820.0, 484.0), "paper")
	UI.hazard(setup_root, Vector2(232.0, 98.0), Vector2(816.0, 10.0))
	UI.text(setup_root, "PROPOSTA 0519  -  EM HOMOLOGACAO", Vector2(260.0, 122.0), Vector2(760.0, 26.0), 17, UI.MUTED)
	UI.text(setup_root, "RESOLUCAO DE CONFLITOS", Vector2(260.0, 140.0), Vector2(760.0, 64.0), 54, UI.INK)
	var d := UI.text(setup_root, "Combate individual em plataforma elevada, um duelo por vez, em primeira pessoa. Quem cair ou zerar a vida e eliminado e passa a jogar objetos da plateia. Soco ganha da rasteira. Parry ganha do soco. Rasteira ganha do parry.",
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
		var cw := 74.0 if i == 0 else 40.0
		UI.panel(modes_root, pos2, Vector2(244.0, 64.0), "line")
		var cap := UI.panel(modes_root, pos2 + Vector2(10.0, 14.0), Vector2(cw, 36.0), "line")
		cap.add_theme_stylebox_override("panel", UI.box(UI.INK, UI.INK, 2, 4))
		UI.text(modes_root, str(modes[i][0]), pos2 + Vector2(10.0, 14.0), Vector2(cw, 36.0), 18, UI.PAPER, center)
		UI.text(modes_root, str(modes[i][1]), pos2 + Vector2(cw + 20.0, 0.0), Vector2(224.0 - cw - 20.0, 64.0), 18, UI.INK)
	f_head = UI.text(setup_root, "", Vector2(260.0, 292.0), Vector2(760.0, 30.0), 22, UI.INK)
	f_body = UI.text(setup_root, "", Vector2(260.0, 326.0), Vector2(760.0, 150.0), 19, UI.INK, HORIZONTAL_ALIGNMENT_LEFT, false)
	UI.wrap_text(f_body, Vector2(760.0, 150.0))
	f_status = UI.text(setup_root, "", Vector2(260.0, 524.0), Vector2(760.0, 50.0), 18, UI.RED)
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


# Um no vazio pra poder esconder varias pecas do kit de uma vez.
func _group(parent: Node) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c


func _say(big: String, sub: String = "", col: Color = UI.INK) -> void:
	UI.set_banner(banner, big, sub, col)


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
		"luta":
			items = [["CLIQUE", "soco (no caido: pisao)"], ["CLIQUE DIR", "parry / segura: guarda"], ["SHIFT", "desliza"], ["ESPACO", "pulo"], ["PULO+CLIQUE", "voadora"], ["B", "emotes"]]
		"fora":
			items = [["CLIQUE", "joga um objeto na ilha"], ["B", "emotes"], ["F", "acelera"], ["ESC", "sai"]]
		"fora_net":
			items = [["CLIQUE", "joga um objeto na ilha"], ["B", "emotes"], ["ESC", "sai da sala"]]
		"espera":
			items = [["", "Aguardando sua vez."], ["B", "emotes"], ["F", "acelera os duelos dos outros"], ["ESC", "sai"]]
		"espera_net":
			items = [["", "Aguardando sua vez."], ["B", "emotes"], ["ESC", "sai da sala"]]
		"demo":
			items = [["", "Demonstracao: so robos."], ["ESC", "sai"]]
		"assiste":
			items = [["", "Assistindo. Voce entra no proximo campeonato."], ["ESC", "sai da sala"]]
		"fim":
			items = [["R", "joga de novo"], ["ESC", "volta pro menu"]]
		"fim_host":
			items = [["R", "volta pra sala com todo mundo"], ["ESC", "fecha a sala"]]
		"fim_client":
			items = [["", "Aguardando o host voltar pra sala."], ["ESC", "sai da sala"]]
	UI.set_keys(keys_bar, items)


func _hud_fight(on: bool) -> void:
	for c in cards:
		c["root"].visible = on
	timer_root.visible = on


func _show_setup() -> void:
	state = SETUP
	state_t = 0.0
	Engine.time_scale = 1.0
	_clear_match()
	_hud_fight(false)
	reticle.visible = false
	UI.set_stamp(stamp, "")
	champ_text = ""
	_say("", "")
	sheet["root"].visible = false
	_setup_text()


func _clear_match() -> void:
	for f in [fa, fb]:
		if f != null and is_instance_valid(f):
			f.queue_free()
	fa = null
	fb = null
	ia = -1
	ib = -1
	for c in crowd_root.get_children():
		c.queue_free()
	for t in thrown:
		if is_instance_valid(t["node"]):
			t["node"].queue_free()
	thrown.clear()
	entrants.clear()
	peer_slot.clear()
	seen.clear()
	human_i = -1
	radius = ISLAND_R
	_set_radius(radius)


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
			marked = SIZES.find(seats)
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
			f_head.text = "CAMPEONATO EM ANDAMENTO. VOCE ENTRA NO PROXIMO." if lobby_playing else "CONECTADO. AGUARDANDO O HOST COMECAR."
			f_body.text = "Na sala (%d): %s\n\nLugares: %d (robos completam)" % [lobby_names.size(), ", ".join(lobby_names), lobby_seats]
		_keys("client")
	elif typing_ip:
		l_round.text = "CONECTAR NUMA SALA"
		f_head.text = "CONECTAR NUMA SALA"
		f_body.text = "Digite o IP do host (o do Radmin) e aperte ENTER."
		_keys("ip")
	else:
		l_round.text = "DUELO"
		sizes_root.visible = true
		modes_root.visible = true
		f_sizes.text = "VOLUNTARIOS"
		_keys("setup")
	for i in size_boxes.size():
		var on: bool = i == marked
		size_boxes[i].add_theme_stylebox_override("panel", UI.box(UI.WARN if on else Color(0, 0, 0, 0), UI.INK, 4 if on else 2, 3))


# Lugares do campeonato: o escolhido, ou o proximo tamanho em que caiba todo mundo da sala.
func _seats() -> int:
	var n: int = SIZES[size_i]
	for sz in SIZES:
		if n < lobby.size() and int(sz) >= lobby.size():
			n = int(sz)
	return maxi(n, lobby.size())


# ---------------------------------------------------------------- campeonato

func _random_cfg(i: int, detail: bool) -> Dictionary:
	return {
		"skin": SKINS[randi() % SKINS.size()], "hair": HAIRS[randi() % HAIRS.size()], "wing": WINGS[i % WINGS.size()],
		"hair_style": STYLES[randi() % STYLES.size()], "number": "%04d" % (randi() % 10000),
		"mustache": randf() < 0.2, "glasses": randf() < 0.2, "detail": detail,
	}


func _my_id() -> int:
	return 1 if net_mode == "local" else multiplayer.get_unique_id()


# Host (ou jogo sozinho): monta a chave. Gente e robos embaralhados; robos completam os lugares.
func _start_tournament() -> void:
	if net_mode == "client":
		return
	typing_ip = false
	var humans: Array = []
	if net_mode == "host":
		humans = lobby.duplicate()
	elif not bots_only:
		humans.append({"peer": 1, "name": str(HudScript.saved_name())})
	var n := maxi(SIZES[size_i], humans.size())
	if net_mode == "host":
		n = _seats()
	var names := NAMES.duplicate()
	names.shuffle()
	var list: Array = []
	for i in n:
		if i < humans.size():
			list.append({"name": str(humans[i]["name"]), "peer": int(humans[i]["peer"])})
		else:
			list.append({"name": str(names[i % names.size()]), "peer": 0})
	if not fixed_order:
		list.shuffle()
	for i in n:
		var cfg := _random_cfg(i, false)
		cfg["name"] = list[i]["name"]
		Roupas.veste(cfg, int(list[i]["peer"]))
		list[i]["cfg"] = cfg
	_build_tournament(list, {})
	if net_mode == "host":
		rpc("net_start", list, {})
		_send_lobby()
	round_list = []
	for i in n:
		round_list.append(i)
	winners = []
	duel_i = 0
	duel_n = 0
	_next_duel()


# Monta a plateia e a chave a partir da lista. Roda igual no host e no cliente.
# sync so vem pra quem entrou com o campeonato andando.
func _build_tournament(list: Array, sync: Dictionary) -> void:
	_clear_match()
	roster = list
	var n := list.size()
	var me := _my_id()
	for i in n:
		var r: Dictionary = list[i]
		var cfg: Dictionary = r["cfg"]
		var peer := int(r["peer"])
		# lugar na plateia: arco do lado de la da ilha, em duas fileiras
		var a := deg_to_rad(lerpf(205.0, 335.0, (i + 0.5) / float(n)))
		var rr := 9.6 + (i % 2) * 1.7
		var slot := Vector3(cos(a) * rr, -0.3 + (i % 2) * 0.9, sin(a) * rr)
		_cyl(crowd_root, 0.6, 0.6, 6.0, Color(0.4, 0.42, 0.48), slot + Vector3(0.0, -3.0, 0.0), 0.0, true)
		var m = VolScript.new()
		crowd_root.add_child(m)
		m.build(cfg)
		m.position = slot
		m.rotation.y = atan2(-slot.x, -slot.z)
		var mine := peer == me and peer != 0 and not bots_only
		if mine:
			human_i = i
		if peer != 0:
			peer_slot[peer] = i
		entrants.append({"name": str(r["name"]), "cfg": cfg, "peer": peer, "human": mine, "alive": true, "crowd": m, "slot": slot,
			"held": 0, "net_move": Vector2.ZERO, "net_held": 0, "net_yaw": 0.0, "throw_cd": 0.0, "emote": "", "emote_t": 0.0})
	_say("", "")
	UI.set_stamp(stamp, "")
	champ_text = ""
	setup_root.visible = false
	sheet["root"].visible = true
	keys_mode = ""
	state = INTRO
	state_t = 0.0
	l_round.text = "DUELO"
	if not sync.is_empty():
		var outs: Array = sync["outs"]
		for i in outs:
			entrants[int(i)]["alive"] = false
		var dl: Array = sync["duel"]
		if dl.size() == 4:
			_apply_duel(int(dl[0]), int(dl[1]), int(dl[2]), int(dl[3]))
			state = int(sync["state"])
			if state != INTRO:
				_say("", "")
	_update_list()


func _round_name(count: int) -> String:
	if count <= 2:
		return "FINAL"
	if count <= 4:
		return "SEMIFINAL"
	if count <= 8:
		return "QUARTAS DE FINAL"
	return "OITAVAS DE FINAL"


func _next_duel() -> void:
	if duel_i * 2 >= round_list.size():
		round_list = winners
		winners = []
		duel_i = 0
		if round_list.size() <= 1:
			_apply_champion(round_list[0])
			if net_mode == "host":
				rpc("net_champ", int(round_list[0]))
			return
	var a: int = round_list[duel_i * 2]
	if duel_i * 2 + 1 >= round_list.size():
		winners.append(a)      # numero impar: passa direto
		duel_i += 1
		_next_duel()
		return
	var b: int = round_list[duel_i * 2 + 1]
	duel_i += 1
	duel_n += 1
	_apply_duel(a, b, duel_n, round_list.size())
	if net_mode == "host":
		rpc("net_duel", a, b, duel_n, round_list.size())


# Tira os lutadores do duelo que acabou e devolve os dois pra plateia.
func _drop_fighters() -> void:
	for f in [fa, fb]:
		if f != null and is_instance_valid(f):
			f.queue_free()
	fa = null
	fb = null
	for k in [ia, ib]:
		if k >= 0 and k < entrants.size():
			entrants[k]["crowd"].visible = true
	ia = -1
	ib = -1
	seen.clear()


# Poe os dois na ilha e mostra a chamada. Igual no host e no cliente (la sao marionetes).
func _apply_duel(a: int, b: int, n: int, count: int) -> void:
	_drop_fighters()
	ia = a
	ib = b
	duel_n = n
	round_count = count
	fa = _make_fighter(a, Vector3(-3.0, 0.05, 0.0))
	fb = _make_fighter(b, Vector3(3.0, 0.05, 0.0))
	fa.foe = fb
	fb.foe = fa
	fa.facing = Vector3(1.0, 0.0, 0.0)
	fb.facing = Vector3(-1.0, 0.0, 0.0)
	fa.rotation.y = PI / 2.0
	fb.rotation.y = -PI / 2.0
	if net_mode == "client":
		fa.make_puppet()
		fb.make_puppet()
	# quem luta daqui ve em primeira pessoa: comeca olhando pro adversario, sem a propria cabeca na frente
	if human_i == a or human_i == b:
		var mine = fa if human_i == a else fb
		look_yaw = mine.rotation.y
		look_pitch = FP_PITCH
		mine.model.set_first_person(true)
		fp_out = false
		fp_eye = mine.position
		fp_tick = -1
		fp_h = FP_EYE
		fp_h_v = 0.0
		fp_kick_s = 0.0
		fp_state = "livre"
		fp_kick = 0.0
		fp_last_look = Vector2(look_yaw, look_pitch)
		if fp_arms != null:
			fp_arms.queue_free()
		fp_arms = FpArms.new()
		cam.add_child(fp_arms)
		fp_arms.build(entrants[human_i]["cfg"])
		fp_arms.visible = false
	entrants[a]["net_yaw"] = PI / 2.0
	entrants[b]["net_yaw"] = -PI / 2.0
	ai = {fa: {"cool": 0.6, "parry_in": -1.0, "jump_in": -1.0, "saw": ""}, fb: {"cool": 0.8, "parry_in": -1.0, "jump_in": -1.0, "saw": ""}}
	death = {}
	fight_t = 0.0
	end_wait = 0.0
	radius = ISLAND_R
	_set_radius(radius)
	for t in thrown:
		if is_instance_valid(t["node"]):
			t["node"].queue_free()
	thrown.clear()
	state = INTRO
	state_t = 0.0
	_hud_fight(true)
	var pair := [a, b]
	for k in 2:
		var e = entrants[pair[k]]
		cards[k]["name"].text = _tagged(pair[k])
		cards[k]["strip"].color = e["cfg"]["wing"]
		e["held"] = 0
		e["net_held"] = 0
		e["net_move"] = Vector2.ZERO
	l_round.text = "%s  -  DUELO %d" % [_round_name(count), n]
	_say("%s  x  %s" % [_short(a), _short(b)], "Matricula %s contra matricula %s" % [entrants[a]["cfg"]["number"], entrants[b]["cfg"]["number"]])
	if net_mode != "local" or human_i == a or human_i == b:
		Engine.time_scale = 1.0
	_update_list()


# Nome pra aviso: com o numero do macacao quando tem mais de um com o mesmo nome.
func _short(i: int) -> String:
	var e = entrants[i]
	var nm := str(e["name"])
	var same := 0
	for o in entrants:
		if o["name"] == e["name"]:
			same += 1
	if same > 1:
		nm += " #%s" % str(e["cfg"].get("number", "?"))
	return nm


# Nome com as marcas: (voce), (robo) e o numero do macacao quando o nome repete.
func _tagged(i: int) -> String:
	var e = entrants[i]
	var nm := _short(i)
	if e["human"]:
		nm += " (voce)"
	elif int(e["peer"]) == 0:
		nm += " (robo)"
	return nm


func _make_fighter(i: int, pos: Vector3):
	var e = entrants[i]
	e["crowd"].visible = false
	var cfg: Dictionary = e["cfg"].duplicate()
	cfg["detail"] = true
	var f = LutScript.new()
	add_child(f)
	f.setup(cfg)
	f.position = pos
	return f


func _set_radius(r: float) -> void:
	island_shape.radius = r
	island_vis.scale = Vector3(r / ISLAND_R, 1.0, r / ISLAND_R)


# Chave: na ordem dos confrontos (1 x 2, 3 x 4...), igual em todas as maquinas.
func _update_list() -> void:
	var s := ""
	for i in entrants.size():
		var e = entrants[i]
		var mark := "    "
		if i == ia or i == ib:
			mark = ">> "
		elif not e["alive"]:
			mark = "x  "
		s += "%s%s\n" % [mark, _tagged(i)]
	UI.set_sheet(sheet, s)


func _finish(win: int, lose: int) -> void:
	winners.append(win)
	_apply_result(win, lose)
	if net_mode == "host":
		rpc("net_result", win, lose)


func _apply_result(win: int, lose: int) -> void:
	entrants[lose]["alive"] = false
	state = RESULT
	state_t = 0.0
	_say("%s ELIMINADO" % _short(lose).to_upper(), "Pena acrescida em 30 dias. %s segue no teste." % _short(win), UI.RED)
	if int(entrants[win]["peer"]) == 0:
		_apply_emote(win, 0)      # robo que ganha requebra
	_update_list()


func _apply_champion(i: int) -> void:
	_drop_fighters()
	state = CHAMP
	state_t = 0.0
	Engine.time_scale = 1.0
	_hud_fight(false)
	reticle.visible = false
	l_round.text = "PROPOSTA 0519  -  RESULTADO"
	UI.set_stamp(stamp, "APROVADO PARA USO NA POPULACAO")
	champ_text = "%s venceu a avaliacao.\nPena reduzida em 1 dia. Restam 411 anos." % _short(i)
	_update_list()
	_say("", champ_text)
	_keys("fim_host" if net_mode == "host" else ("fim_client" if net_mode == "client" else "fim"))
	for e in entrants:
		e["crowd"].visible = true


# ---------------------------------------------------------------- comandos

# O que esta apertado agora: [direcao, bits, pra onde olha] (1 soco, 2 parry, 4 rasteira, 8 pulo).
# A direcao e relativa ao olhar (W = pra frente). E isso que o cliente manda pro host;
# quem transforma "apertado" em "acabou de apertar" e o host.
func _read_keys() -> Array:
	if test_keys != null:
		return test_keys
	if typing_ip:
		return [Vector2.ZERO, 0, look_yaw]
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
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_physical_key_pressed(KEY_J):
		bits |= 1
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or Input.is_physical_key_pressed(KEY_K):
		bits |= 2
	if Input.is_physical_key_pressed(KEY_SHIFT) or Input.is_physical_key_pressed(KEY_L):
		bits |= 4
	if Input.is_physical_key_pressed(KEY_SPACE):
		bits |= 8
	return [mv, bits, look_yaw]


# Comando do lutador neste passo: robo, teclado daqui ou o que o cliente mandou.
func _entrant_cmd(i: int, f, delta: float) -> Dictionary:
	var e = entrants[i]
	var peer := int(e["peer"])
	if peer == 0 or (peer == 1 and bots_only):
		return _bot_cmd(f, delta)
	var mv: Vector2 = e["net_move"]
	var bits := int(e["net_held"])
	var yaw: float = e["net_yaw"]
	if peer == _my_id():
		var k := _read_keys()
		mv = k[0]
		bits = int(k[1])
		yaw = float(k[2])
	var was := int(e["held"])
	e["held"] = bits
	var fresh := bits & ~was
	return {"move": mv, "punch": (fresh & 1) != 0, "parry": (fresh & 2) != 0, "sweep": (fresh & 4) != 0, "jump": (bits & 8) != 0,
		"hold": (bits & 4) != 0, "block": (bits & 2) != 0, "look": yaw}


# Folga de parry pra quem defende de longe: uma fracao do vai-e-volta dele, com teto.
func _grace_for(i: int) -> float:
	var peer := int(entrants[i]["peer"])
	if net_mode != "host" or peer <= 1 or not rtt.has(peer):
		return 0.0
	return clampf(float(rtt[peer]) * parry_comp, 0.0, GRACE_MAX)


func _bot_cmd(f, delta: float) -> Dictionary:
	var out := {"move": Vector2.ZERO, "punch": false, "parry": false, "sweep": false, "jump": false, "block": false}
	var foe = f.foe
	var a: Dictionary = ai[f]
	a["cool"] = float(a["cool"]) - delta
	if foe == null or foe.dead:
		return out
	var to: Vector3 = foe.global_position - f.global_position
	to.y = 0.0
	var dist := to.length()
	var dir := Vector2(to.x, to.z)
	if dist > 0.01:
		dir = dir / dist
	# reage ao que o outro comecou a fazer, com um atraso de reflexo
	if foe.state != a["saw"]:
		a["saw"] = foe.state
		if foe.state == "soco" and dist < 2.0 and randf() < 0.4:
			a["parry_in"] = 0.1
			# metade das vezes so um toque (parry seco); na outra segura a guarda um tempo
			a["block_for"] = randf_range(0.5, 1.4) if randf() < 0.5 else 0.0
		if foe.state == "voadora" and dist < 4.0 and randf() < 0.25:
			a["parry_in"] = 0.12
			a["block_for"] = 0.0
		# o outro caiu: as vezes vai la pisar
		a["stomp_in"] = randf_range(0.05, 0.3) if (foe.state == "caido" and randf() < 0.55) else -1.0
	# caiu: as vezes levanta antes da hora
	if f.state != str(a.get("me", "")):
		a["me"] = f.state
		a["tech_at"] = randf_range(0.6, 1.0) if (f.state == "caido" and randf() < 0.35) else -1.0
	if f.state == "caido" and float(a.get("tech_at", -1.0)) > 0.0 and f.st >= float(a["tech_at"]):
		out["jump"] = true
		if foe.state == "rasteira" and dist < 3.5 and randf() < 0.4:
			a["jump_in"] = 0.08
	if float(a["parry_in"]) >= 0.0:
		a["parry_in"] = float(a["parry_in"]) - delta
		if float(a["parry_in"]) < 0.0:
			out["parry"] = true
			a["block_t"] = float(a.get("block_for", 0.0))
	# segurando a guarda: solta quando o tempo acaba, quando o outro fica aberto (hora de bater)
	# ou antes de ela quebrar de cansaco
	if float(a.get("block_t", 0.0)) > 0.0:
		a["block_t"] = float(a["block_t"]) - delta
		if foe.state == "atordoado" or foe.state == "caido" or (f.state == "parry" and f.st > f.PARRY_HOLD - 0.7):
			a["block_t"] = 0.0
		else:
			out["block"] = true
	if float(a["jump_in"]) >= 0.0:
		a["jump_in"] = float(a["jump_in"]) - delta
		if float(a["jump_in"]) < 0.0:
			out["jump"] = true
	# voadora combinada: pulou, e um instante depois chuta no ar
	if float(a.get("kick_in", -1.0)) >= 0.0:
		a["kick_in"] = float(a["kick_in"]) - delta
		if float(a["kick_in"]) < 0.0:
			out["punch"] = true
	# anda ate o outro, sem sair da ilha
	var me := Vector2(f.global_position.x, f.global_position.z)
	var mv := dir if dist > 1.25 else Vector2(-dir.y, dir.x) * 0.5
	var near_edge := me.length() > radius - 1.8
	if near_edge:
		mv = (mv * 0.25 - me.normalized()).normalized()
	out["move"] = mv
	# pisao: chega perto do caido e pisa (o soco perto de quem esta no chao vira pisao)
	if float(a.get("stomp_in", -1.0)) >= 0.0 and foe.state == "caido" and not foe.stomped and f.state == "livre":
		a["stomp_in"] = maxf(0.0, float(a["stomp_in"]) - delta)
		if not near_edge:
			out["move"] = dir
		if float(a["stomp_in"]) <= 0.0 and dist < f.PISAO_RANGE - 0.15 and foe.st < f.DOWN_TIME - 0.3:
			out["punch"] = true
			a["stomp_in"] = -1.0
			a["cool"] = randf_range(0.5, 0.9)
		return out
	if float(a["cool"]) <= 0.0:
		a["cool"] = randf_range(0.45, 1.1)
		var roll := randf()
		# o outro esta de guarda fechada: a rasteira passa por baixo (soco tambem serve, vai gastando)
		var turtle: bool = foe.state == "parry" and foe.st > 0.3
		if turtle and dist < 3.0 and roll < 0.5 and not near_edge and (me + dir * 4.6).length() < radius - 0.8:
			out["sweep"] = true
			out["move"] = dir
		elif dist < 2.0 and roll >= 0.58 and roll < 0.68 and f.parry_cd <= 0.0 and f.state == "livre" and foe.state != "caido" and foe.state != "atordoado":
			# de vez em quando fecha a guarda e espera o outro vir
			out["parry"] = true
			a["block_t"] = randf_range(0.8, 2.4)
		elif dist < 1.35 and roll < 0.65:
			out["punch"] = true
		elif dist < 3.0 and roll > 0.7 and not near_edge and (me + dir * 4.6).length() < radius - 0.8:
			out["sweep"] = true
			out["move"] = dir          # o deslize vai pra onde esta andando: mira no outro
		elif dist > 2.0 and dist < 3.8 and roll > 0.45 and roll < 0.62 and not near_edge and (me + dir * 4.5).length() < radius - 0.8 and f.is_on_floor():
			out["jump"] = true
			out["move"] = dir
			a["kick_in"] = 0.2
	return out


# ---------------------------------------------------------------- objetos da plateia

# Host (ou jogo sozinho): o eliminado i joga um objeto em `to`, se o tempo de espera dele ja passou.
func _host_throw(i: int, to: Vector3) -> void:
	if i < 0 or i >= entrants.size() or state != FIGHT:
		return
	var e = entrants[i]
	if e["alive"] or float(e["throw_cd"]) > 0.0:
		return
	e["throw_cd"] = THROW_CD
	var flat := Vector2(to.x, to.z)
	if flat.length() > ISLAND_R:
		flat = flat.normalized() * ISLAND_R
	var from: Vector3 = e["slot"] + Vector3.UP * 1.9
	var at := Vector3(flat.x, 0.0, flat.y)
	var kind := randi() % 4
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
	add_child(mi)
	thrown.append({"node": mi, "from": from, "to": to, "t": 0.0, "dur": 0.9, "landed": false})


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
			node.position = from.lerp(to, k) + Vector3.UP * sin(k * PI) * 4.0
			node.rotation += Vector3(7.0, 3.0, 5.0) * delta
			keep.append(t)
			continue
		var at: Vector3 = t["to"]
		var from0: Vector3 = t["from"]
		var travel := Vector3(at.x - from0.x, 0.0, at.z - from0.z)
		var after := float(t["t"]) - float(t["dur"])
		if not t["landed"]:
			t["landed"] = true
			# caiu fora da ilha (ela encolhe): nao para no ar, segue caindo no vazio
			t["miss"] = Vector2(at.x, at.z).length() > island_shape.radius + 0.1
			node.position = at + Vector3.UP * 0.1
			if state == FIGHT and net_mode != "client":
				for f in [fa, fb]:
					if f == null or f.dead or f.immune > 0.0:
						continue
					var d: Vector3 = f.global_position - at
					d.y = 0.0
					if d.length() < 1.2:
						# o empurrao sai do ponto da pancada, puxado pro rumo em que o objeto
						# vinha, e e mais forte em cheio do que de raspao
						var away := d.normalized() if d.length() > 0.05 else Vector3(1.0, 0.0, 0.0)
						if travel.length() > 0.1:
							away = (away * 0.65 + travel.normalized() * 0.35).normalized()
						var force := lerpf(4.3, 2.6, d.length() / 1.2)
						f.take_hit(4.0, away * force + Vector3.UP * 2.0, 0.2)
		if bool(t.get("miss", false)):
			# continua o arco com a velocidade que tinha ao passar pela altura do chao
			var vh := travel / float(t["dur"])
			node.position = at + vh * after + Vector3.DOWN * (4.0 * PI / float(t["dur"]) * after + 12.0 * after * after)
			node.rotation += Vector3(7.0, 3.0, 5.0) * delta
			if node.position.y < -9.0:
				node.queue_free()
				continue
		elif after < 0.7:
			# quica umas duas vezes, cada vez mais baixo, e escorrega um palmo antes de parar
			var fade := exp(-after * 6.0)
			var slip := travel.normalized() * 0.35 * (1.0 - fade) if travel.length() > 0.1 else Vector3.ZERO
			node.position = at + slip + Vector3.UP * (0.1 + absf(sin(after * 13.0)) * 0.45 * fade)
			node.rotation += Vector3(7.0, 3.0, 5.0) * delta * fade
		if float(t["t"]) > float(t["dur"]) + 3.0:
			node.queue_free()
		else:
			keep.append(t)
	thrown = keep


func _mouse_on_island() -> Vector3:
	var mp := get_viewport().get_mouse_position()
	var o := cam.project_ray_origin(mp)
	var d := cam.project_ray_normal(mp)
	if absf(d.y) < 0.001:
		return Vector3.ZERO
	var p := o + d * (-o.y / d.y)
	var flat := Vector2(p.x, p.z)
	if flat.length() > ISLAND_R:
		flat = flat.normalized() * ISLAND_R
	return Vector3(flat.x, 0.0, flat.y)


func _human_out() -> bool:
	return human_i >= 0 and human_i < entrants.size() and not entrants[human_i]["alive"]


func _playing() -> bool:
	return human_i >= 0 and (human_i == ia or human_i == ib)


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
				_start_tournament()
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
		elif key == KEY_F and net_mode == "local" and (state == FIGHT or state == INTRO or state == RESULT):
			if not _playing():
				Engine.time_scale = 1.0 if Engine.time_scale > 1.0 else 3.0
	if event is InputEventKey and not event.echo and event.physical_keycode == KEY_B and not typing_ip:
		if event.pressed:
			if human_i >= 0 and state != SETUP:
				wheel.open()
		elif wheel.visible:
			var k: int = wheel.close()
			if k >= 0:
				if net_mode == "client":
					rpc_id(1, "net_emote_req", k)
				else:
					_host_emote(human_i, k)
	if event is InputEventMouseMotion and wheel.visible:
		wheel.feed(event.relative)
		return
	if event is InputEventMouseButton and wheel.visible:
		return
	if event is InputEventMouseMotion and fp_on and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look_yaw = wrapf(look_yaw - event.relative.x * MOUSE_SENS, -PI, PI)
		look_pitch = clampf(look_pitch - event.relative.y * MOUSE_SENS, -PITCH_MAX, PITCH_MAX)
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if state == FIGHT and _human_out() and throw_cd <= 0.0:
			throw_cd = THROW_CD
			if net_mode == "client":
				rpc_id(1, "net_throw_req", _mouse_on_island())
			else:
				_host_throw(human_i, _mouse_on_island())


func _physics_process(delta: float) -> void:
	_net_pump()
	state_t += delta
	throw_cd = maxf(0.0, throw_cd - delta)
	if state == SETUP:
		return
	_update_thrown(delta)
	_emote_tick(delta)
	_animate_crowd(delta)
	if net_mode == "client":
		_client_tick(delta)
		_update_hud()
		return
	for e in entrants:
		e["throw_cd"] = maxf(0.0, float(e["throw_cd"]) - delta)
	match state:
		INTRO:
			if fa != null and fb != null:
				fa.model.animate(delta, "parado")
				fb.model.animate(delta, "parado")
				if state_t > 2.0:
					_apply_fight()
					if net_mode == "host":
						rpc("net_fight")
		FIGHT:
			_fight(delta)
		RESULT:
			for f in [fa, fb]:
				if f != null:
					f.cmd = {"move": Vector2.ZERO, "punch": false, "parry": false, "sweep": false, "jump": false}
					f.step(delta)
			if state_t > 2.6:
				_say("", "")
				_drop_fighters()
				_next_duel()
	if net_mode == "host":
		_host_send()
	_update_hud()


func _apply_fight() -> void:
	state = FIGHT
	state_t = 0.0
	_say("", "")


func _fight(delta: float) -> void:
	fight_t += delta
	# a ilha encolhe: de SHRINK_START ate DUEL_TIME vai ao minimo; depois continua ate quase sumir
	var r := ISLAND_R
	if fight_t > DUEL_TIME:
		r = maxf(0.6, MIN_R - (fight_t - DUEL_TIME) * 0.12)
	elif fight_t > SHRINK_START:
		r = lerpf(ISLAND_R, MIN_R, (fight_t - SHRINK_START) / (DUEL_TIME - SHRINK_START))
	radius = r
	_set_radius(r)
	fa.parry_grace = _grace_for(ia)
	fb.parry_grace = _grace_for(ib)
	fa.cmd = _entrant_cmd(ia, fa, delta)
	fb.cmd = _entrant_cmd(ib, fb, delta)
	fa.step(delta)
	fb.step(delta)
	var fs := [fa, fb]
	for k in 2:
		var f = fs[k]
		if debug_events:
			for ev in f.events:
				ev_log.append([k, str(ev)])
		f.events.clear()
		# golpe comecou: avisa os clientes na hora, sem esperar o proximo retrato
		if f.state != seen.get(k, ""):
			seen[k] = f.state
			if f.state == "soco" or f.state == "rasteira" or f.state == "parry" or f.state == "voadora" or f.state == "pisao":
				if debug_events:
					ev_log.append([k, "inicio_" + f.state])
				if net_mode == "host":
					rpc("net_act", k, STATES.find(f.state))
					snap_now = true
		# marcas de pancada (tipo + direcao): o cliente reage e congela igual. Vao pelo mesmo aviso
		# dos golpes, com 32 somado pra nao confundir com numero de estado.
		for code in f.fx:
			if net_mode == "host":
				rpc("net_act", k, 32 + int(code))
				snap_now = true
		f.fx.clear()
		if f.global_position.y < FALL_Y and not f.dead:
			f.dead = true
			f.state = "ko"
		if f.dead and not death.has(f):
			death[f] = fight_t
	# plateia eliminada joga objeto de vez em quando
	bot_throw -= delta
	if bot_throw <= 0.0:
		bot_throw = randf_range(1.4, 2.8)
		var outs: Array = []
		for i in entrants.size():
			if not entrants[i]["alive"] and int(entrants[i]["peer"]) == 0:
				outs.append(i)
		if outs.size() > 0:
			var who: int = outs[randi() % outs.size()]
			var target = fa if randf() < 0.5 else fb
			var jit := Vector3(randf_range(-1.6, 1.6), 0.0, randf_range(-1.6, 1.6))
			entrants[who]["throw_cd"] = 0.0
			_host_throw(who, target.global_position + jit)
	if fa.dead or fb.dead:
		end_wait += delta
		if end_wait > 1.3:
			var a_lost: bool = fa.dead
			if fa.dead and fb.dead:
				a_lost = float(death[fa]) <= float(death[fb])
			if a_lost:
				_finish(ib, ia)
			else:
				_finish(ia, ib)


# ---------------------------------------------------------------- emotes

# Host (ou jogo sozinho): o participante i pediu o emote k. Vale pra quem esta na plateia e pra
# quem esta lutando (parado, no chao); andar, bater ou apanhar cancela.
func _host_emote(i: int, k: int) -> void:
	if i < 0 or i >= entrants.size() or EmoteWheel.id_of(k) == "" or state == SETUP:
		return
	_apply_emote(i, k)
	if net_mode == "host":
		rpc("net_emote", i, k)


func _apply_emote(i: int, k: int) -> void:
	if i < 0 or i >= entrants.size():
		return
	var id: String = EmoteWheel.id_of(k)
	var f = null
	if i == ia:
		f = fa
	elif i == ib:
		f = fb
	if f != null and is_instance_valid(f):
		if f.state != "livre" or f.dead:
			return
		f.emote = id
	entrants[i]["emote"] = id
	entrants[i]["emote_t"] = EmoteWheel.time_of(k)


func _emote_tick(delta: float) -> void:
	for i in entrants.size():
		var e = entrants[i]
		if str(e["emote"]) == "":
			continue
		e["emote_t"] = float(e["emote_t"]) - delta
		var f = null
		if i == ia:
			f = fa
		elif i == ib:
			f = fb
		var cut := float(e["emote_t"]) <= 0.0
		if f != null and is_instance_valid(f) and f.emote == "":
			cut = true      # o lutador andou, bateu ou apanhou
		if cut:
			e["emote"] = ""
			if f != null and is_instance_valid(f):
				f.emote = ""


func _animate_crowd(delta: float) -> void:
	for i in entrants.size():
		var e = entrants[i]
		var m = e["crowd"]
		if not m.visible:
			continue
		if str(e["emote"]) != "":
			m.animate(delta, str(e["emote"]))
		elif state == CHAMP:
			m.animate(delta, "torcida" if e["alive"] else "triste")
		elif not e["alive"]:
			m.animate(delta, "triste")
		elif state == FIGHT:
			m.animate(delta, "torcida")
		else:
			m.animate(delta, "parado")


func _update_hud() -> void:
	if fa != null and fb != null:
		var fs := [fa, fb]
		for i in 2:
			var hp: float = fs[i].hp
			UI.set_bar(cards[i]["bar"], hp / 100.0, UI.GREEN if hp > 35.0 else UI.RED)
		if state == FIGHT:
			var left := maxf(0.0, DUEL_TIME - fight_t)
			l_timer.text = "%d" % int(ceil(left))
			l_timer.add_theme_color_override("font_color", UI.PAPER if fight_t < SHRINK_START else UI.RED)
	if state == SETUP or state == CHAMP:
		return
	var out := _human_out()
	reticle.visible = out and state == FIGHT
	if reticle.visible:
		reticle.position = _mouse_on_island() + Vector3.UP * 0.03
	var online := net_mode != "local"
	if _playing():
		_keys("luta")
	elif human_i < 0:
		_keys("assiste" if online else "demo")
	elif out:
		_keys("fora_net" if online else "fora")
	else:
		_keys("espera_net" if online else "espera")


func _process(delta: float) -> void:
	_net_pump()
	_smooth_bodies()
	var mine = null
	if _playing() and state != SETUP and state != CHAMP:
		mine = fa if human_i == ia else fb
	var was := fp_on
	fp_on = mine != null and is_instance_valid(mine)
	if fp_on != was:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if fp_on else Input.MOUSE_MODE_VISIBLE
		cam.fov = FP_FOV if fp_on else OVER_FOV
		cross.visible = fp_on
		if fp_arms != null:
			fp_arms.visible = fp_on
		if not fp_on:
			cam.position = Vector3(0.0, 6.4, 9.6)
			hit_rect.visible = false
	if fp_on:
		_first_person(mine, delta)
		return
	# plateia: camera de cima enquadrando os dois
	var mid := Vector3.ZERO
	if fa != null and fb != null:
		mid = (fa.global_position + fb.global_position) * 0.5
		mid.y = clampf(mid.y, 0.0, 2.0)
	var want := mid * 0.6 + Vector3(0.0, 6.4, 9.6)
	cam.position = cam.position.lerp(want, 0.06)
	cam.look_at(mid * 0.75 + Vector3(0.0, 0.9, 0.0), Vector3.UP)


# Os corpos andam no passo de fisica (60 Hz); num monitor de 144 Hz o boneco do adversario
# andava aos soquinhos na frente de uma camera lisa. Aqui o boneco (so o desenho, filho do
# corpo) e posto entre a posicao do passo anterior e a do atual. Golpe e colisao nao mudam.
func _smooth_bodies() -> void:
	var tick := Engine.get_physics_frames()
	var frac := clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
	for f in [fa, fb]:
		if f == null or not is_instance_valid(f) or f.model == null:
			continue
		var pos: Vector3 = f.global_position
		if not smooth.has(f):
			if smooth.size() > 8:
				smooth.clear()     # lutadores de duelos passados
			smooth[f] = [pos, pos, tick]
		var rec: Array = smooth[f]
		var p1: Vector3 = rec[1]
		if pos.distance_to(p1) > 2.0:
			rec[0] = pos
			rec[1] = pos
		elif tick != int(rec[2]):
			var nt := tick - int(rec[2])
			rec[0] = p1 if nt <= 1 else p1.lerp(pos, 1.0 - 1.0 / float(nt))
			rec[1] = pos
		rec[2] = tick
		var p0: Vector3 = rec[0]
		var shown: Vector3 = p0.lerp(pos, frac)
		f.model.position = (shown - pos).rotated(Vector3.UP, -f.rotation.y)


# Camera da primeira pessoa. Nao segue a animacao do boneco (isso deixava a tela torta): a
# altura dos olhos e uma por estado (em pe, deslizando, no chao), com passagem suave; por cima
# vao um balanco de passo pequeno, o afundo de quando aterrissa, o tranco de quando apanha e o
# campo de visao que abre com a velocidade. Os bracos e pernas da tela sao os de fparms.gd.
func _first_person(mine, delta: float) -> void:
	var yaw := look_yaw if test_keys == null else float(test_keys[2])
	if mine.puppet:
		# no cliente o corpo vira junto com o mouse na hora, sem esperar o host
		mine.rotation.y = yaw
	var st_name: String = mine.state
	var on_floor: bool = mine.net_floor if mine.puppet else mine.is_on_floor()
	var speed: float = mine.net_speed if mine.puppet else Vector2(mine.velocity.x, mine.velocity.z).length()
	# onde o corpo esta agora, entre o passo de fisica anterior e o atual
	var base: Vector3 = mine.global_position
	var tick := Engine.get_physics_frames()
	if fp_tick < 0 or base.distance_to(fp_p1) > 2.0:
		fp_p0 = base       # comecou agora ou foi posto em outro lugar
		fp_p1 = base
	elif tick != fp_tick:
		# se passaram varios passos num quadro so (video lento), o "anterior" e estimado
		var nt := tick - fp_tick
		fp_p0 = fp_p1 if nt <= 1 else fp_p1.lerp(base, 1.0 - 1.0 / float(nt))
		fp_p1 = base
		if not on_floor:
			fp_fall = (fp_p1.y - fp_p0.y) * float(Engine.physics_ticks_per_second)
	fp_tick = tick
	fp_eye = fp_p0.lerp(fp_p1, clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0))
	# altura dos olhos
	var h := FP_EYE
	match st_name:
		"rasteira":
			h = 0.72
		"pouso":
			h = 1.05
		"levanta":
			h = 1.35
		"voadora":
			h = 1.45
		"parry":
			h = FP_EYE - 0.05
		"caido", "ko":
			h = 0.42
	# aterrissou: o tranco entra como velocidade na mola da altura (afunda um tico e volta)
	if on_floor and not fp_was_floor and (st_name == "livre" or st_name == "rasteira" or st_name == "levanta"):
		fp_h_v -= clampf(-fp_fall * 0.3, 0.8, 3.0)
		fp_fall = 0.0
	fp_was_floor = on_floor
	# mola sem repique: sai devagar, anda e encosta devagar (o lerp antigo dava um degrau no
	# primeiro quadro). Desce mais rapido do que sobe.
	var w := 17.0 if h < fp_h else 13.0
	var left := minf(delta, 0.1)
	while left > 0.0:
		var dt := minf(left, 1.0 / 120.0)
		left -= dt
		fp_h_v += (w * w * (h - fp_h) - 2.0 * w * fp_h_v) * dt
		fp_h += fp_h_v * dt
	fp_dip = 0.0
	# passo: sobe e desce duas vezes por passada e vai um tico pros lados, seguindo o quanto
	# andou; o peso entra e sai aos poucos pra nao dar tranco ao parar
	var walking: bool = (st_name == "livre" or st_name == "levanta") and on_floor and speed > 0.6
	if walking:
		fp_step += delta * minf(speed, 7.0) * 1.8
	fp_bob = lerpf(fp_bob, clampf(speed / 5.6, 0.0, 1.0) if walking else 0.0, 1.0 - exp(-delta * 9.0))
	var bob_y := sin(fp_step * 2.0) * 0.014 * fp_bob
	fp_sway = sin(fp_step) * 0.009 * fp_bob
	# apanhou: tranco pra cima e pro lado, que morre rapido
	if st_name != fp_state:
		if st_name == "atordoado" or st_name == "caido":
			fp_kick = 1.0
			fp_kick_side = -1.0 if randf() < 0.5 else 1.0
			hit_flash = 1.0
		fp_state = st_name
	if mine.blocked_t < 0.03:
		fp_kick = maxf(fp_kick, 0.35)
	fp_kick = lerpf(fp_kick, 0.0, 1.0 - exp(-delta * 7.0))
	fp_kick_s = lerpf(fp_kick_s, fp_kick, 1.0 - exp(-delta * 45.0))
	var look := Vector3(sin(yaw), 0.0, cos(yaw))
	var right := Vector3(-look.z, 0.0, look.x)
	var eye := fp_eye + Vector3.UP * (fp_h + bob_y) + look * FP_AHEAD + right * fp_sway
	eye.y = maxf(eye.y, fp_eye.y + 0.3)
	# inclinacao: um tico pro lado quando anda de lado, tonto quando apanha. No deslize a tela
	# fica reta (deitada parecia "animacao", nao movimento).
	var side := 0.0
	if not mine.puppet:
		side = Vector3(mine.velocity.x, 0.0, mine.velocity.z).dot(right) / 5.6
	var roll := clampf(side, -1.0, 1.0) * 0.02
	if st_name == "atordoado":
		roll += sin(Time.get_ticks_msec() * 0.012) * 0.05
	elif st_name == "caido" or st_name == "ko":
		roll = 0.3
	roll += fp_kick_s * 0.1 * fp_kick_side
	fp_roll = lerpf(fp_roll, roll, 1.0 - exp(-delta * 10.0))
	# dancando: a camera sai dos olhos e mostra o proprio boneco de frente
	var out_now: bool = mine.emote != "" and mine.state == "livre"
	if out_now != fp_out:
		fp_out = out_now
		mine.model.set_first_person(not out_now)
		cross.visible = not out_now
	if fp_arms != null:
		fp_arms.visible = not fp_out
	if fp_out:
		# de tres quartos: o quadril indo pra frente nao aparece visto bem de frente
		var fwd := Vector3(sin(yaw + 0.95), 0.0, cos(yaw + 0.95))
		var spot: Vector3 = mine.global_position + fwd * 2.7 + Vector3.UP * 1.3
		cam.fov = lerpf(cam.fov, 60.0, clampf(delta * 9.0, 0.0, 1.0))
		cam.position = cam.position.lerp(spot, clampf(delta * 9.0, 0.0, 1.0))
		cam.look_at(mine.global_position + Vector3.UP * 0.9, Vector3.UP)
		return
	# campo de visao: abre conforme passa da velocidade de corrida (deslize, voadora, embalo)
	# (pouco: abrir demais de uma vez parecia zoom de efeito)
	var want_fov := FP_FOV + clampf((speed - 6.0) * 1.8, 0.0, 9.0)
	cam.fov = lerpf(cam.fov, want_fov, 1.0 - exp(-delta * 5.0))
	cam.position = eye
	cam.rotation = Vector3(look_pitch + fp_kick_s * 0.09, yaw + PI, fp_roll)
	if fp_arms != null:
		var dl := Vector2(wrapf(yaw - fp_last_look.x, -PI, PI), look_pitch - fp_last_look.y)
		fp_last_look = Vector2(yaw, look_pitch)
		fp_arms.update(delta, mine, speed, on_floor, dl)
	hit_flash = maxf(0.0, hit_flash - delta * 2.6)
	hit_rect.color.a = hit_flash * 0.3
	hit_rect.visible = hit_flash > 0.01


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
	rtt.clear()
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
	rtt.clear()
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
	rtt.erase(id)
	# no meio do campeonato um robo assume o boneco de quem caiu
	if peer_slot.has(id):
		var k: int = peer_slot[id]
		peer_slot.erase(id)
		if k < entrants.size():
			entrants[k]["peer"] = 0
			if k < roster.size():
				roster[k]["peer"] = 0
			if k == ia or k == ib:
				cards[0 if k == ia else 1]["name"].text = _tagged(k)
			_update_list()
			rpc("net_bot", k)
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
		# campeonato andando: ele assiste e entra no proximo
		var outs: Array = []
		for i in entrants.size():
			if not entrants[i]["alive"]:
				outs.append(i)
		var dl: Array = [ia, ib, duel_n, round_count] if fa != null else []
		rpc_id(id, "net_start", roster, {"outs": outs, "duel": dl, "state": state})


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


# ---------------------------------------------------------------- rede: campeonato

@rpc("authority", "call_remote", "reliable")
func net_start(list: Array, sync: Dictionary) -> void:
	if net_mode == "client":
		_lagged(_build_tournament.bind(list, sync))


@rpc("authority", "call_remote", "reliable")
func net_duel(a: int, b: int, n: int, count: int) -> void:
	if net_mode == "client":
		_lagged(_client_event.bind("duel", [a, b, n, count]))


@rpc("authority", "call_remote", "reliable")
func net_fight() -> void:
	if net_mode == "client":
		_lagged(_client_event.bind("fight", []))


@rpc("authority", "call_remote", "reliable")
func net_result(win: int, lose: int) -> void:
	if net_mode == "client":
		_lagged(_client_event.bind("result", [win, lose]))


@rpc("authority", "call_remote", "reliable")
func net_champ(i: int) -> void:
	if net_mode == "client":
		_lagged(_client_event.bind("champ", [i]))


@rpc("authority", "call_remote", "reliable")
func net_bot(i: int) -> void:
	if net_mode == "client":
		_lagged(_client_event.bind("bot", [i]))


@rpc("authority", "call_remote", "reliable")
func net_act(k: int, state_id: int) -> void:
	if net_mode == "client":
		_lagged(_client_event.bind("act", [k, state_id]))


@rpc("authority", "call_remote", "reliable")
func net_throw(from: Vector3, to: Vector3, kind: int) -> void:
	if net_mode == "client":
		_lagged(_client_event.bind("throw", [from, to, kind]))


func _client_event(what: String, a: Array) -> void:
	if entrants.is_empty() or state == SETUP:
		return      # ainda na sala de espera (entrou com o carimbo na tela)
	match what:
		"duel":
			_apply_duel(int(a[0]), int(a[1]), int(a[2]), int(a[3]))
		"fight":
			_apply_fight()
		"result":
			_apply_result(int(a[0]), int(a[1]))
		"champ":
			_apply_champion(int(a[0]))
		"bot":
			var k := int(a[0])
			if k < entrants.size():
				entrants[k]["peer"] = 0
				if k == ia or k == ib:
					cards[0 if k == ia else 1]["name"].text = _tagged(k)
				_update_list()
		"act":
			var f = fa if int(a[0]) == 0 else fb
			if f != null and int(a[1]) >= 32:
				f.net_fx(int(a[1]) - 32)
			elif f != null and int(a[1]) >= 0 and int(a[1]) < STATES.size():
				f.net_act(STATES[int(a[1])])
		"throw":
			_throw(a[0], a[1], int(a[2]))
		"emote":
			_apply_emote(int(a[0]), int(a[1]))


# O cliente manda o que esta apertado e pra onde olha; o host guarda e usa no proximo passo.
@rpc("any_peer", "call_remote", "unreliable_ordered")
func net_cmd(mv: Vector2, bits: int, yaw: float) -> void:
	if net_mode != "host":
		return
	_lagged(_host_cmd.bind(multiplayer.get_remote_sender_id(), mv, bits, yaw))


func _host_cmd(id: int, mv: Vector2, bits: int, yaw: float) -> void:
	if not peer_slot.has(id):
		return
	var k: int = peer_slot[id]
	if k < entrants.size() and is_finite(yaw):
		entrants[k]["net_move"] = mv.limit_length(1.0)
		entrants[k]["net_held"] = bits & 15
		entrants[k]["net_yaw"] = wrapf(yaw, -PI, PI)


@rpc("any_peer", "call_remote", "reliable")
func net_emote_req(k: int) -> void:
	if net_mode == "host" and peer_slot.has(multiplayer.get_remote_sender_id()):
		_lagged(_host_emote.bind(int(peer_slot[multiplayer.get_remote_sender_id()]), k))


@rpc("authority", "call_remote", "reliable")
func net_emote(i: int, k: int) -> void:
	if net_mode == "client":
		_lagged(_client_event.bind("emote", [i, k]))


@rpc("any_peer", "call_remote", "reliable")
func net_throw_req(to: Vector3) -> void:
	if net_mode != "host":
		return
	_lagged(_host_throw_req.bind(multiplayer.get_remote_sender_id(), to))


func _host_throw_req(id: int, to: Vector3) -> void:
	if peer_slot.has(id):
		_host_throw(int(peer_slot[id]), to)


# Medida do atraso: o host manda a hora dele, o cliente devolve, o host ve quanto demorou.
@rpc("authority", "call_remote", "unreliable")
func net_ping(t: int) -> void:
	if net_mode == "client":
		_lagged(_client_pong.bind(t))


func _client_pong(t: int) -> void:
	if net_mode == "client":
		rpc_id(1, "net_pong", t)


@rpc("any_peer", "call_remote", "unreliable")
func net_pong(t: int) -> void:
	if net_mode != "host":
		return
	_lagged(_host_pong.bind(multiplayer.get_remote_sender_id(), t))


func _host_pong(id: int, t: int) -> void:
	var took := clampf(float(Time.get_ticks_msec() - t) / 1000.0, 0.0, 1.0)
	rtt[id] = took if not rtt.has(id) else lerpf(float(rtt[id]), took, 0.3)


func _host_send() -> void:
	net_tick += 1
	if net_tick % PING_EVERY == 0:
		rpc("net_ping", Time.get_ticks_msec())
	if fa == null or fb == null:
		return
	if net_tick % SNAP_EVERY == 0 or snap_now:
		snap_now = false
		var data := _encode()
		snap_bytes = data.size()
		rpc("net_snap", data)


# Retrato: 6 bytes de cabecalho + 10 por lutador = 26 bytes.
# Posicao em centimetros (s16), angulo em 1/256 de volta, tempo do golpe e vida em 1 byte.
func _encode() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(26)
	b[0] = state
	b[1] = duel_n & 255
	b.encode_u16(2, int(clampf(fight_t, 0.0, 600.0) * 100.0))
	b.encode_u16(4, int(clampf(radius, 0.0, 60.0) * 1000.0))
	var o := 6
	for f in [fa, fb]:
		var fl := maxi(0, STATES.find(f.state))
		if f.is_on_floor():
			fl |= 0x20
		if f.dead:
			fl |= 0x40
		b[o] = fl
		b.encode_s16(o + 1, clampi(roundi(f.position.x * 100.0), -32000, 32000))
		b.encode_s16(o + 3, clampi(roundi(f.position.y * 100.0), -32000, 32000))
		b.encode_s16(o + 5, clampi(roundi(f.position.z * 100.0), -32000, 32000))
		b[o + 7] = roundi(wrapf(f.rotation.y, 0.0, TAU) / TAU * 256.0) & 255
		b[o + 8] = clampi(int(f.st * 50.0), 0, 255)
		b[o + 9] = clampi(roundi(f.hp * 2.0), 0, 255)
		o += 10
	return b


@rpc("authority", "call_remote", "unreliable_ordered")
func net_snap(data: PackedByteArray) -> void:
	if net_mode == "client":
		_lagged(_client_snap.bind(data))


func _client_snap(b: PackedByteArray) -> void:
	if state == SETUP or b.size() != 26 or fa == null or fb == null or int(b[1]) != (duel_n & 255):
		return
	snap_bytes = b.size()
	snap_count += 1
	fight_t = float(b.decode_u16(2)) / 100.0
	radius = float(b.decode_u16(4)) / 1000.0
	_set_radius(radius)
	var now := Time.get_ticks_msec()
	var dt := clampf(float(now - last_snap_ms) / 1000.0, 0.01, 0.2)
	last_snap_ms = now
	var o := 6
	for f in [fa, fb]:
		var fl := int(b[o])
		var pos := Vector3(float(b.decode_s16(o + 1)), float(b.decode_s16(o + 3)), float(b.decode_s16(o + 5))) * 0.01
		f.net_apply(STATES[mini(fl & 15, STATES.size() - 1)], pos, float(b[o + 7]) / 256.0 * TAU, float(b[o + 8]) / 50.0,
			float(b[o + 9]) * 0.5, (fl & 0x20) != 0, (fl & 0x40) != 0, dt)
		o += 10


# Cliente: nao simula nada. Puxa os lutadores pro ultimo retrato e manda teclado e olhar.
func _client_tick(delta: float) -> void:
	for f in [fa, fb]:
		if f != null:
			f.puppet_step(delta)
	if _playing() and state == FIGHT:
		var keys := _read_keys()
		rpc_id(1, "net_cmd", keys[0], int(keys[1]), float(keys[2]))
