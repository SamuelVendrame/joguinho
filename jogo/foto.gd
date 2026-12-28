extends Node3D
# PROPOSTA 0842 - RECADASTRAMENTO FACIAL ("FOTO 3X4")
# Todo voluntario recebe uma camera com flash. Fotografe o ROSTO dos outros e esconda o seu.
#   - a foto vale se o rosto do alvo esta na moldura, virado pra voce, perto e sem nada na frente;
#   - nao vale repetir a mesma pessoa duas vezes seguidas;
#   - quem esta na frente e CADASTRO PRIORITARIO (vale 2);
#   - o flash cega quem estava olhando; quem esta cego esta de olho fechado (foto invalida);
#   - cutucao no ombro (E): quem esta colado atras de alguem vira a pessoa de frente a forca.
#     E o que impede o jogo de travar em "todo mundo de cara na parede".
# Ninguem e eliminado: todo mundo joga a rodada inteira.
#
# Organizacao (igual aos outros minigames): cena propria com sala de espera e rede proprias,
# host autoritativo, entrada separada da simulacao (cmd + step), robos completam os lugares.
# Diferenca: e primeira pessoa, entao o cliente PREVE o proprio boneco (ver foto_preso.gd).

const Preso = preload("res://foto_preso.gd")
const Sala = preload("res://foto_sala.gd")
const Robo = preload("res://foto_robo.gd")
const Maos = preload("res://foto_maos.gd")
const Sons = preload("res://foto_sons.gd")
const Estilo = preload("res://estilo.gd")
const HudScript = preload("res://hud.gd")
const UI = preload("res://ui.gd")
const EmoteWheel = preload("res://emotes.gd")

# ---- regras ----
const INTRO_TIME := 3.5         # todo mundo de cara pra parede, camera travada
const ROUND_TIME := 180.0
const QUOTA := 20               # cadastros pra fechar a rodada antes do tempo
const RANGE := 9.5              # alcance da foto (m)
const FACE_COS := 0.45          # rosto conta ate ~63 graus de lado (perfil nao vale)
const FRAME_H := 0.15           # meia largura da moldura (rad) ~ 8,6 graus
const FRAME_V := 0.195          # meia altura ~ 11 graus
const BLIND_HIT := 1.4          # fotografado: segundos de tela branca
const BLIND_NEAR := 0.9         # so estava olhando direto pro flash, de perto
const BLIND_DIST := 7.0
const BLIND_COS := 0.82         # "olhando direto": o flash a menos de ~35 graus do centro da tela
const FOV := 90.0
# ---- rede ----
const NET_VERSION := 1
const NET_PORT := 24565
const MAX_CLIENTS := 15
const SNAP_EVERY := 2
const SNAP_HEAD := 8
const SNAP_CHAR := 13
const SIZES := [4, 8, 12, 16]
const NAMES := ["Jorge", "Marta", "Cleber", "Sueli", "Edson", "Rita", "Valdir", "Neide", "Odair", "Ivone",
	"Wagner", "Dirce", "Gilson", "Lurdes", "Nelson", "Zuleide", "Ademir", "Cida", "Osmar", "Vanda"]
const WINGS := [Color(0.24, 0.55, 0.95), Color(0.84, 0.2, 0.42), Color(0.18, 0.66, 0.43), Color(0.56, 0.36, 0.88),
	Color(0.95, 0.76, 0.11), Color(0.2, 0.7, 0.75), Color(0.9, 0.45, 0.6), Color(0.5, 0.52, 0.56)]
const SKINS := [Color(0.94, 0.82, 0.72), Color(0.89, 0.79, 0.68), Color(0.84, 0.67, 0.53), Color(0.79, 0.6, 0.45),
	Color(0.62, 0.44, 0.32), Color(0.45, 0.31, 0.23)]
const HAIRS := [Color(0.11, 0.11, 0.12), Color(0.29, 0.17, 0.09), Color(0.42, 0.29, 0.17), Color(0.7, 0.26, 0.12),
	Color(0.85, 0.72, 0.4), Color(0.6, 0.6, 0.62)]
const STYLES := ["curto", "curto", "comprido", "coque", "careca"]
const WHY := ["", "DE COSTAS: FOTO SO DE ROSTO", "ROSTO TAMPADO", "OLHOS FECHADOS (CEGO DO FLASH)", "JA CADASTRADO: FOTOGRAFE OUTRO ANTES", "LONGE DEMAIS"]
enum { SETUP, INTRO, PLAY, END }

var state := SETUP
var state_t := 0.0
var play_t := 0.0
var size_i := 1
var total_override := 0         # teste: qualquer total de 2 a 16
var bots_only := false          # teste: ninguem e humano
var rng := RandomNumberGenerator.new()
var sala: Node3D = null
var chars: Array = []
var me = null
var spec_i := 0
var ai := {}
var inputs := {}                # boneco -> {move, bits, yaw, pitch, held, seq}
var roster: Array = []
var round_info := {}
var top_score := 0
var winner := -1
var round_n := 0
var round_time := ROUND_TIME     # teste: rodada mais curta (vai no aviso de comeco)
var quota := QUOTA
# rede
var net_mode := "local"         # "local", "host" ou "client"
var port := NET_PORT
var net_version_n := NET_VERSION
var lobby: Array = []
var lobby_names: Array = []
var lobby_seats := 8
var lobby_playing := false
var status := ""
var peer_slot := {}
var net_tick := 0
var snap_seq := 0
var snap_bytes := 0
var snap_count := 0
var last_snap_clock := 0.0
var clock := 0.0
var cmd_seq := 0
var held_claim := -1           # cliente: o alvo que valia quando o botao desceu (fica ate soltar)
var debug_lag := 0.0            # teste: atrasa tudo que chega pela rede (s)
var lag_q: Array = []
var test_keys = null            # teste: [Vector2 no mundo, bits, yaw, pitch] no lugar do teclado
var typing_ip := false
# camera
var cam: Camera3D
var maos: Node3D
var cam_yaw := 0.0
var cam_pitch := 0.0
var cam_roll := 0.0
var force_yaw := 0.0            # cutucao: a minha camera e virada pra ca...
var force_t := 0.0              # ...durante este tempo
var bob_ph := 0.0
var orbit := 0.0
var sons: Node3D
var music_off := false
var lights: Array = []          # clarao do flash (3 luzes reaproveitadas)
var light_i := 0
var bursts: Array = []
# mira (o que a moldura esta pegando agora): {t, why}
var aim_t := -1
var aim_why := 0
var white := 0.0                # tela branca do flash (1 = tudo branco)
var step_acc := {}
var was_floor := {}
var was_slide := {}
var was_cover := false
var was_ready := true
var last_beep := -1
# interface
var visor: Visor
var white_rect: ColorRect
var paper_root: Control
var paper_y := 760.0
var setup_root: Control
var sizes_root: Control
var modes_root: Control
var size_boxes: Array = []
var l_setup_info: Label
var f_sizes: Label
var f_head: Label
var f_body: Label
var f_status: Label
var ip_root: Control
var ip_box: LineEdit
var play_root: Control
var l_round: Label
var l_timer: Label
var card := {}
var cover_bar := {}
var sheet := {}
var banner := {}
var result := {}
var stamp := {}
var keys_bar: Control
var keys_mode := ""
var l_hint: Label
var feed: Array = []
var feed_lines: Array = []
var pola_root: Control
var pola_tex: TextureRect
var pola_cap: Label
var pola_t := 0.0
var gallery_root: Control
var photos: Array = []          # {tex, name}: as fotos que EU tirei nesta rodada
var wheel: Control
var say_big := ""               # ultimo aviso (os testes leem)
var say_t := 0.0
var end_head := ""
var end_text := ""
var hint_t := 0.0
# contagem pros testes
var n_shots := 0
var n_hits := 0
var n_blinds := 0
var n_psiu := 0
var n_taps := 0
var n_claims := 0            # fotos aceitas pela palavra do cliente (compensacao de atraso)
var n_why := [0, 0, 0, 0, 0, 0, 0]      # fotos por resultado: 0 valeu, 1..5 = WHY, 6 = ninguem na moldura


func _ready() -> void:
	rng.randomize()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	sons = Sons.new()
	add_child(sons)
	cam = Camera3D.new()
	cam.fov = FOV
	cam.near = 0.04
	cam.far = 90.0
	add_child(cam)
	cam.current = true
	maos = Maos.new()
	cam.add_child(maos)
	maos.visible = false
	for i in 3:
		var l := OmniLight3D.new()
		l.omni_range = 13.0
		l.light_energy = 0.0
		l.shadow_enabled = false
		add_child(l)
		lights.append(l)
		var b := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.5
		sm.height = 1.0
		sm.radial_segments = 12
		sm.rings = 6
		b.mesh = sm
		var bm := StandardMaterial3D.new()
		bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bm.albedo_color = Color(1, 1, 0.92, 0.0)
		b.material_override = bm
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.visible = false
		add_child(b)
		bursts.append({"node": b, "mat": bm, "t": 9.0})
	_build_hud()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_lost)
	_new_sala(8, 842)
	_show_setup()


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# fecha a sala ao sair da cena, senao os outros modos nao conseguem abrir a deles depois
	if net_mode != "local":
		multiplayer.multiplayer_peer = null


func _new_sala(n: int, seed_value: int) -> void:
	if sala != null:
		remove_child(sala)
		sala.queue_free()
	sala = Sala.new()
	add_child(sala)
	sala.build(n, seed_value)


# ---------------------------------------------------------------- interface

class Visor extends Control:
	# Moldura 3x4 no meio da tela: e a mira. Branca = nada; verde = rosto valendo; amarela = tem
	# gente na moldura mas a foto nao vale (o motivo aparece embaixo).
	var hw := 54.0
	var hh := 71.0
	var col := Color(1, 1, 1, 0.7)
	var charge := 1.0          # flash: 0 vazio .. 1 pronto
	var on := true

	func _draw() -> void:
		if not on:
			return
		var c := size * 0.5
		var k := 16.0
		var w := 3.0
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				var p := c + Vector2(hw * sx, hh * sy)
				draw_line(p + Vector2(-sx * 1.5, 0.0), p - Vector2(k * sx, 0.0), Color(0, 0, 0, 0.55), w + 3.0)
				draw_line(p + Vector2(0.0, -sy * 1.5), p - Vector2(0.0, k * sy), Color(0, 0, 0, 0.55), w + 3.0)
				draw_line(p, p - Vector2(k * sx, 0.0), col, w)
				draw_line(p, p - Vector2(0.0, k * sy), col, w)
		draw_circle(c, 2.5, Color(0, 0, 0, 0.55))
		draw_circle(c, 1.5, col)
		# barrinha do flash embaixo da moldura
		var bw := hw * 2.0
		var bp := c + Vector2(-hw, hh + 10.0)
		draw_rect(Rect2(bp - Vector2(2, 2), Vector2(bw + 4.0, 9.0)), Color(0, 0, 0, 0.55))
		draw_rect(Rect2(bp, Vector2(bw * clampf(charge, 0.0, 1.0), 5.0)), Color(0.2, 0.95, 0.35) if charge >= 1.0 else Color(0.95, 0.4, 0.11))


func _group(parent: Node) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var center := HORIZONTAL_ALIGNMENT_CENTER
	visor = Visor.new()
	visor.set_anchors_preset(Control.PRESET_FULL_RECT)
	visor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# a moldura e medida em angulo de visao: tan(angulo) * meia altura da tela base
	visor.hw = tan(FRAME_H) * 360.0
	visor.hh = tan(FRAME_V) * 360.0
	layer.add_child(visor)
	l_hint = UI.text(layer, "", Vector2(240.0, 462.0), Vector2(800.0, 34.0), 22, UI.WARN, center, true, 8)
	# formulario na cara (tampando o rosto): cobre o meio da tela, sobra uma fresta dos lados e embaixo
	paper_root = _group(layer)
	UI.panel(paper_root, Vector2(170.0, 0.0), Vector2(940.0, 640.0), "paper")
	UI.hazard(paper_root, Vector2(172.0, 2.0), Vector2(936.0, 12.0))
	UI.text(paper_root, "FORMULARIO 27-B  -  DECLARACAO DE AUSENCIA DE ROSTO", Vector2(210.0, 112.0), Vector2(860.0, 30.0), 20, UI.MUTED)
	UI.text(paper_root, "ROSTO INDISPONIVEL", Vector2(210.0, 140.0), Vector2(860.0, 80.0), 66, UI.INK)
	var pt := UI.text(paper_root, "Declaro, para os devidos fins, que no momento nao possuo rosto, e que qualquer rosto visto nesta posicao pertence a terceiros.\n\nNome: ______________________________      Matricula: ____________\n\nMotivo:  [  ] timidez     [  ] divida     [X] estou sendo fotografado\n\nValidade deste formulario: 2,6 segundos.",
		Vector2(210.0, 236.0), Vector2(860.0, 300.0), 24, UI.INK, HORIZONTAL_ALIGNMENT_LEFT, false)
	UI.wrap_text(pt, Vector2(860.0, 300.0))
	UI.text(paper_root, "Assinatura do voluntario: ________________________", Vector2(210.0, 566.0), Vector2(860.0, 40.0), 22, UI.MUTED)
	paper_root.position.y = paper_y
	white_rect = ColorRect.new()
	white_rect.color = Color(1, 1, 1, 0)
	white_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	white_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(white_rect)

	UI.hazard(layer, Vector2(0.0, 0.0), Vector2(1280.0, 8.0))
	l_round = UI.chip(layer, "", Vector2(410.0, 22.0), Vector2(460.0, 30.0), 18, UI.WARN)
	play_root = _group(layer)
	l_timer = UI.chip(play_root, "", Vector2(585.0, 58.0), Vector2(110.0, 50.0), 36, UI.PAPER)
	card = UI.card(play_root, Vector2(28.0, 24.0), Vector2(300.0, 70.0), "", UI.ORANGE, false, false)
	UI.text(play_root, "FORMULARIO (CLIQUE DIR)", Vector2(28.0, 100.0), Vector2(300.0, 20.0), 14, UI.LIGHT, HORIZONTAL_ALIGNMENT_LEFT, true, 6)
	cover_bar = UI.bar(play_root, Vector2(28.0, 122.0), Vector2(300.0, 16.0), UI.PAPER)
	for i in 4:
		feed_lines.append(UI.text(play_root, "", Vector2(28.0, 560.0 + float(i) * 26.0), Vector2(560.0, 26.0), 19, UI.LIGHT, HORIZONTAL_ALIGNMENT_LEFT, true, 7))
	sheet = UI.sheet(layer, Vector2(1046.0, 22.0), Vector2(210.0, 460.0), "CADASTROS")
	# a foto que acabou de sair (polaroide no canto)
	pola_root = _group(layer)
	UI.panel(pola_root, Vector2(28.0, 330.0), Vector2(150.0, 214.0), "paper")
	pola_tex = TextureRect.new()
	pola_tex.position = Vector2(38.0, 340.0)
	pola_tex.size = Vector2(130.0, 170.0)
	pola_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pola_tex.stretch_mode = TextureRect.STRETCH_SCALE
	pola_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pola_root.add_child(pola_tex)
	pola_cap = UI.text(pola_root, "", Vector2(32.0, 512.0), Vector2(142.0, 28.0), 17, UI.INK, center)
	pola_root.visible = false
	gallery_root = _group(layer)
	banner = UI.banner(layer, 124.0, 700.0)
	result = UI.banner(layer, 498.0, 860.0)
	stamp = UI.stamp(layer, Vector2(650.0, 122.0), 770.0)
	stamp["label"].add_theme_font_size_override("font_size", 46)      # 52 nao cabe entre a galeria e o placar
	keys_bar = UI.keys(layer, [])

	# formulario da tela inicial / sala de espera
	setup_root = _group(layer)
	UI.panel(setup_root, Vector2(230.0, 92.0), Vector2(820.0, 568.0), "paper")
	UI.hazard(setup_root, Vector2(232.0, 94.0), Vector2(816.0, 10.0))
	UI.text(setup_root, "PROPOSTA 0842  -  EM HOMOLOGACAO", Vector2(260.0, 116.0), Vector2(760.0, 26.0), 17, UI.MUTED)
	UI.text(setup_root, "RECADASTRAMENTO FACIAL", Vector2(260.0, 134.0), Vector2(760.0, 64.0), 54, UI.INK)
	var d := UI.text(setup_root, "Cada voluntario recebe uma camera e cadastra os colegas. FOTOGRAFE O ROSTO DOS OUTROS E ESCONDA O SEU. Foto so vale de frente e de olho aberto, igual 3x4. Cada cadastro tira 1 dia da pena; cada foto sua no sistema acrescenta 1.",
		Vector2(260.0, 200.0), Vector2(760.0, 78.0), 18, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, false)
	UI.wrap_text(d, Vector2(760.0, 78.0))
	sizes_root = _group(setup_root)
	f_sizes = UI.text(sizes_root, "VOLUNTARIOS", Vector2(260.0, 290.0), Vector2(760.0, 24.0), 16, UI.MUTED)
	for i in SIZES.size():
		var pos := Vector2(260.0 + float(i) * 112.0, 316.0)
		var p := UI.panel(sizes_root, pos, Vector2(100.0, 60.0), "line")
		UI.text(sizes_root, str(SIZES[i]), pos, Vector2(100.0, 60.0), 36, UI.INK, center)
		UI.text(sizes_root, "tecla %d" % (i + 1), pos + Vector2(0.0, 62.0), Vector2(100.0, 20.0), 14, UI.MUTED, center, false)
		size_boxes.append(p)
	l_setup_info = UI.text(sizes_root, "", Vector2(724.0, 310.0), Vector2(300.0, 90.0), 17, UI.INK, HORIZONTAL_ALIGNMENT_LEFT, false)
	UI.wrap_text(l_setup_info, Vector2(300.0, 90.0))
	modes_root = _group(setup_root)
	var rules := UI.text(modes_root, "CLIQUE ESQ tira a foto.   CLIQUE DIR tampa o rosto com o formulario.   F chama: \"PSIU!\"   E cutuca o ombro de quem esta de costas (a pessoa vira).\nQuem esta na frente vale 2. Nao vale repetir a mesma pessoa em seguida. O flash cega quem olha direto pra ele.",
		Vector2(260.0, 418.0), Vector2(760.0, 60.0), 18, UI.INK, HORIZONTAL_ALIGNMENT_LEFT, true)
	UI.wrap_text(rules, Vector2(760.0, 60.0))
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
	f_head = UI.text(setup_root, "", Vector2(260.0, 290.0), Vector2(760.0, 30.0), 22, UI.INK)
	f_body = UI.text(setup_root, "", Vector2(260.0, 324.0), Vector2(760.0, 110.0), 19, UI.INK, HORIZONTAL_ALIGNMENT_LEFT, false)
	UI.wrap_text(f_body, Vector2(760.0, 110.0))
	f_status = UI.text(setup_root, "", Vector2(260.0, 600.0), Vector2(760.0, 50.0), 18, UI.RED)
	UI.wrap_text(f_status, Vector2(760.0, 50.0))
	ip_root = _group(setup_root)
	ip_root.theme = UI.theme()
	ip_box = LineEdit.new()
	ip_box.position = Vector2(260.0, 400.0)
	ip_box.size = Vector2(420.0, 50.0)
	ip_box.placeholder_text = "IP do host"
	ip_box.max_length = 60
	ip_box.add_theme_color_override("font_color", UI.LIGHT)
	ip_box.text_submitted.connect(_on_ip_submitted)
	ip_box.gui_input.connect(_on_ip_key)
	ip_root.add_child(ip_box)
	wheel = EmoteWheel.new()
	layer.add_child(wheel)


# Aviso na faixa de papel do alto da tela; some sozinho depois de `secs`.
func _say(big: String, sub: String = "", col: Color = UI.INK, secs: float = 1.8) -> void:
	say_big = big
	UI.set_banner(banner, big, sub, col)
	say_t = secs


func _keys(mode: String) -> void:
	if mode == keys_mode:
		return
	keys_mode = mode
	var items: Array = []
	match mode:
		"setup":
			items = [["1 2 3 4", "quantos"], ["ENTER", "joga sozinho"], ["H", "abre sala"], ["C", "conecta"], ["ESC", "volta pro menu"]]
		"host":
			items = [["1 2 3 4", "lugares"], ["ENTER", "comeca"], ["ESC", "fecha a sala"]]
		"client":
			items = [["", "Aguardando o host."], ["ESC", "sai da sala"]]
		"ip":
			items = [["ENTER", "conecta"], ["ESC", "cancela"]]
		"joga":
			items = [["WASD", "anda"], ["CLIQUE ESQ", "foto"], ["CLIQUE DIR", "tampa o rosto"], ["E", "cutuca o ombro"], ["F", "psiu!"], ["ESPACO", "pulo"], ["SHIFT", "desliza / abaixa"], ["B", "emotes"], ["M", "musica"]]
		"assiste":
			items = [["", "Assistindo. Voce entra na proxima rodada."], ["CLIQUE", "troca quem voce assiste"], ["ESC", "sai da sala"]]
		"robos":
			items = [["", "Rodada so de robos."], ["CLIQUE", "troca quem voce assiste"], ["ESC", "sai"]]
		"fim":
			items = [["R", "joga de novo"], ["ESC", "volta pro menu"]]
		"fim_host":
			items = [["R", "volta pra sala com todo mundo"], ["ESC", "fecha a sala"]]
		"fim_client":
			items = [["", "Aguardando o host voltar pra sala."], ["ESC", "sai da sala"]]
	UI.set_keys(keys_bar, items)


func _hud_play(on: bool) -> void:
	play_root.visible = on
	visor.on = on and me != null
	visor.queue_redraw()
	if not on:
		l_hint.text = ""
		pola_root.visible = false


func _total() -> int:
	if total_override >= 2:
		return mini(total_override, 16)
	return SIZES[size_i]


func _seats() -> int:
	return mini(16, maxi(_total(), lobby.size()))


func _my_id() -> int:
	return 1 if net_mode == "local" else multiplayer.get_unique_id()


func _show_setup() -> void:
	state = SETUP
	state_t = 0.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hud_play(false)
	maos.visible = false
	UI.set_stamp(stamp, "")
	UI.set_banner(result, "", "")
	_say("", "", UI.INK, 0.0)
	sheet["root"].visible = false
	gallery_root.visible = false
	white = 0.0
	paper_y = 760.0
	end_head = ""
	end_text = ""
	cam.fov = 70.0
	sons.music_on(false)
	_setup_text()


# Tela de espera: sozinho (joga com robos, abre sala ou conecta), host ou cliente.
func _setup_text() -> void:
	if state != SETUP:
		return
	setup_root.visible = true
	f_status.text = status
	ip_root.visible = typing_ip
	sizes_root.visible = false
	modes_root.visible = false
	f_head.position.y = 290.0
	f_body.position.y = 324.0
	f_head.text = ""
	f_body.text = ""
	var marked := size_i if total_override < 2 else -1
	var n := _total()
	if net_mode == "host":
		n = _seats()
		l_round.text = "SALA ABERTA  -  PORTA %d" % port
		sizes_root.visible = true
		f_sizes.text = "LUGARES  (robos completando: %d)" % (n - lobby.size())
		if n != SIZES[size_i]:
			marked = -1
			f_sizes.text = "LUGARES: %d  (tem mais gente que o escolhido; robos: 0)" % n
		l_setup_info.text = "Todo mundo joga a rodada inteira. Meta: %d cadastros ou %d s." % [QUOTA, int(ROUND_TIME)]
		f_head.position.y = 440.0
		f_body.position.y = 474.0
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
			f_body.text = "Na sala (%d): %s\n\nLugares: %d (robos completam)." % [lobby_names.size(), ", ".join(lobby_names), lobby_seats]
		_keys("client")
	elif typing_ip:
		l_round.text = "CONECTAR NUMA SALA"
		f_head.text = "CONECTAR NUMA SALA"
		f_body.text = "Digite o IP do host (o do Radmin) e aperte ENTER."
		_keys("ip")
	else:
		l_round.text = "PROPOSTA 0842  -  RECADASTRAMENTO FACIAL"
		sizes_root.visible = true
		modes_root.visible = true
		f_sizes.text = "VOLUNTARIOS"
		l_setup_info.text = "Voce e %d robos. Todo mundo joga a rodada inteira. Meta: %d cadastros ou %d s." % [n - 1, QUOTA, int(ROUND_TIME)]
		_keys("setup")
	for i in size_boxes.size():
		var on: bool = i == marked
		size_boxes[i].add_theme_stylebox_override("panel", UI.box(UI.WARN if on else Color(0, 0, 0, 0), UI.INK, 4 if on else 2, 3))


# ---------------------------------------------------------------- rodada

func _random_cfg(i: int) -> Dictionary:
	return {
		"skin": SKINS[rng.randi() % SKINS.size()], "hair": HAIRS[rng.randi() % HAIRS.size()], "wing": WINGS[i % WINGS.size()],
		"hair_style": STYLES[rng.randi() % STYLES.size()], "number": "%04d" % (rng.randi() % 10000),
		"mustache": rng.randf() < 0.2, "glasses": rng.randf() < 0.2, "detail": true,
	}


# Host (ou jogo sozinho): decide quem joga e qual e a sala; _build_round monta.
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
	var names := NAMES.duplicate()
	for i in range(names.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var tmp = names[i]
		names[i] = names[j]
		names[j] = tmp
	# as pessoas caem em lugares sorteados da roda (senao o host nasceria sempre no mesmo canto)
	var seats: Array = []
	for i in n:
		seats.append(i)
	for i in range(n - 1, 0, -1):
		var j2 := rng.randi() % (i + 1)
		var t2 = seats[i]
		seats[i] = seats[j2]
		seats[j2] = t2
	roster = []
	for i in n:
		var cfg := _random_cfg(i)
		cfg["name"] = str(names[i % names.size()])
		roster.append({"name": cfg["name"], "peer": 0, "cfg": cfg})
	for h in humans.size():
		var k: int = seats[h]
		roster[k]["peer"] = int(humans[h]["peer"])
		roster[k]["name"] = str(humans[h]["name"])
		roster[k]["cfg"]["name"] = str(humans[h]["name"])
	round_info = {"roster": roster, "seed": rng.randi() & 0x7FFFFFFF, "n": n, "time": round_time, "quota": quota}
	_build_round(round_info, {})
	if net_mode == "host":
		rpc("net_start", round_info, {})
		_send_lobby()


func _clear_round() -> void:
	for c in chars:
		c.queue_free()
	chars.clear()
	ai.clear()
	inputs.clear()
	peer_slot.clear()
	step_acc.clear()
	was_floor.clear()
	was_slide.clear()
	feed.clear()
	for l in feed_lines:
		l.text = ""
	for p in gallery_root.get_children():
		p.queue_free()
	photos.clear()
	me = null
	winner = -1
	top_score = 0
	net_tick = 0
	play_t = 0.0
	aim_t = -1
	aim_why = 0
	n_shots = 0
	n_hits = 0
	n_blinds = 0
	n_psiu = 0
	n_taps = 0
	n_claims = 0
	n_why = [0, 0, 0, 0, 0, 0, 0]
	last_beep = -1


# Monta a rodada a partir do aviso de comeco. Roda igual no host e no cliente (no cliente os
# bonecos dos outros sao marionetes). sync so vem pra quem entrou com a rodada andando.
func _build_round(info: Dictionary, sync: Dictionary) -> void:
	_clear_round()
	round_info = info
	roster = info["roster"]
	round_n += 1
	var n := int(info["n"])
	round_time = float(info.get("time", ROUND_TIME))
	quota = int(info.get("quota", QUOTA))
	_new_sala(n, int(info["seed"]))
	var my_id := _my_id()
	for i in roster.size():
		var r: Dictionary = roster[i]
		var c = Preso.new()
		add_child(c)
		var cfg: Dictionary = r["cfg"]
		c.setup(sala, i, cfg, sala.spawns[i])
		c.human = int(r["peer"]) != 0
		c.puppet = net_mode == "client"
		chars.append(c)
		inputs[c] = {"move": Vector2.ZERO, "bits": 0, "yaw": c.yaw, "pitch": 0.0, "held": 0, "seq": 0, "tgt": -1}
		step_acc[c] = 0.0
		was_floor[c] = true
		was_slide[c] = false
		if int(r["peer"]) == my_id and not bots_only:
			me = c
		if net_mode != "client":
			if c.human:
				peer_slot[int(r["peer"])] = i
			else:
				ai[c] = Robo.new_ai(c, i, rng)
	state = INTRO
	state_t = 0.0
	if sync.has("state"):
		state = int(sync["state"])
		play_t = float(sync.get("t", 0.0))
		var sc: Array = sync.get("scores", [])
		var tk: Array = sync.get("taken", [])
		for i in mini(sc.size(), chars.size()):
			chars[i].score = int(sc[i])
			chars[i].taken = int(tk[i])
	setup_root.visible = false
	sheet["root"].visible = true
	gallery_root.visible = false
	UI.set_stamp(stamp, "")
	UI.set_banner(result, "", "")
	cam.fov = FOV
	white = 0.0
	if me != null:
		cam_yaw = me.yaw
		cam_pitch = 0.0
		me.puppet = false
		maos.set_skin(cfg_color(me.cfg, "skin"))
		card["name"].text = me.nome
		if test_keys == null:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_keys("joga")
	else:
		spec_i = 0
		_keys("robos" if bots_only else "assiste")
	card["root"].visible = me != null
	UI.show_bar(cover_bar, me != null)
	_hud_play(true)
	l_round.text = "PROPOSTA 0842  -  RECADASTRAMENTO FACIAL"
	if state == INTRO:
		_say("CADASTRE OS COLEGAS", "Fotografe o ROSTO dos outros e esconda o seu. As cameras ligam em instantes.", UI.INK, INTRO_TIME)
	_update_list()
	sons.music_on(not music_off)


func cfg_color(cfg: Dictionary, key: String) -> Color:
	var v = cfg.get(key, Color(0.89, 0.79, 0.68))
	return v if v is Color else Color(0.89, 0.79, 0.68)


func is_priority(c) -> bool:
	return top_score >= 2 and c.score == top_score


func _emit(kind: String, a: Dictionary) -> void:
	_apply_fx(kind, a)
	if net_mode == "host":
		rpc("net_fx", kind, a)


func _apply_fx(kind: String, a: Dictionary) -> void:
	match kind:
		"ini":
			state = PLAY
			state_t = 0.0
			play_t = 0.0
			_say("CAMERAS LIGADAS", "Sorria: e proibido.", UI.INK, 1.4)
			sons.ui("bip2")
		"foto":
			_fx_foto(a)
		"psiu":
			_fx_psiu(a)
		"cutuca":
			_fx_cutuca(a)
		"emote":
			var ei := int(a.get("i", -1))
			if ei >= 0 and ei < chars.size():
				chars[ei].emote = EmoteWheel.id_of(int(a.get("k", -1)))
				chars[ei].emote_t = EmoteWheel.time_of(int(a.get("k", -1)))
		"fim":
			_fx_fim(a)


# ---------------------------------------------------------------- a foto

# O que a camera de `s` pega agora. Devolve [alvo, motivo]: motivo 0 = foto valida;
# alvo -1 = ninguem na moldura. E a regra do jogo inteira; o host decide com ela, e cada
# maquina usa a mesma conta pra pintar a moldura de quem esta jogando.
func judge(s) -> Array:
	var eye: Vector3 = s.eye()
	var best := -1
	var best_a := 9.0
	var bad := -1
	var bad_a := 9.0
	var bad_why := 0
	var duo := chars.size() <= 2
	var cp := cos(s.pitch)
	for t in chars:
		if t == s:
			continue
		var to: Vector3 = t.face() - eye
		var d := to.length()
		if d > RANGE + 6.0 or d < 0.05:
			continue
		# a cabeca tem tamanho: de perto cabe mais folgada na moldura
		var slack := atan(0.13 / d)
		var ay := absf(wrapf(atan2(-to.x, -to.z) - s.yaw, -PI, PI)) * cp
		var ap := absf(asin(clampf(to.y / d, -1.0, 1.0)) - s.pitch)
		if ay > FRAME_H + slack or ap > FRAME_V + slack:
			continue
		if not sala.los(eye, t.face()):
			continue
		var flat := Vector3(-to.x, 0.0, -to.z)
		var fl := flat.length()
		var facing: float = 1.0 if fl < 0.2 else t.forward().dot(flat / fl)
		var why := 0
		if d > RANGE:
			why = 5
		elif t.covering:
			why = 2
		elif t.blind_t > 0.0:
			why = 3
		elif facing < FACE_COS:
			why = 1
		elif not duo and s.last_target == t.idx:
			why = 4
		var ang := ay + ap
		if why == 0:
			if ang < best_a:
				best_a = ang
				best = t.idx
		elif ang < bad_a:
			bad_a = ang
			bad = t.idx
			bad_why = why
	if best >= 0:
		return [best, 0]
	return [bad, bad_why]


# A rede atrasa: quem joga de cliente ve os outros ~0,1 s no passado, e um alvo correndo ja saiu
# da moldura na conta do host. Entao o cliente manda junto com o clique QUEM estava valendo na
# tela dele, e o host aceita se a foto e plausivel (folga maior de moldura, rosto e alcance).
# O que nao tem folga: rosto tampado, cego, repetido e parede no meio valem como estao no host.
func _judge_claim(s, ti: int) -> bool:
	if ti < 0 or ti >= chars.size() or chars[ti] == s:
		return false
	var t = chars[ti]
	var eye: Vector3 = s.eye()
	var to: Vector3 = t.face() - eye
	var d := to.length()
	if d > RANGE + 1.5 or d < 0.05 or t.covering or t.blind_t > 0.0:
		return false
	if chars.size() > 2 and s.last_target == ti:
		return false
	var slack := atan(0.9 / d)       # ate ~0,9 m de diferenca entre as duas telas
	var ay := absf(wrapf(atan2(-to.x, -to.z) - s.yaw, -PI, PI)) * cos(s.pitch)
	var ap := absf(asin(clampf(to.y / d, -1.0, 1.0)) - s.pitch)
	if ay > FRAME_H + slack or ap > FRAME_V + slack:
		return false
	var flat := Vector3(-to.x, 0.0, -to.z)
	var fl := flat.length()
	if fl > 0.2 and t.forward().dot(flat / fl) < FACE_COS - 0.3:
		return false
	return sala.los(eye, t.face())


# Host: `s` apertou o botao. Decide se valeu, quem ficou cego, e avisa todo mundo.
func _resolve_foto(s) -> void:
	var j := judge(s)
	var ti := int(j[0])
	var why := int(j[1])
	if (ti < 0 or why != 0) and s.human and s != me:
		var claim := int(inputs[s]["tgt"])
		if _judge_claim(s, claim):
			ti = claim
			why = 0
			n_claims += 1
	n_shots += 1
	s.n_shots += 1
	n_why[why if ti >= 0 else 6] += 1
	var pts := 0
	var blinds: Array = []
	var eye: Vector3 = s.eye()
	if ti >= 0 and why == 0:
		var t = chars[ti]
		pts = 2 if is_priority(t) else 1
		s.score += pts
		t.taken += 1
		s.last_target = ti
		t.blind_t = BLIND_HIT
		blinds.append(ti)
		blinds.append(int(BLIND_HIT * 10.0))
		n_hits += 1
	# o flash cega tambem quem estava olhando pra ele (mesmo se a foto nao valeu)
	for k in chars:
		if k == s or (ti >= 0 and why == 0 and k.idx == ti) or k.covering:
			continue
		var to: Vector3 = eye - k.eye()
		var d := to.length()
		if d > BLIND_DIST or d < 0.05:
			continue
		var vd: Vector3 = k.view_dir()
		if vd.dot(to / d) < BLIND_COS:
			continue
		if not sala.los(k.eye(), eye):
			continue
		var b := BLIND_NEAR * (1.0 - 0.5 * d / BLIND_DIST)
		if b > k.blind_t:
			k.blind_t = b
			blinds.append(k.idx)
			blinds.append(int(b * 10.0))
			n_blinds += 1
	top_score = 0
	for c in chars:
		top_score = maxi(top_score, c.score)
	_emit("foto", {"s": s.idx, "t": ti if why == 0 else -1, "x": ti, "why": why, "pts": pts, "sc": s.score, "b": blinds})
	if s.score >= quota and state == PLAY:
		_finish()


func _fx_foto(a: Dictionary) -> void:
	var si := int(a["s"])
	if si < 0 or si >= chars.size():
		return
	var s = chars[si]
	var ti := int(a["t"])
	var pts := int(a["pts"])
	s.shot_t = 0.0
	if s != me or net_mode != "client":
		s.cd = Preso.SHOT_CD
	_flash_at(s)
	# a foto de verdade: recorte da minha tela ANTES de o clarao aparecer nela
	if s == me and ti >= 0:
		_take_picture(chars[ti].nome, pts)
	if net_mode == "client":
		if ti >= 0 and ti < chars.size():
			s.score = int(a["sc"])
			chars[ti].taken += 1
			s.last_target = ti
		top_score = 0
		for c in chars:
			top_score = maxi(top_score, c.score)
	var bl: Array = a.get("b", [])
	var k := 0
	while k + 1 < bl.size():
		var bi := int(bl[k])
		var bt := float(bl[k + 1]) / 10.0
		if bi >= 0 and bi < chars.size():
			var bc = chars[bi]
			bc.blind_t = maxf(bc.blind_t, bt)
			if bc == _view_char():
				white = 1.0
				sons.ui("zumbido", 1.0, -4.0)
		k += 2
	if s == me:
		sons.ui("clique", 1.0, -3.0)
	else:
		sons.play3d("clique", s.pos + Vector3.UP * 1.4, 0.92 + 0.02 * float(si % 7))
	if ti >= 0 and ti < chars.size():
		var t = chars[ti]
		_feed("%s cadastrou %s%s" % [s.nome, t.nome, "  (PRIORITARIO, vale 2)" if pts > 1 else ""])
		if s == me:
			sons.ui("ok")
			_hint("CADASTRADO: %s  (+%d)" % [t.nome, pts], UI.GREEN, 1.6)
		if t == me:
			sons.ui("voce")
			_say("VOCE FOI CADASTRADO", "%s pegou o seu rosto. +1 dia de pena." % s.nome, UI.RED, 2.0)
		_update_list()
	elif s == me:
		var why := int(a["why"])
		sons.ui("nao", 1.0, -6.0)
		_hint("FOTO INVALIDA: %s" % (str(WHY[why]) if why > 0 and why < WHY.size() else "NINGUEM NA MOLDURA"), UI.WARN, 1.3)


func _flash_at(s) -> void:
	var at: Vector3 = s.pos + Vector3.UP * (s.eye_h() - 0.25) + s.forward() * 0.35
	var l: OmniLight3D = lights[light_i]
	var b: Dictionary = bursts[light_i]
	light_i = (light_i + 1) % lights.size()
	l.position = at
	l.light_energy = 7.0
	b["t"] = 0.0
	var node: MeshInstance3D = b["node"]
	node.position = at
	node.visible = s != _view_char()


func _fx_psiu(a: Dictionary) -> void:
	var i := int(a["i"])
	if i < 0 or i >= chars.size():
		return
	var c = chars[i]
	n_psiu += 1
	if c == me:
		sons.ui("psiu", 1.0, -4.0)
	else:
		sons.play3d("psiu", c.pos + Vector3.UP * 1.5, 0.92 + 0.03 * float(i % 6), 3.0)
	if net_mode != "client":
		for o in chars:
			if o != c and ai.has(o) and not o.human:
				Robo.hear(self, o, ai[o], c.pos)


# Quem `s` alcanca pra cutucar: o mais perto ate TAP_REACH, mais ou menos na frente dele.
func tap_target(s) -> int:
	var best := -1
	var bd := Preso.TAP_REACH
	var fw: Vector3 = s.forward()
	for t in chars:
		if t == s or absf(t.pos.y - s.pos.y) > 1.0:
			continue
		var to := Vector3(t.pos.x - s.pos.x, 0.0, t.pos.z - s.pos.z)
		var d := to.length()
		if d < bd and d > 0.01 and fw.dot(to / d) > 0.35:
			bd = d
			best = t.idx
	return best


# Host: cutucao no ombro. O cutucado vira de frente pra quem cutucou (robo na hora; gente,
# a propria tela dela gira quando o aviso chega).
func _resolve_tap(s) -> void:
	var ti := tap_target(s)
	if ti < 0:
		return
	s.tap_cd = Preso.TAP_CD
	n_taps += 1
	_emit("cutuca", {"s": s.idx, "t": ti})


func _fx_cutuca(a: Dictionary) -> void:
	var si := int(a["s"])
	var ti := int(a["t"])
	if si < 0 or si >= chars.size() or ti < 0 or ti >= chars.size():
		return
	var s = chars[si]
	var t = chars[ti]
	var to: Vector3 = s.pos - t.pos
	var yaw := atan2(-to.x, -to.z)
	if s == me or t == me:
		sons.ui("cutuca", 1.0, -3.0)
	else:
		sons.play3d("cutuca", t.pos + Vector3.UP * 1.4)
	if t == me:
		force_yaw = yaw
		force_t = 0.32
		_hint("%s CUTUCOU O SEU OMBRO" % s.nome, UI.RED, 1.4)
	elif s == me:
		s.tap_cd = Preso.TAP_CD
		_hint("CUTUCOU %s" % t.nome, UI.GREEN, 1.0)
	if net_mode != "client" and ai.has(t) and not t.human:
		Robo.poke(self, t, ai[t], yaw)


func _hint(txt: String, col: Color, secs: float) -> void:
	l_hint.text = txt
	l_hint.add_theme_color_override("font_color", col)
	hint_t = secs


func _feed(txt: String) -> void:
	feed.append(txt)
	if feed.size() > feed_lines.size():
		feed.pop_front()
	for i in feed_lines.size():
		var l: Label = feed_lines[i]
		l.text = str(feed[i]) if i < feed.size() else ""


# Recorta da tela o que estava dentro da moldura na hora do clique: essa e a 3x4 que vai pro
# canto da tela e pra galeria do fim. Sem tela (teste) nao tem o que recortar.
func _take_picture(who: String, pts: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var tex := get_viewport().get_texture()
	if tex == null:
		return
	var img := tex.get_image()
	if img == null or img.is_empty():
		return
	var k := float(img.get_height()) / 720.0
	var hw := visor.hw * 1.35 * k
	var hh := visor.hh * 1.35 * k
	var c := Vector2(img.get_width(), img.get_height()) * 0.5
	var r := Rect2i(int(c.x - hw), int(c.y - hh), int(hw * 2.0), int(hh * 2.0))
	var crop := img.get_region(r)
	crop.resize(130, 170, Image.INTERPOLATE_BILINEAR)
	var it := ImageTexture.create_from_image(crop)
	if photos.size() < 8:
		photos.append({"tex": it, "name": who})
	pola_tex.texture = it
	pola_cap.text = "%s  +%d" % [who, pts]
	pola_root.visible = true
	pola_t = 3.5


func _update_list() -> void:
	var order: Array = chars.duplicate()
	order.sort_custom(func(x, y): return x.score > y.score if x.score != y.score else x.idx < y.idx)
	var s := ""
	for c in order:
		s += "%2d  %s%s%s\n" % [c.score, c.nome, " (voce)" if c == me else "", "  x2" if is_priority(c) else ""]
	UI.set_sheet(sheet, s, 23.5)
	sheet["title"].text = "CADASTROS  (meta %d)" % quota
	for c in chars:
		c.star.visible = is_priority(c) and c != _view_char() and state != END
	if me != null:
		card["sub"].text = "%d cadastro%s   -   fotografado %d x" % [me.score, "" if me.score == 1 else "s", me.taken]


# ---------------------------------------------------------------- fim

func _finish() -> void:
	var best = null
	for c in chars:
		if best == null or c.score > best.score or (c.score == best.score and c.taken < best.taken):
			best = c
	var sc: Array = []
	var tk: Array = []
	for c in chars:
		sc.append(c.score)
		tk.append(c.taken)
	_emit("fim", {"win": best.idx, "scores": sc, "taken": tk, "t": play_t})


func _fx_fim(a: Dictionary) -> void:
	winner = int(a["win"])
	var sc: Array = a["scores"]
	var tk: Array = a["taken"]
	for i in mini(chars.size(), sc.size()):
		chars[i].score = int(sc[i])
		chars[i].taken = int(tk[i])
	top_score = 0
	for c in chars:
		top_score = maxi(top_score, c.score)
	state = END
	state_t = 0.0
	if net_mode == "local":
		Engine.time_scale = 1.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if wheel.visible:
		wheel.close()
	for c in chars:
		c.end_pose = "torcida" if c.idx == winner else "triste"
		c.blind_t = 0.0
		c.covering = false
		c.set_view(false)
	maos.visible = false
	white = 0.0
	_hud_play(false)
	_say("", "", UI.INK, 0.0)
	l_round.text = "PROPOSTA 0842  -  RESULTADO"
	UI.set_stamp(stamp, "APROVADO PARA USO NA POPULACAO")
	sons.ui("carimbo")
	var w = chars[winner] if winner >= 0 and winner < chars.size() else null
	end_head = "CADASTRADOR DO MES: %s" % (w.nome if w != null else "?")
	var total := 0
	for c in chars:
		total += c.score
	var ws: int = w.score if w != null else 0
	end_text = "%s fez %d cadastro%s%s. Rostos no sistema: %d. Reclamacoes registradas: 0 (o guiche estava fechado)." % [
		w.nome if w != null else "?", ws, "" if ws == 1 else "s", " e bateu a meta" if ws >= quota else "", total]
	if me != null:
		var pena: int = me.taken - me.score
		end_text += "\nVoce: %d cadastro%s, fotografado %d vez%s. Pena %s em %d dia%s." % [me.score, "" if me.score == 1 else "s", me.taken, "" if me.taken == 1 else "es",
			"reduzida" if pena < 0 else ("acrescida" if pena > 0 else "mantida"), absi(pena), "" if absi(pena) == 1 else "s"]
	UI.set_banner(result, end_head, end_text)
	_keys("fim" if net_mode == "local" else ("fim_host" if net_mode == "host" else "fim_client"))
	_update_list()
	_show_gallery()
	sons.music_on(false)


# As fotos que voce tirou, lado a lado (a folha de cadastro).
func _show_gallery() -> void:
	for p in gallery_root.get_children():
		p.queue_free()
	gallery_root.visible = photos.size() > 0
	var n := mini(photos.size(), 6)
	UI.chip(gallery_root, "SUAS FOTOS", Vector2(28.0, 70.0), Vector2(236.0, 26.0), 16, UI.WARN)
	for i in n:
		var ph: Dictionary = photos[i]
		var pos := Vector2(28.0 + float(i % 2) * 122.0, 102.0 + float(i / 2) * 128.0)
		var pn := UI.panel(gallery_root, pos, Vector2(114.0, 122.0), "paper")
		pn.rotation = (float(i % 3) - 1.0) * 0.03
		var tr := TextureRect.new()
		tr.texture = ph["tex"]
		# expand_mode antes do tamanho: senao o tamanho minimo vira o da textura e a foto vaza do papel
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.position = Vector2(22.0, 6.0)
		tr.size = Vector2(70.0, 92.0)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pn.add_child(tr)
		UI.text(pn, str(ph["name"]), Vector2(4.0, 98.0), Vector2(106.0, 22.0), 15, UI.INK, HORIZONTAL_ALIGNMENT_CENTER)


# ---------------------------------------------------------------- comandos

# O que esta apertado agora: [direcao no mundo, bits, giro, inclinacao].
# bits: 1 foto, 2 tampa o rosto, 4 pulo, 8 desliza/abaixa, 16 psiu, 32 cutucao. E isso que o cliente manda
# pro host; quem transforma "apertado" em "acabou de apertar" e quem julga a foto e o host.
func _read_keys() -> Array:
	if test_keys != null:
		return test_keys
	if typing_ip or wheel.visible:
		return [Vector2.ZERO, 0, cam_yaw, cam_pitch]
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
	var fwd := Vector2(-sin(cam_yaw), -cos(cam_yaw))
	var right := Vector2(cos(cam_yaw), -sin(cam_yaw))
	var w := (right * mx + fwd * mf).limit_length(1.0)
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var bits := 0
	if (captured and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)) or Input.is_physical_key_pressed(KEY_J):
		bits |= 1
	if (captured and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)) or Input.is_physical_key_pressed(KEY_Q):
		bits |= 2
	if Input.is_physical_key_pressed(KEY_SPACE):
		bits |= 4
	if Input.is_physical_key_pressed(KEY_SHIFT) or Input.is_physical_key_pressed(KEY_CTRL):
		bits |= 8
	if Input.is_physical_key_pressed(KEY_F):
		bits |= 16
	if Input.is_physical_key_pressed(KEY_E) or (captured and Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)):
		bits |= 32
	return [w, bits, cam_yaw, cam_pitch]


# Transforma o que a pessoa esta apertando no comando do boneco dela.
func _cmd_from(c, k: Array) -> Dictionary:
	var out := Preso.blank()
	var io: Dictionary = inputs[c]
	var bits := int(k[1])
	var fresh := bits & ~int(io["held"])
	io["held"] = bits
	var mv: Vector2 = k[0]
	out["move"] = mv.limit_length(1.0)
	out["yaw"] = float(k[2])
	out["pitch"] = float(k[3])
	out["shoot"] = (fresh & 1) != 0
	out["cover"] = (bits & 2) != 0
	out["jump"] = (bits & 4) != 0
	out["duck"] = (bits & 8) != 0
	out["psiu"] = (fresh & 16) != 0
	out["tap"] = (fresh & 32) != 0
	return out


func _idle_cmd(c) -> Dictionary:
	var out := Preso.blank()
	out["yaw"] = c.yaw
	out["pitch"] = c.pitch
	return out


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and not event.echo and event.physical_keycode == KEY_B and not typing_ip:
		if event.pressed:
			if me != null and (state == PLAY or state == INTRO):
				wheel.open()
		elif wheel.visible:
			var pick: int = wheel.close()
			if pick >= 0 and me != null:
				if net_mode == "client":
					rpc_id(1, "net_emote_req", pick)
				else:
					_host_emote(me.idx, pick)
	if wheel.visible and (event is InputEventMouseMotion or event is InputEventMouseButton):
		if event is InputEventMouseMotion:
			wheel.feed(event.relative)
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and me != null:
		cam_yaw = wrapf(cam_yaw - event.relative.x * 0.0024, -PI, PI)
		cam_pitch = clampf(cam_pitch - event.relative.y * 0.0024, -1.45, 1.45)
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and (state == INTRO or state == PLAY):
		if me != null and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif me == null:
			spec_i += 1
			_update_list()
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
		if key == KEY_M and not typing_ip and state != SETUP:
			music_off = not music_off
			sons.music_on(not music_off and state != END)
		if state == SETUP and net_mode != "client" and not typing_ip:
			if key >= KEY_1 and key <= KEY_4:
				size_i = key - KEY_1
				if net_mode == "host":
					_send_lobby()
				else:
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


func _host_emote(i: int, k: int) -> void:
	if i < 0 or i >= chars.size() or EmoteWheel.id_of(k) == "" or (state != PLAY and state != INTRO):
		return
	if chars[i].blind_t > 0.0:
		return
	_emit("emote", {"i": i, "k": k})


# ---------------------------------------------------------------- passo

func _physics_process(delta: float) -> void:
	_net_pump()
	state_t += delta
	clock += delta
	if state == SETUP:
		return
	if net_mode == "client":
		_client_tick(delta)
	else:
		match state:
			INTRO:
				_tick_chars(delta)
				if state_t >= INTRO_TIME:
					_emit("ini", {})
			PLAY:
				play_t += delta
				_tick_chars(delta)
				if state == PLAY and play_t >= round_time:
					_finish()
			END:
				_tick_chars(delta)
		if net_mode == "host":
			_host_send()
	_watch(delta)
	_update_aim()


func _tick_chars(delta: float) -> void:
	for c in chars:
		if state == END:
			c.cmd = _idle_cmd(c)
		elif c == me:
			c.cmd = _cmd_from(c, _read_keys())
		elif c.human:
			var io: Dictionary = inputs[c]
			c.cmd = _cmd_from(c, [io["move"], io["bits"], io["yaw"], io["pitch"]])
			c.ack = int(io["seq"])
		else:
			c.cmd = Robo.think(self, c, ai[c], delta)
		c.armed = state == PLAY
		c.step(delta)
	_separate()
	for c in chars:
		if c.events.is_empty():
			continue
		var evs: Array = c.events.duplicate()
		c.events.clear()
		if state != PLAY:
			continue
		for ev in evs:
			if ev == "foto":
				_resolve_foto(c)
			elif ev == "psiu":
				_emit("psiu", {"i": c.idx})
			elif ev == "cutuca":
				_resolve_tap(c)


# Dois bonecos nao ocupam o mesmo lugar: cada um cede metade. (So no host; o cliente recebe
# o resultado pela correcao da previsao.)
func _separate() -> void:
	var n := chars.size()
	var min_d := Preso.R * 1.8
	for i in n:
		var a = chars[i]
		for j in range(i + 1, n):
			var b = chars[j]
			var dx: float = b.pos.x - a.pos.x
			var dz: float = b.pos.z - a.pos.z
			var d2 := dx * dx + dz * dz
			if d2 >= min_d * min_d or absf(a.pos.y - b.pos.y) > 1.5:
				continue
			var d := sqrt(d2)
			if d < 0.001:
				dx = 1.0
				dz = 0.0
				d = 1.0
			var push := (min_d - d) * 0.5
			a.pos.x -= dx / d * push
			a.pos.z -= dz / d * push
			b.pos.x += dx / d * push
			b.pos.z += dz / d * push
			a.pos = sala.push_out(a.pos, Preso.R, a.pos.y)
			b.pos = sala.push_out(b.pos, Preso.R, b.pos.y)


# Sons de movimento e bips, tirados do que cada boneco esta fazendo (igual no host e no cliente).
func _watch(delta: float) -> void:
	var v = _view_char()
	for c in chars:
		var mine: bool = c == v
		var fl: bool = c.on_floor
		if fl and not bool(was_floor[c]):
			if mine:
				sons.ui("pouso", 1.0, -8.0)
			else:
				sons.play3d("pouso", c.pos, 1.0, -6.0)
		elif not fl and bool(was_floor[c]) and c.vel.y > 2.0 and mine:
			sons.ui("pulo", 1.0, -14.0)
		was_floor[c] = fl
		if c.sliding and not bool(was_slide[c]):
			if mine:
				sons.ui("desliza", 1.0, -6.0)
			else:
				sons.play3d("desliza", c.pos, 1.0, -3.0)
		was_slide[c] = c.sliding
		if fl and not c.sliding:
			step_acc[c] = float(step_acc[c]) + c.flat_speed() * delta
			if float(step_acc[c]) > 2.3:
				step_acc[c] = 0.0
				if mine:
					sons.ui("passo", randf_range(0.9, 1.1), -15.0)
				elif v != null and c.pos.distance_to(v.pos) < 12.0:
					sons.play3d("passo", c.pos, randf_range(0.85, 1.05), -7.0)
	if me != null:
		if me.covering != was_cover:
			sons.ui("papel", 1.0 if me.covering else 0.8, -6.0)
			was_cover = me.covering
		var ready: bool = me.cd <= 0.0
		if ready and not was_ready and state == PLAY:
			sons.ui("pronto", 1.0, -10.0)
		was_ready = ready
	if state == INTRO:
		var left := int(ceil(INTRO_TIME - state_t))
		if left != last_beep and left <= 3 and left >= 1:
			last_beep = left
			sons.ui("bip", 1.0, -6.0)
	elif state == PLAY:
		var rem := int(ceil(round_time - play_t))
		if rem <= 5 and rem >= 1 and rem != last_beep:
			last_beep = rem
			sons.ui("bip", 1.2, -6.0)


# O que a minha moldura esta pegando (pra pintar de verde/amarelo). So desenho: quem decide e o host.
func _update_aim() -> void:
	aim_t = -1
	aim_why = 0
	if me == null or state != PLAY:
		return
	var j := judge(me)
	aim_t = int(j[0])
	aim_why = int(j[1])


# Quem a camera esta dentro: voce; se voce nao esta na rodada, alguem (clique troca).
func _view_char():
	if me != null:
		return me
	if chars.is_empty():
		return null
	return chars[spec_i % chars.size()]


func _process(delta: float) -> void:
	say_t -= delta
	if say_t <= 0.0 and banner["root"].visible:
		UI.set_banner(banner, "", "")
	if state == SETUP:
		# vitrine: a camera roda devagar por cima da sala de exemplo
		orbit += delta * 0.12
		var r: float = sala.half * 0.75
		cam.position = Vector3(cos(orbit) * r, 3.0, sin(orbit) * r)
		cam.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)
		return
	var v = _view_char()
	if v == null:
		return
	_update_fx(delta)
	if state == END:
		_end_camera(delta)
		return
	for c in chars:
		c.set_view(c == v)
	if force_t > 0.0 and v == me:
		# levei um cutucao: o corpo vira sozinho (o mouse continua valendo por cima)
		force_t -= delta
		cam_yaw = lerp_angle(cam_yaw, force_yaw, 1.0 - exp(-delta * 16.0))
		cam_pitch = lerpf(cam_pitch, 0.0, 1.0 - exp(-delta * 8.0))
	var yaw: float = cam_yaw if v == me else v.yaw
	var pitch: float = cam_pitch if v == me else v.pitch
	var sp: float = v.flat_speed()
	# balanco do passo (pouco: e pra sentir o chao, nao pra enjoar) e afundada do pouso
	if v.on_floor and not v.sliding:
		bob_ph += delta * (3.0 + sp * 1.25)
	var bob := sin(bob_ph * 2.0) * 0.018 * clampf(sp / Preso.RUN, 0.0, 1.0)
	var land := 0.0
	if v.land_t < 0.22:
		land = sin(v.land_t / 0.22 * PI) * clampf(v.land_v * 0.012, 0.0, 0.14)
	# a posicao do olho sai direto dos dois ultimos passos da fisica (o _process do boneco roda
	# depois deste e a camera ficaria um quadro atrasada em relacao ao giro)
	var base: Vector3 = v.prev_pos.lerp(v.pos, clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0))
	var eye_pos: Vector3 = base + Vector3(0.0, v.eye_h() + bob - land, 0.0)
	# inclina de leve pro lado em que esta andando de lado; mais no deslize
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var lat: float = v.vel.dot(right)
	var want_roll := clampf(-lat * 0.004, -0.03, 0.03) + (0.045 if v.sliding else 0.0)
	cam_roll = lerpf(cam_roll, want_roll, 1.0 - exp(-delta * 9.0))
	cam.position = eye_pos
	cam.rotation = Vector3(pitch, yaw, cam_roll)
	var want_fov := FOV + clampf((sp - Preso.RUN) * 2.4, 0.0, 12.0)
	cam.fov = lerpf(cam.fov, want_fov, 1.0 - exp(-delta * 7.0))
	maos.visible = true
	maos.tick(delta, v, yaw, pitch)
	_update_hud(delta, v)


func _end_camera(delta: float) -> void:
	orbit += delta * 0.35
	var w = chars[winner] if winner >= 0 and winner < chars.size() else chars[0]
	var focus: Vector3 = w.position + Vector3.UP * 1.1
	cam.fov = lerpf(cam.fov, 60.0, clampf(delta * 5.0, 0.0, 1.0))
	# gira em volta de quem ganhou; se tem coisa no meio, chega mais perto
	var want: Vector3 = focus
	for r in [3.6, 2.7, 1.9, 1.2]:
		var rr: float = r
		want = focus + Vector3(cos(orbit) * rr, 0.7, sin(orbit) * rr)
		if absf(want.x) < sala.half - 0.4 and absf(want.z) < sala.half - 0.4 and sala.los(focus, want):
			break
	cam.position = want
	cam.look_at(focus, Vector3.UP)
	white_rect.color.a = 0.0
	paper_root.position.y = 760.0


func _update_fx(delta: float) -> void:
	for l in lights:
		var ol: OmniLight3D = l
		if ol.light_energy > 0.0:
			ol.light_energy = maxf(0.0, ol.light_energy - delta * 45.0)
	for b in bursts:
		var t := float(b["t"]) + delta
		b["t"] = t
		var node: MeshInstance3D = b["node"]
		if t < 0.16:
			var u := t / 0.16
			node.scale = Vector3.ONE * (0.5 + u * 1.6)
			var m: StandardMaterial3D = b["mat"]
			m.albedo_color.a = (1.0 - u) * 0.9
		elif node.visible:
			node.visible = false


func _update_hud(delta: float, v) -> void:
	# tela branca: cheia enquanto falta mais de meio segundo de cegueira, depois some
	var want_white := clampf(v.blind_t / 0.55, 0.0, 1.0)
	white = want_white if want_white > white else maxf(want_white, white - delta * 2.5)
	white_rect.color.a = white
	# formulario sobe na frente da tela (o seu responde na hora; o host confirma depois)
	var cov: bool = v.covering
	paper_y = lerpf(paper_y, 26.0 if cov else 760.0, 1.0 - exp(-delta * (22.0 if cov else 16.0)))
	paper_root.position.y = paper_y
	paper_root.rotation = -0.02 + (paper_y / 760.0) * 0.08
	var left := round_time - play_t if state == PLAY else round_time
	l_timer.text = "%d:%02d" % [int(left) / 60, int(left) % 60]
	l_timer.add_theme_color_override("font_color", UI.RED if left <= 10.0 and state == PLAY else UI.PAPER)
	hint_t -= delta
	pola_t -= delta
	if pola_t <= 0.0:
		pola_root.visible = false
	if v == me:
		UI.set_bar(cover_bar, me.cover_m, UI.RED if me.cover_lock else UI.PAPER)
		visor.charge = 1.0 - me.cd / Preso.SHOT_CD
		var col := Color(1, 1, 1, 0.75)
		var txt := ""
		if state == INTRO:
			txt = "CAMERAS LIGAM EM %d" % int(ceil(INTRO_TIME - state_t))
			col = Color(1, 1, 1, 0.4)
		elif aim_t >= 0 and aim_why == 0:
			col = Color(0.25, 1.0, 0.45)
			txt = "ROSTO NA MOLDURA: %s" % chars[aim_t].nome
		elif aim_t >= 0:
			col = UI.WARN
			txt = str(WHY[aim_why])
			if aim_why == 1 and me.tap_cd <= 0.0 and tap_target(me) == aim_t:
				txt = "DE COSTAS.  [E] CUTUCA O OMBRO PRA VIRAR"
		if visor.col != col:
			visor.col = col
		visor.queue_redraw()
		if hint_t <= 0.0:
			l_hint.text = txt
			l_hint.add_theme_color_override("font_color", col if txt != "" else UI.WARN)
	elif hint_t <= 0.0:
		l_hint.text = "ASSISTINDO: %s" % v.nome
		l_hint.add_theme_color_override("font_color", UI.LIGHT)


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
	status = msg
	typing_ip = false
	_clear_round()
	_show_setup()


func _on_connected() -> void:
	status = ""
	rpc_id(1, "net_hello", str(HudScript.saved_name()), net_version_n)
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
	# no meio da rodada um robo assume o boneco de quem caiu (com os pontos que ele tinha)
	if peer_slot.has(id):
		var k: int = peer_slot[id]
		peer_slot.erase(id)
		if k < chars.size():
			var c = chars[k]
			c.human = false
			ai[c] = Robo.new_ai(c, k, rng)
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
	if state == INTRO or state == PLAY:
		# rodada andando: ele assiste (pelos olhos de alguem) e entra na proxima
		var sc: Array = []
		var tk: Array = []
		for c in chars:
			sc.append(c.score)
			tk.append(c.taken)
		rpc_id(id, "net_start", round_info, {"state": state, "t": play_t, "scores": sc, "taken": tk})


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


# O cliente manda o que esta apertado e pra onde olha, numerado; o host usa no proximo passo
# e devolve o numero no retrato (e assim que o cliente sabe de qual previsao o host esta falando).
@rpc("any_peer", "call_remote", "unreliable_ordered")
func net_cmd(seq: int, mv: Vector2, bits: int, yaw: float, pitch: float, tgt: int) -> void:
	if net_mode != "host":
		return
	_lagged(_host_cmd.bind(multiplayer.get_remote_sender_id(), seq, mv, bits, yaw, pitch, tgt))


func _host_cmd(id: int, seq: int, mv: Vector2, bits: int, yaw: float, pitch: float, tgt: int) -> void:
	if not peer_slot.has(id):
		return
	var k: int = peer_slot[id]
	if k < chars.size() and is_finite(yaw) and is_finite(pitch) and mv.is_finite():
		var io: Dictionary = inputs[chars[k]]
		io["move"] = mv.limit_length(1.0)
		io["bits"] = bits & 63
		io["yaw"] = wrapf(yaw, -PI, PI)
		io["pitch"] = clampf(pitch, -1.45, 1.45)
		io["seq"] = seq & 255
		io["tgt"] = tgt


func _host_send() -> void:
	net_tick += 1
	if net_tick % SNAP_EVERY == 0:
		var data := _encode()
		snap_bytes = data.size()
		snap_count += 1
		rpc("net_snap", data)


# Retrato do estado: 8 bytes de cabecalho + 13 por boneco.
# x e z em centimetros (s16), altura em cm (1 byte), giro em 1/65536 de volta.
func _encode() -> PackedByteArray:
	var n := chars.size()
	var b := PackedByteArray()
	b.resize(SNAP_HEAD + n * SNAP_CHAR)
	snap_seq = (snap_seq + 1) & 0xFFFF
	b[0] = state
	b[1] = n
	b.encode_u16(2, int(clampf(play_t if state == PLAY else state_t, 0.0, 650.0) * 100.0))
	b.encode_u16(4, snap_seq)
	b[6] = clampi(top_score, 0, 255)
	b[7] = 0
	var o := SNAP_HEAD
	for c in chars:
		var f := 0
		if c.on_floor:
			f |= 1
		if c.sliding:
			f |= 2
		if c.crouching:
			f |= 4
		if c.covering:
			f |= 8
		if c.human:
			f |= 16
		if c.cover_lock:
			f |= 32
		b[o] = f
		b.encode_s16(o + 1, clampi(roundi(c.pos.x * 100.0), -32000, 32000))
		b[o + 3] = clampi(roundi(c.pos.y * 100.0), 0, 255)
		b.encode_s16(o + 4, clampi(roundi(c.pos.z * 100.0), -32000, 32000))
		b.encode_u16(o + 6, roundi(wrapf(c.yaw, 0.0, TAU) / TAU * 65536.0) & 0xFFFF)
		b.encode_s8(o + 8, clampi(roundi(c.pitch / 1.5 * 127.0), -127, 127))
		b[o + 9] = clampi(c.score, 0, 255)
		b[o + 10] = clampi(roundi(c.cover_m * 255.0), 0, 255)
		b[o + 11] = clampi(int(ceil(c.cd * 10.0)), 0, 15) | (clampi(int(ceil(c.blind_t * 8.0)), 0, 15) << 4)
		b[o + 12] = c.ack & 255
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
	if int(b[0]) == state and state == PLAY:
		play_t = t
	var dt := clampf(clock - last_snap_clock, 0.01, 0.2)
	last_snap_clock = clock
	var o := SNAP_HEAD
	for c in chars:
		var f := int(b[o])
		var pos := Vector3(float(b.decode_s16(o + 1)) * 0.01, float(b[o + 3]) * 0.01, float(b.decode_s16(o + 4)) * 0.01)
		var yaw := wrapf(float(b.decode_u16(o + 6)) / 65536.0 * TAU, -PI, PI)
		var pitch := float(b.decode_s8(o + 8)) / 127.0 * 1.5
		var cdb := int(b[o + 11])
		var cd := float(cdb & 15) / 10.0
		var blind := float(cdb >> 4) / 8.0
		if c.score != int(b[o + 9]):
			c.score = int(b[o + 9])       # rede de seguranca: o aviso da foto ja atualiza isso
		if c == me:
			# o meu boneco e previsto aqui; do host eu aceito a correcao e os relogios
			c.reconcile(pos, int(b[o + 12]))
			c.cover_m = float(b[o + 10]) / 255.0
			c.cover_lock = (f & 32) != 0
			# logo depois do meu clique o retrato que chega ainda e de antes dele: nao desfaz a recarga
			if c.shot_t > 0.45 and absf(c.cd - cd) > 0.2:
				c.cd = cd
			if absf(c.blind_t - blind) > 0.25:
				c.blind_t = blind
		else:
			c.net_apply(f, pos, yaw, pitch, dt)
			c.cd = cd
			if absf(c.blind_t - blind) > 0.25:
				c.blind_t = blind
		o += SNAP_CHAR


# Cliente: os outros sao marionetes; o meu boneco anda aqui mesmo (previsao) e o teclado vai pro host.
func _client_tick(delta: float) -> void:
	if state == PLAY:
		play_t += delta
	for c in chars:
		if c == me and state != END:
			continue
		c.puppet_step(delta)
	if me != null and (state == INTRO or state == PLAY):
		var k := _read_keys()
		cmd_seq = (cmd_seq + 1) & 255
		me.cmd = _cmd_from(me, k)
		me.armed = state == PLAY
		me.step(delta)
		me.events.clear()
		me.remember(cmd_seq)
		var mv: Vector2 = k[0]
		# com o botao apertado, vai junto quem esta valendo na MINHA moldura (ver _judge_claim)
		var claim := -1
		if (int(k[1]) & 1) != 0 and state == PLAY:
			var j := judge(me)
			if int(j[1]) == 0:
				claim = int(j[0])
		if claim >= 0:
			held_claim = claim
		elif (int(k[1]) & 1) == 0:
			held_claim = -1
		rpc_id(1, "net_cmd", cmd_seq, mv, int(k[1]), float(k[2]), float(k[3]), held_claim)
