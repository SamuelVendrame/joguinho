extends CanvasLayer
# Tela inicial, lobbies, pausa e fim de corrida.
# O menu so manda no que aparece: quem abre servidor, cria jogador e comeca a corrida
# continua sendo o main.gd (_host, _join_server, _start_countdown, _back_to_menu...).
# Por isso tambem funciona quando essas funcoes sao chamadas direto (testes, atalhos):
# a cada quadro o sync() olha o estado do jogo e mostra a tela certa.

# ---- Numeros para brincar ----
const SIDE_W := 470.0           # largura do painel lateral
const COL_BG := Color(0.06, 0.07, 0.1, 0.84)
const COL_BTN := Color(0.17, 0.19, 0.27, 0.96)
const COL_ACCENT := Color(1.0, 0.55, 0.1)
const COL_WARN := Color(1.0, 0.35, 0.3)
const CONFIG_PATH := "user://config.json"
const HudScript = preload("res://hud.gd")   # nomes dos jogadores
const CAM_SWAY := 6.0           # quanto a camera passeia de um lado pro outro no menu
const CAM_SPEED := 0.12

const CONTROLS_TEXT := "A / D  ou  setas          vira o bico do extintor\nW, Espaco ou seta pra cima  extintor\nClique do scroll  ou  S     pernada (desgruda da parede)\nBotao direito do mouse      primeira pessoa\nBotao esquerdo              atira (com escopeta, mirando)\nF                           atira pra frente da cadeira\nScroll  ou  -  e  +         zoom\nR                           reinicia (host ou local)\nEsc                         pausa\n\nTeclado 2: setas viram, seta pra cima extintor, seta pra baixo pernada, Enter atira.\nControle: analogico vira, A extintor, B pernada, X atira."

var m                            # o Main
var root: Control
var screens := {}                # nome -> Control
var screen := ""
var controls_back := "main"
var connected_once := false
var custom_ui: Node = null
var fs_buttons: Array[Button] = []   # botoes de tela cheia (menu inicial e pausa)
var cam_t := 0.0

# pecas que mudam de texto
var version_lbl: Label
var banner_lbl: Label
var custom_btn: Button
var name_edit: LineEdit
var local_list: RichTextLabel
var local_start: Button
var host_ip_lbl: Label
var host_list: RichTextLabel
var host_start: Button
var host_copy: Button
var ip_edit: LineEdit
var join_error: Label
var join_btn: Button
var client_status: Label
var client_warn: Label
var client_list: RichTextLabel
var pause_restart: Button
var end_title: Label
var end_again: Button
var end_wait: Label
var first_focus := {}            # tela -> controle que recebe o foco ao abrir


func setup(main) -> void:
	m = main
	layer = 10
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = _make_theme()
	add_child(root)
	_build_main()
	_build_local()
	_build_host()
	_build_join()
	_build_client()
	_build_controls()
	_build_pause()
	_build_end()
	screens["none"] = null
	show_screen("main")
	# tela cheia: aplica o que ficou salvo da ultima vez
	var want_fs := bool(_load_config().get("fullscreen", false))
	if DisplayServer.get_name() != "headless" and want_fs:
		set_fullscreen(true, false)
	else:
		_refresh_fs_buttons(false)


# ---------------------------------------------------------------- aparencia

func _box(col: Color, radius: int, pad: float = 0.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad * 0.6
	sb.content_margin_bottom = pad * 0.6
	return sb


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 20
	t.set_stylebox("panel", "PanelContainer", _box(COL_BG, 18, 26.0))
	t.set_stylebox("normal", "Button", _box(COL_BTN, 10, 18.0))
	t.set_stylebox("hover", "Button", _box(COL_ACCENT, 10, 18.0))
	t.set_stylebox("pressed", "Button", _box(COL_ACCENT.darkened(0.25), 10, 18.0))
	t.set_stylebox("disabled", "Button", _box(Color(0.14, 0.15, 0.18, 0.7), 10, 18.0))
	var focus := _box(Color(0.0, 0.0, 0.0, 0.0), 10, 18.0)
	focus.set_border_width_all(3)
	focus.border_color = COL_ACCENT
	t.set_stylebox("focus", "Button", focus)
	t.set_font_size("font_size", "Button", 24)
	t.set_color("font_color", "Button", Color(0.95, 0.96, 1.0))
	t.set_color("font_hover_color", "Button", Color(0.08, 0.06, 0.02))
	t.set_color("font_pressed_color", "Button", Color(0.08, 0.06, 0.02))
	t.set_color("font_focus_color", "Button", Color(1.0, 1.0, 1.0))
	t.set_color("font_disabled_color", "Button", Color(0.55, 0.57, 0.62))
	var edit := _box(Color(0.02, 0.02, 0.04, 0.9), 8, 14.0)
	edit.set_border_width_all(2)
	edit.border_color = Color(0.35, 0.38, 0.5)
	t.set_stylebox("normal", "LineEdit", edit)
	var edit_f := _box(Color(0.02, 0.02, 0.04, 0.95), 8, 14.0)
	edit_f.set_border_width_all(2)
	edit_f.border_color = COL_ACCENT
	t.set_stylebox("focus", "LineEdit", edit_f)
	t.set_font_size("font_size", "LineEdit", 24)
	return t


# Cria uma tela. side=true: painel lateral esquerdo (deixa a pista aparecendo);
# side=false: painel no meio da tela.
func _screen(sname: String, side: bool) -> VBoxContainer:
	var full := Control.new()
	full.set_anchors_preset(Control.PRESET_FULL_RECT)
	full.mouse_filter = Control.MOUSE_FILTER_IGNORE
	full.visible = false
	root.add_child(full)
	var panel := PanelContainer.new()
	if side:
		panel.anchor_top = 0.0
		panel.anchor_bottom = 1.0
		panel.offset_left = 36.0
		panel.offset_right = 36.0 + SIDE_W
		panel.offset_top = 36.0
		panel.offset_bottom = -36.0
		full.add_child(panel)
	else:
		var center := CenterContainer.new()
		center.set_anchors_preset(Control.PRESET_FULL_RECT)
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		full.add_child(center)
		panel.custom_minimum_size = Vector2(520.0, 0.0)
		center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	screens[sname] = full
	return box


func _label(box: Container, text: String, size: int, col: Color = Color(0.93, 0.94, 1.0)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(l)
	return l


# keys=false: botao so de mouse. Usado nas telas em que as teclas do jogo continuam
# valendo (lobby, pausa, fim), pra Espaco/Enter/setas nao apertarem botao sem querer.
func _button(box: Container, text: String, cb: Callable, keys: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0.0, 54.0)
	b.focus_mode = Control.FOCUS_ALL if keys else Control.FOCUS_NONE
	b.pressed.connect(cb)
	box.add_child(b)
	return b


func _spacer(box: Container, h: float = 8.0) -> void:
	var s := Control.new()
	s.custom_minimum_size = Vector2(0.0, h)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(s)


func _list(box: Container) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_theme_font_size_override("normal_font_size", 22)
	box.add_child(r)
	return r


# ---------------------------------------------------------------- telas

func _build_main() -> void:
	var box := _screen("main", true)
	box.add_theme_constant_override("separation", 8)
	_label(box, "CADEIRA\nGRAND PRIX", 40, COL_ACCENT)
	version_lbl = _label(box, "", 16, Color(0.7, 0.72, 0.8))
	banner_lbl = _label(box, "", 18, COL_WARN)
	banner_lbl.visible = false
	# nome do jogador (salvo em user://config.json; o hud.gd cuida de limpar e espalhar)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	box.add_child(name_row)
	_label(name_row, "Seu nome", 18, Color(0.7, 0.72, 0.8)).autowrap_mode = TextServer.AUTOWRAP_OFF
	name_edit = LineEdit.new()
	name_edit.max_length = HudScript.NAME_MAX
	name_edit.placeholder_text = HudScript.DEFAULT_NAME
	name_edit.custom_minimum_size = Vector2(0.0, 44.0)
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.text = HudScript.saved_name()
	name_edit.text_changed.connect(_on_name_changed)
	name_edit.text_submitted.connect(_on_name_done)
	name_edit.focus_exited.connect(_on_name_done.bind(""))
	name_edit.gui_input.connect(_on_name_gui_input)
	name_row.add_child(name_edit)
	first_focus["main"] = _button(box, "JOGAR LOCAL", on_local, true)
	_button(box, "HOSPEDAR", on_host, true)
	_button(box, "ENTRAR", on_join, true)
	# minigames de treino (cada um e uma cena separada, contra robos); so aparece o que existe
	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 8)
	box.add_child(modes)
	for m in [["DUELO", "res://duelo.tscn"], ["CADEIRAS", "res://cadeiras.tscn"], ["PROP HUNT", "res://prophunt.tscn"]]:
		var path: String = m[1]
		if ResourceLoader.exists(path):
			var mb := _button(modes, str(m[0]), on_mode.bind(path), true)
			mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# PERSONALIZAR, CONTROLES e TELA CHEIA dividem a mesma linha, pra caber tudo em 720p
	var opts := HBoxContainer.new()
	opts.add_theme_constant_override("separation", 8)
	box.add_child(opts)
	custom_btn = _button(opts, "PERSONALIZAR", on_customize, true)
	custom_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ctl := _button(opts, "CONTROLES", on_controls, true)
	ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fs := _button(opts, "", on_fullscreen, true)
	fs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fs_buttons.append(fs)
	_button(box, "SAIR", on_quit, true)
	_label(box, "Atalhos: H hospeda, J entra, F11 tela cheia", 15, Color(0.6, 0.62, 0.7))


func _build_local() -> void:
	var box := _screen("local", true)
	_label(box, "JOGO LOCAL", 36, COL_ACCENT)
	_label(box, "Cada jogador aperta o seu botao de extintor pra entrar:\n  Teclado 1: W ou Espaco\n  Teclado 2: seta pra cima\n  Controle: A", 19)
	_spacer(box)
	_label(box, "Jogadores", 22, Color(0.7, 0.72, 0.8))
	local_list = _list(box)
	_spacer(box)
	local_start = _button(box, "COMECAR  (Enter)", on_start)
	_button(box, "VOLTAR", on_back)


func _build_host() -> void:
	var box := _screen("host", true)
	_label(box, "HOSPEDANDO", 36, COL_ACCENT)
	_label(box, "Passe o seu IP pros amigos. Eles clicam em ENTRAR e digitam ele.", 18)
	host_ip_lbl = _label(box, "", 22, Color(0.6, 1.0, 0.7))
	host_copy = _button(box, "COPIAR IP", on_copy_ip)
	_spacer(box)
	_label(box, "Jogadores", 22, Color(0.7, 0.72, 0.8))
	host_list = _list(box)
	_spacer(box)
	host_start = _button(box, "COMECAR  (Enter)", on_start)
	_button(box, "FECHAR SERVIDOR", on_close_server)


func _build_join() -> void:
	var box := _screen("join", true)
	_label(box, "ENTRAR NUM\nSERVIDOR", 36, COL_ACCENT)
	_label(box, "IP do host (no Radmin VPN comeca com 26):", 18)
	ip_edit = LineEdit.new()
	ip_edit.placeholder_text = "ex: 26.10.20.30"
	ip_edit.custom_minimum_size = Vector2(0.0, 52.0)
	ip_edit.text = _load_config().get("last_ip", "")
	ip_edit.text_submitted.connect(_on_ip_submitted)
	ip_edit.gui_input.connect(_on_ip_gui_input)
	box.add_child(ip_edit)
	first_focus["join"] = ip_edit
	join_error = _label(box, "", 18, COL_WARN)
	join_btn = _button(box, "CONECTAR", on_connect, true)
	_button(box, "VOLTAR", on_back, true)


func _build_client() -> void:
	var box := _screen("client", true)
	_label(box, "NO SERVIDOR", 36, COL_ACCENT)
	client_status = _label(box, "", 22, Color(0.6, 1.0, 0.7))
	client_warn = _label(box, "", 20, COL_WARN)
	_spacer(box)
	_label(box, "Jogadores", 22, Color(0.7, 0.72, 0.8))
	client_list = _list(box)
	_spacer(box)
	_label(box, "Esperando o host comecar...", 19, Color(0.7, 0.72, 0.8))
	_button(box, "SAIR DO SERVIDOR", on_leave_server)


func _build_controls() -> void:
	var box := _screen("controls", false)
	_label(box, "CONTROLES", 34, COL_ACCENT)
	var l := _label(box, CONTROLS_TEXT, 18)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	_spacer(box)
	first_focus["controls"] = _button(box, "VOLTAR", on_back, true)


func _build_pause() -> void:
	var box := _screen("pause", false)
	_label(box, "PAUSA", 36, COL_ACCENT)
	_label(box, "A corrida continua rolando.", 17, Color(0.7, 0.72, 0.8))
	_button(box, "CONTINUAR  (Esc)", on_resume)
	pause_restart = _button(box, "REINICIAR", on_restart)
	_button(box, "CONTROLES", on_controls)
	fs_buttons.append(_button(box, "", on_fullscreen))
	_button(box, "VOLTAR PRO MENU", on_to_menu)
	_button(box, "SAIR DO JOGO", on_quit)


func _build_end() -> void:
	var box := _screen("end", false)
	end_title = _label(box, "", 40, COL_ACCENT)
	end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_again = _button(box, "JOGAR DE NOVO  (R)", on_restart)
	end_wait = _label(box, "Esperando o host reiniciar...", 19, Color(0.7, 0.72, 0.8))
	end_wait.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button(box, "VOLTAR PRO MENU", on_to_menu)


# ---------------------------------------------------------------- troca de tela

func show_screen(sname: String) -> void:
	if not screens.has(sname):
		return
	screen = sname
	for k in screens:
		var c = screens[k]
		if c != null:
			c.visible = k == sname
	# tira o foco de qualquer botao da tela anterior
	var owner_focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if owner_focus != null:
		owner_focus.release_focus()
	if first_focus.has(sname) and is_inside_tree():
		var f: Control = first_focus[sname]
		f.grab_focus.call_deferred()
	if m != null:
		m.ui_open = sname != "none"
		_refresh()


# Tem painel na tela? (o jogo usa pra nao capturar o mouse e pra esconder textos)
func panel_visible() -> bool:
	return screen != "none" or custom_ui != null


# No menu inicial a camera passeia pela largada em vez de seguir jogador.
func wants_camera() -> bool:
	if custom_ui != null:
		return false
	return screen == "main" or screen == "join" or (screen == "controls" and controls_back == "main")


func drive_camera(cam: Camera3D, delta: float) -> void:
	cam_t += delta
	var sway := sin(cam_t * CAM_SPEED) * CAM_SWAY
	# camera ja dentro da pista (na frente da parede de tras), deslocada pra direita,
	# porque o painel do menu cobre o lado esquerdo da tela
	var pos: Vector3 = m.start_xf * Vector3(3.0 + sway * 0.5, 6.0 + 0.8 * sin(cam_t * CAM_SPEED * 1.7), -2.5)
	var look: Vector3 = m.start_xf * Vector3(-4.0 - sway * 0.3, 0.0, -40.0)
	cam.global_position = cam.global_position.lerp(pos, 1.0 - exp(-2.0 * delta))
	cam.look_at(look, Vector3.UP)


# Roda todo quadro: acompanha o estado do jogo.
func sync(_delta: float) -> void:
	if m == null or custom_ui != null:
		return
	var st: int = m.state
	if st == 0:  # LOBBY
		if m.net_mode == "host":
			if screen != "host":
				show_screen("host")
		elif m.net_mode == "client":
			if screen != "client":
				show_screen("client")
			if m.my_index >= 0:
				connected_once = true
		elif screen == "host" or screen == "client":
			# acabou de sair da rede (servidor fechou, conexao falhou...)
			if screen == "client" and not connected_once:
				show_screen("join")
				join_error.text = m.status
			else:
				_to_main(m.status)
			connected_once = false
		elif screen == "none" or screen == "pause" or screen == "end":
			# a partida acabou por fora do menu (host caiu no meio da corrida, por exemplo)
			if m.players.is_empty():
				_to_main(m.status)
			else:
				show_screen("local")
		elif screen == "controls" and controls_back == "pause":
			controls_back = "main"
	else:
		if screen == "main" or screen == "local" or screen == "host" or screen == "join" or screen == "client":
			show_screen("none")  # a corrida comecou
		elif screen == "controls" and controls_back != "pause":
			show_screen("none")
		if st == 3 and screen == "none":
			show_screen("end")
		elif st != 3 and screen == "end":
			show_screen("none")
	_refresh()


func _to_main(msg: String = "") -> void:
	show_screen("main")
	banner_lbl.text = msg
	banner_lbl.visible = msg != ""


func _device_name(p) -> String:
	var d: String = p.device
	if d == "kb1":
		return "teclado 1"
	if d == "kb2":
		return "teclado 2"
	if d.begins_with("joy"):
		return "controle %d" % (int(d.substr(3)) + 1)
	return ""


func _players_text() -> String:
	if m.players.is_empty():
		return "[color=#8a8fa0]ninguem ainda[/color]"
	var lines: Array[String] = []
	for p in m.players:
		var col: Color = p.color
		var who := "J%d" % (p.index + 1)
		if m.get("hud") != null:
			who = m.hud.name_of(p)  # ja vem limpo (sem colchetes), nao quebra o BBCode
		var extra := ""
		if m.net_mode == "local":
			extra = _device_name(p)
		else:
			if p.peer_id == 1:
				extra = "host"
			if p.index == m.my_index:
				extra = (extra + ", voce") if extra != "" else "voce"
			if p.gone:
				extra = "saiu"
		var line := "[color=#%s]\u25A0[/color]  %s" % [col.to_html(false), who]
		if extra != "":
			line += "  [color=#8a8fa0](%s)[/color]" % extra
		lines.append(line)
	return "\n".join(lines)


func _set_list(r: RichTextLabel, text: String) -> void:
	if r.text != text:
		r.text = text


func best_ip() -> String:
	var first := ""
	for a in IP.get_local_addresses():
		var s: String = a
		if not s.contains(".") or s.begins_with("127.") or s.begins_with("169.254."):
			continue
		if s.begins_with("26."):
			return s  # Radmin VPN
		if first == "":
			first = s
	return first


func _refresh() -> void:
	match screen:
		"main":
			version_lbl.text = "versao %d" % m.game_version
			var has_custom := ResourceLoader.exists("res://inventory_ui.gd")
			custom_btn.disabled = not has_custom
			custom_btn.text = "PERSONALIZAR" if has_custom else "PERSONALIZAR (breve)"
		"local":
			_set_list(local_list, _players_text())
			local_start.disabled = m.players.is_empty()
		"host":
			host_ip_lbl.text = "%s\nporta %d (UDP)" % [m._my_ips(), m.PORT]
			_set_list(host_list, _players_text())
			host_start.disabled = m.players.is_empty()
		"client":
			client_status.text = m.status
			client_warn.text = m.version_warning
			client_warn.visible = m.version_warning != ""
			_set_list(client_list, _players_text())
		"pause":
			pause_restart.visible = m.net_mode != "client"
		"end":
			var w: int = m.winner_index
			if w >= 0 and w < m.players.size():
				end_title.text = "JOGADOR %d VENCEU!" % (w + 1)
				if m.get("hud") != null:
					end_title.text = "%s VENCEU!" % m.hud.name_at(w).to_upper()
				var wc: Color = m.players[w].color
				end_title.add_theme_color_override("font_color", wc)
			else:
				end_title.text = "FIM DA CORRIDA"
			end_again.visible = m.net_mode != "client"
			end_wait.visible = m.net_mode == "client"


# ---------------------------------------------------------------- config (ultimo IP)

func _load_config() -> Dictionary:
	if not FileAccess.file_exists(CONFIG_PATH):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if typeof(parsed) == TYPE_DICTIONARY:
		return parsed
	return {}


func _save_config_value(key: String, value) -> void:
	var cfg := _load_config()
	cfg[key] = value
	var f := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(cfg))
		f.close()


# ---------------------------------------------------------------- tela cheia

func is_fullscreen() -> bool:
	var mode := DisplayServer.window_get_mode()
	return mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN


func set_fullscreen(on: bool, save: bool = true) -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)
	if save:
		_save_config_value("fullscreen", on)
	_refresh_fs_buttons(on)


func _refresh_fs_buttons(on: bool) -> void:
	for b in fs_buttons:
		b.text = "TELA CHEIA: SIM" if on else "TELA CHEIA: NAO"


func on_fullscreen() -> void:
	set_fullscreen(not is_fullscreen())


# ---------------------------------------------------------------- nome do jogador

# A cada tecla: guarda e espalha o nome limpo (o texto do campo so e arrumado ao sair dele,
# pra nao atrapalhar quem esta digitando).
func _on_name_changed(text: String) -> void:
	if m.get("hud") != null:
		m.hud.set_my_name(text)
	else:
		_save_config_value("name", HudScript.clean_name(text))


func _on_name_done(_text: String) -> void:
	var clean := HudScript.clean_name(name_edit.text)
	if name_edit.text != clean:
		name_edit.text = clean
	_on_name_changed(clean)
	if name_edit.has_focus():
		name_edit.release_focus()


# Esc com o campo de nome em foco so tira o foco (senao o campo engole a tecla).
func _on_name_gui_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.physical_keycode == KEY_ESCAPE:
		name_edit.accept_event()
		name_edit.release_focus()


# ---------------------------------------------------------------- botoes

func on_local() -> void:
	banner_lbl.visible = false
	show_screen("local")


func on_host() -> void:
	if m.state != 0 or m.net_mode != "local":
		return
	if not m.players.is_empty():
		m._back_to_menu()
	m._host()
	if m.net_mode == "host":
		banner_lbl.visible = false
		show_screen("host")
	else:
		_to_main(m.status)


func on_join() -> void:
	banner_lbl.visible = false
	join_error.text = ""
	show_screen("join")


func _on_ip_submitted(_text: String) -> void:
	on_connect()


# Esc com o campo de IP em foco volta pro menu (senao o campo engole a tecla).
func _on_ip_gui_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.physical_keycode == KEY_ESCAPE:
		ip_edit.accept_event()
		on_back()


func on_connect() -> void:
	if m.state != 0 or m.net_mode != "local":
		return
	var ip := ip_edit.text.strip_edges()
	if ip == "":
		join_error.text = "Digite o IP do host."
		return
	if not ip.is_valid_ip_address() and ip != "localhost":
		join_error.text = "Isso nao parece um IP. Exemplo: 26.10.20.30"
		return
	if not m.players.is_empty():
		m._back_to_menu()
	connected_once = false
	m._join_server(ip)
	if m.net_mode == "client":
		_save_config_value("last_ip", ip)
		join_error.text = ""
		show_screen("client")
	else:
		join_error.text = m.status


# Duelo: campeonato de treino contra robos, numa cena separada (duelo.gd). Sem rede por enquanto.
func on_mode(path: String) -> void:
	get_tree().change_scene_to_file(path)


func on_customize() -> void:
	if custom_ui != null or not ResourceLoader.exists("res://inventory_ui.gd"):
		return
	var ui = load("res://inventory_ui.gd").new()
	add_child(ui)
	custom_ui = ui
	root.visible = false
	if ui.has_signal("closed"):
		ui.connect("closed", _on_custom_closed)


func _on_custom_closed() -> void:
	if custom_ui != null and is_instance_valid(custom_ui):
		custom_ui.queue_free()
	custom_ui = null
	root.visible = true
	# aplica o visual novo no jogador desta maquina (e avisa o host, se estiver online)
	if m.get("cosmetics") != null:
		m.cosmetics.refresh_mine()
	show_screen("main")


func on_controls() -> void:
	controls_back = "pause" if screen == "pause" else "main"
	show_screen("controls")


func on_quit() -> void:
	m.get_tree().quit()


func on_start() -> void:
	if m.state == 0 and m.net_mode != "client" and not m.players.is_empty():
		m._start_countdown()
		show_screen("none")


func on_back() -> void:
	match screen:
		"controls":
			show_screen(controls_back)
		"local":
			m._back_to_menu()
			_to_main()
		_:
			_to_main()


func on_copy_ip() -> void:
	var ip := best_ip()
	if ip != "":
		DisplayServer.clipboard_set(ip)
		host_copy.text = "COPIADO: %s" % ip


func on_close_server() -> void:
	m._back_to_menu()
	connected_once = false
	host_copy.text = "COPIAR IP"
	_to_main()


func on_leave_server() -> void:
	m._back_to_menu()
	connected_once = false
	_to_main()


func on_resume() -> void:
	if screen == "pause":
		show_screen("none")


func on_restart() -> void:
	if m.state != 0 and m.net_mode != "client":
		m._restart()
		show_screen("none")


func on_to_menu() -> void:
	m._back_to_menu()
	connected_once = false
	host_copy.text = "COPIAR IP"
	_to_main()


# Esc: abre/fecha a pausa na corrida; nos menus, volta uma tela. Nunca fecha o jogo.
func on_escape() -> void:
	if custom_ui != null:
		return
	match screen:
		"none":
			show_screen("pause")
		"pause":
			show_screen("none")
		"controls", "join", "local":
			on_back()


# Teclas de menu. Devolve true se a tecla foi usada (o main nao processa mais nada).
func handle_key(code: int) -> bool:
	if code == KEY_F11:
		on_fullscreen()
		return true
	if code == KEY_ESCAPE:
		on_escape()
		return true
	if custom_ui != null:
		return false
	if m.state != 0:
		return false
	# daqui pra baixo: so no lobby/menu
	if code == KEY_H:
		if screen == "main":
			on_host()
		return true
	if code == KEY_J:
		if screen == "main":
			on_join()
		return true
	if code == KEY_ENTER or code == KEY_KP_ENTER:
		if screen == "local" or screen == "host":
			on_start()
		return true
	return false
