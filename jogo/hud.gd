extends CanvasLayer
# HUD de corrida + nomes dos jogadores. E o no "Hud", filho de Main.
#
# Nomes: cada maquina guarda o seu em user://config.json (chave "name"). Online, o cliente
# manda o nome pro host, que limpa e redistribui a tabela indice -> nome pra todo mundo.
# HUD: painel do proprio jogador, lista dos outros com posicao, barra de progresso da pista,
# cronometro e plaquinha com o nome em cima de cada boneco. Tudo sai do estado que cada
# maquina ja tem (fuel, seated, has_gun, perk, posicao), entao vale no host, local e cliente.

const Perks = preload("res://perks.gd")

# ---- Numeros para brincar ----
const NAME_MAX := 14            # tamanho maximo do nome
const DEFAULT_NAME := "Jogador"
const HINT_TIME := 12.0         # segundos de corrida ate as dicas de controle sumirem
const TAG_FONT := 26            # tamanho da plaquinha de nome
const TAG_PIXEL := 0.0016       # escala da plaquinha (tamanho fixo na tela, perto ou longe)
const TAG_HEIGHT := 2.15        # altura da plaquinha acima da cadeira (m)
const TAG_HEIGHT_DOWN := 0.9    # idem acima do boneco caido
const LOW_FUEL := 35.0          # abaixo disso a barra do extintor fica laranja
const EMPTY_FUEL := 10.0        # abaixo disso fica vermelha e pisca
const FEED_TIME := 2.8          # quanto tempo o aviso de manobra dos outros fica na tela
const PAUSE_DIM := 0.4          # opacidade do HUD com o menu de pausa aberto
const CONFIG_PATH := "user://config.json"
const COL_BG := Color(0.06, 0.07, 0.1, 0.8)
const COL_TEXT := Color(0.93, 0.94, 1.0)
const COL_MUTED := Color(0.66, 0.69, 0.78)
const COL_OK := Color(0.3, 0.85, 0.55)
const COL_LOW := Color(1.0, 0.6, 0.12)
const COL_EMPTY := Color(1.0, 0.25, 0.2)

var m                            # o Main
var my_name := DEFAULT_NAME
var names := {}                  # indice do jogador -> nome
var tags := {}                   # jogador -> Label3D (plaquinha)
var race_time := 0.0
var hints_alpha := 1.0
var feed_time := 0.0
var rows := {}                   # jogador -> {box, pos, name, fuel, state}

var root: Control
var me_panel: PanelContainer
var me_name: Label
var me_pos: Label
var me_fuel: ProgressBar
var fuel_fill: StyleBoxFlat
var me_gun: Label
var me_perk: Label
var me_perk_bar: ProgressBar
var perk_fill: StyleBoxFlat
var others_panel: PanelContainer
var rows_box: VBoxContainer
var feed: Label
var track: Control
var timer_lbl: Label


# ================================================================ nomes

# Limpa um nome vindo de qualquer lugar (campo de texto, arquivo, rede).
static func clean_name(v) -> String:
	if typeof(v) != TYPE_STRING:
		return DEFAULT_NAME
	var s: String = v
	var out := ""
	for i in s.length():
		var c := s.unicode_at(i)
		# fora: controle (inclui quebra de linha e tab), colchetes (BBCode) e invisiveis
		if c < 32 or c == 127 or c == 91 or c == 93:
			continue
		if (c >= 0x200B and c <= 0x200F) or (c >= 0x202A and c <= 0x202E) or (c >= 0x2066 and c <= 0x2069) or c == 0xFEFF:
			continue
		out += s[i]
	out = out.strip_edges()
	while out.contains("  "):
		out = out.replace("  ", " ")
	if out.length() > NAME_MAX:
		out = out.substr(0, NAME_MAX).strip_edges()
	return out if out != "" else DEFAULT_NAME


static func load_config() -> Dictionary:
	if not FileAccess.file_exists(CONFIG_PATH):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if typeof(parsed) == TYPE_DICTIONARY:
		return parsed
	return {}


# Grava uma chave sem mexer nas outras (o menu guarda o ultimo IP no mesmo arquivo).
static func save_config_value(key: String, value) -> void:
	var cfg := load_config()
	cfg[key] = value
	var f := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(cfg))
		f.close()


static func saved_name() -> String:
	return clean_name(load_config().get("name", DEFAULT_NAME))


func default_name(idx: int) -> String:
	return "%s %d" % [DEFAULT_NAME, idx + 1]


func name_at(idx: int) -> String:
	return names.get(idx, default_name(idx))


func name_of(p) -> String:
	if p == null or not is_instance_valid(p):
		return ""
	return name_at(p.index)


func _is_local_me(p) -> bool:
	return p.device == "kb1" or p.index == 0


# Chamado pelo menu quando o jogador muda o nome.
func set_my_name(text) -> void:
	my_name = clean_name(text)
	save_config_value("name", my_name)
	if m == null:
		return
	if m.net_mode == "local":
		for p in m.players:
			if _is_local_me(p):
				names[p.index] = my_name
	elif m.net_mode == "host":
		if m.my_index >= 0:
			names[m.my_index] = my_name
			rpc("net_names", names)
	elif m.my_index >= 0:
		rpc_id(1, "net_my_name", my_name)


# Chamado pelo Main logo depois de criar cada jogador.
func on_spawn(p) -> void:
	if m == null:
		return
	if m.net_mode == "local":
		names[p.index] = my_name if _is_local_me(p) else default_name(p.index)
		return
	var mine: bool = p.peer_id == multiplayer.get_unique_id()
	if m.net_mode == "host":
		if mine:
			names[p.index] = my_name
		elif not names.has(p.index):
			names[p.index] = default_name(p.index)
		if not mine:
			# quem acabou de entrar recebe os nomes de todo mundo que ja esta aqui
			rpc_id(p.peer_id, "net_names", names)
	elif mine:
		rpc_id(1, "net_my_name", my_name)


# Chamado pelo Main quando a lista de jogadores e esvaziada.
func reset() -> void:
	names.clear()
	for p in tags:
		if is_instance_valid(tags[p]):
			tags[p].queue_free()
	tags.clear()
	for p in rows:
		var box: Control = rows[p]["box"]
		if is_instance_valid(box):
			box.queue_free()
	rows.clear()
	race_time = 0.0
	feed_time = 0.0
	if feed != null:
		feed.text = ""


# Cliente -> host: "este e o meu nome".
@rpc("any_peer", "call_remote", "reliable")
func net_my_name(v) -> void:
	if m == null or m.net_mode != "host":
		return
	var id := multiplayer.get_remote_sender_id()
	for p in m.players:
		if p.peer_id == id and not p.gone:
			names[p.index] = clean_name(v)  # nunca confia no que vem de fora
			rpc("net_names", names)
			return


# Host -> clientes: tabela completa indice -> nome.
@rpc("authority", "call_remote", "reliable")
func net_names(table) -> void:
	if m == null or m.net_mode != "client" or typeof(table) != TYPE_DICTIONARY:
		return
	for key in table:
		names[int(key)] = clean_name(table[key])


# Manobra acertada por alguem: aparece no canto pra quem nao e o dono dela.
func on_trick(idx: int, text: String) -> void:
	if m == null or idx < 0 or idx >= m.players.size():
		return
	if m.players[idx] == m._mouse_player():
		return
	feed.text = "%s: %s!" % [name_at(idx), text]
	var col: Color = m.players[idx].color
	feed.add_theme_color_override("font_color", col.lightened(0.3))
	feed_time = FEED_TIME


# ================================================================ montagem

func setup(main) -> void:
	m = main
	layer = 5  # acima do HUD antigo do Main, abaixo do menu
	my_name = saved_name()

	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.visible = false
	add_child(root)

	_build_me()
	_build_others()
	_build_top()

	# a fileira antiga de barras some; as dicas viram uma linha discreta
	m.bars_box.visible = false
	m.info.add_theme_font_size_override("font_size", 14)
	m.info.position = Vector2(16.0, 76.0)
	# a dica da escopeta e o aviso de perk passam a centralizar no espaco a direita do painel
	m.gun_hint.anchor_left = 0.28
	if m.perks != null and m.perks.get("hud") is Label:
		var ph: Label = m.perks.hud
		ph.anchor_left = 0.28


func _panel_box() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_BG
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	return sb


func _bar_box(col: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	return sb


func _text(parent: Node, text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _bar(parent: Node, height: float, fill: StyleBoxFlat) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(0.0, height)
	b.show_percentage = false
	b.max_value = 100.0
	b.value = 100.0
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_theme_stylebox_override("background", _bar_box(Color(0.0, 0.0, 0.0, 0.55), int(height / 2.0)))
	b.add_theme_stylebox_override("fill", fill)
	parent.add_child(b)
	return b


# Painel do proprio jogador, embaixo a esquerda.
func _build_me() -> void:
	me_panel = PanelContainer.new()
	me_panel.add_theme_stylebox_override("panel", _panel_box())
	me_panel.anchor_top = 1.0
	me_panel.anchor_bottom = 1.0
	me_panel.offset_left = 16.0
	me_panel.offset_right = 336.0
	me_panel.offset_top = -158.0
	me_panel.offset_bottom = -14.0
	me_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	me_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(me_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	me_panel.add_child(box)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)
	me_name = _text(head, "", 24, COL_TEXT)
	me_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	me_name.clip_text = true
	me_pos = _text(head, "", 24, COL_TEXT)

	_text(box, "EXTINTOR", 12, COL_MUTED)
	fuel_fill = _bar_box(COL_OK, 12)
	me_fuel = _bar(box, 24.0, fuel_fill)

	me_gun = _text(box, "", 16, Color(1.0, 0.85, 0.1))
	me_gun.visible = false
	me_perk = _text(box, "", 16, COL_TEXT)
	me_perk.visible = false
	perk_fill = _bar_box(COL_TEXT, 4)
	me_perk_bar = _bar(box, 8.0, perk_fill)
	me_perk_bar.visible = false


# Lista dos outros jogadores, em cima a direita.
func _build_others() -> void:
	others_panel = PanelContainer.new()
	others_panel.add_theme_stylebox_override("panel", _panel_box())
	others_panel.anchor_left = 1.0
	others_panel.anchor_right = 1.0
	others_panel.offset_left = -300.0
	others_panel.offset_right = -14.0
	others_panel.offset_top = 14.0
	others_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	others_panel.visible = false
	root.add_child(others_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	others_panel.add_child(box)
	rows_box = VBoxContainer.new()
	rows_box.add_theme_constant_override("separation", 5)
	rows_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(rows_box)
	feed = _text(box, "", 14, Color(1.0, 0.9, 0.3))
	feed.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feed.visible = false


# Barra de progresso da pista e cronometro, em cima no meio.
func _build_top() -> void:
	track = Control.new()
	track.anchor_left = 0.3
	track.anchor_right = 0.7
	track.offset_top = 12.0
	track.offset_bottom = 40.0
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.draw.connect(_draw_track)
	root.add_child(track)
	timer_lbl = Label.new()
	timer_lbl.anchor_left = 0.3
	timer_lbl.anchor_right = 0.7
	timer_lbl.offset_top = 40.0
	timer_lbl.offset_bottom = 68.0
	timer_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	timer_lbl.add_theme_font_size_override("font_size", 22)
	timer_lbl.add_theme_color_override("font_color", COL_TEXT)
	timer_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	timer_lbl.add_theme_constant_override("outline_size", 8)
	root.add_child(timer_lbl)


func _make_row(p) -> Dictionary:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows_box.add_child(box)
	var pos := _text(box, "", 16, COL_TEXT)
	pos.custom_minimum_size = Vector2(26.0, 0.0)
	var name_l := _text(box, "", 16, COL_TEXT)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.clip_text = true
	var fill := _bar_box(COL_OK, 4)
	var fuel := _bar(box, 8.0, fill)
	fuel.custom_minimum_size = Vector2(46.0, 8.0)
	fuel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var st := _text(box, "", 12, COL_MUTED)
	st.custom_minimum_size = Vector2(64.0, 0.0)
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	st.clip_text = true
	return {"box": box, "pos": pos, "name": name_l, "fuel": fuel, "fill": fill, "state": st}


# ================================================================ contas

func start_z() -> float:
	var s: Vector3 = m.start_xf * Vector3(0.0, 0.0, -6.0)
	return s.z


# 0 na largada, 1 na chegada.
func progress_of(p) -> float:
	var z0 := start_z()
	var total: float = z0 - m.finish_z
	if total <= 0.01:
		return 0.0
	var z: float = p.chair.global_position.z
	return clampf((z0 - z) / total, 0.0, 1.0)


# Jogadores em ordem de corrida (quem esta mais a frente primeiro). Quem saiu fica de fora.
func ranking() -> Array:
	var list: Array = []
	for p in m.players:
		if is_instance_valid(p) and p.chair != null and not p.gone:
			list.append(p)
	var win: int = m.winner_index
	list.sort_custom(func(a, b):
		if m.state == 3 and win >= 0:
			if a.index == win:
				return true
			if b.index == win:
				return false
		return a.chair.global_position.z < b.chair.global_position.z)
	return list


func position_of(p) -> int:
	var r := ranking()
	return r.find(p) + 1


static func time_text(t: float) -> String:
	var mins := int(t / 60.0)
	return "%d:%04.1f" % [mins, t - float(mins) * 60.0]


func _fuel_color(fuel: float) -> Color:
	if fuel <= EMPTY_FUEL:
		return COL_EMPTY
	if fuel <= LOW_FUEL:
		return COL_LOW
	return COL_OK


func state_text(p) -> String:
	if not p.seated:
		return "CAIU"
	if p.perk != Perks.NONE:
		var t: int = clampi(p.perk, 0, Perks.TYPE_COUNT)
		var short := ["", "ESCUDO", "DESLIZE", "BOOST", "PULO", "TRATOR", "FOGUETE"]
		return short[t] if t < short.size() else ""
	if p.has_gun:
		return "ARMA"
	return ""


# ================================================================ a cada quadro

func _process(delta: float) -> void:
	if m == null:
		return
	var st: int = m.state
	_update_tags()
	m.bars_box.visible = false

	# cronometro: zera na contagem, anda na corrida, para no fim
	if st == 0 or st == 1:
		race_time = 0.0
	elif st == 2:
		race_time += delta

	# dicas de controle: linha discreta que some depois de um tempo de corrida
	hints_alpha = 0.8
	if st == 2:
		hints_alpha = 0.8 * clampf((HINT_TIME - race_time) / 1.5, 0.0, 1.0)
	m.info.modulate.a = hints_alpha
	m.info.visible = hints_alpha > 0.01

	root.visible = st != 0
	if not root.visible:
		return
	var paused: bool = m.menu != null and (m.menu.screen == "pause" or m.menu.screen == "controls")
	root.modulate.a = PAUSE_DIM if paused else 1.0

	# texto de vitoria com o nome de quem venceu
	var win: int = m.winner_index
	if st == 3 and win >= 0 and win < m.players.size():
		m.big.text = "%s VENCEU!" % name_at(win).to_upper()

	var order := ranking()
	_update_me(order)
	_update_others(order)
	timer_lbl.text = time_text(race_time)
	track.queue_redraw()

	if feed_time > 0.0:
		feed_time -= delta
	feed.visible = feed_time > 0.0


func _update_me(order: Array) -> void:
	var me = m._mouse_player()
	me_panel.visible = me != null and is_instance_valid(me) and not me.gone
	if not me_panel.visible:
		return
	me_name.text = name_of(me)
	var col: Color = me.color
	me_name.add_theme_color_override("font_color", col.lightened(0.25))
	var place := order.find(me) + 1
	me_pos.text = "%d\u00BA de %d" % [place, order.size()] if order.size() > 1 else ""

	var fuel: float = me.fuel
	me_fuel.value = fuel
	var fc := _fuel_color(fuel)
	if fuel <= EMPTY_FUEL:
		# pisca quando esta vazio
		fc.a = 0.45 + 0.55 * absf(sin(Time.get_ticks_msec() * 0.012))
	fuel_fill.bg_color = fc

	me_gun.visible = me.has_gun
	if me.has_gun:
		me_gun.text = "ESCOPETA  x%d" % me.shells

	var has_perk: bool = me.perk != Perks.NONE
	me_perk.visible = has_perk
	me_perk_bar.visible = has_perk
	if has_perk:
		var t: int = clampi(me.perk, 0, Perks.TYPE_COUNT)
		var pc: Color = Perks.COLORS[t]
		me_perk.text = "%s  %.1fs" % [Perks.NAMES[t], maxf(me.perk_time, 0.0)]
		me_perk.add_theme_color_override("font_color", pc)
		perk_fill.bg_color = pc
		var dur := Perks.duration(t)
		me_perk_bar.value = 100.0 * clampf(me.perk_time / dur, 0.0, 1.0) if dur > 0.0 else 0.0


func _update_others(order: Array) -> void:
	var me = m._mouse_player()
	# tira as linhas de quem nao existe mais
	for p in rows.keys():
		if not is_instance_valid(p) or not order.has(p) or p == me:
			var old: Control = rows[p]["box"]
			if is_instance_valid(old):
				old.queue_free()
			rows.erase(p)
	var shown := 0
	for i in order.size():
		var p = order[i]
		if p == me:
			continue
		if not rows.has(p):
			rows[p] = _make_row(p)
		var r: Dictionary = rows[p]
		var box: HBoxContainer = r["box"]
		rows_box.move_child(box, shown)
		shown += 1
		var pos: Label = r["pos"]
		pos.text = "%d\u00BA" % (i + 1)
		var name_l: Label = r["name"]
		name_l.text = name_of(p)
		var col: Color = p.color
		name_l.add_theme_color_override("font_color", col.lightened(0.25))
		var fuel: ProgressBar = r["fuel"]
		fuel.value = p.fuel
		var fill: StyleBoxFlat = r["fill"]
		fill.bg_color = _fuel_color(p.fuel)
		var st: Label = r["state"]
		st.text = state_text(p)
		st.add_theme_color_override("font_color", COL_EMPTY if not p.seated else COL_MUTED)
	others_panel.visible = shown > 0


func _draw_track() -> void:
	if m == null:
		return
	var w := track.size.x
	var y := 14.0
	track.draw_rect(Rect2(0.0, y - 4.0, w, 8.0), Color(0.0, 0.0, 0.0, 0.6))
	track.draw_rect(Rect2(0.0, y - 2.0, w, 4.0), Color(1.0, 1.0, 1.0, 0.25))
	# largada e chegada (quadriculado)
	track.draw_rect(Rect2(-3.0, y - 9.0, 3.0, 18.0), Color(1.0, 1.0, 1.0, 0.9))
	for i in 3:
		for j in 2:
			var c := Color.WHITE if (i + j) % 2 == 0 else Color.BLACK
			track.draw_rect(Rect2(w + float(j) * 5.0, y - 9.0 + float(i) * 6.0, 5.0, 6.0), c)
	var me = m._mouse_player()
	for p in m.players:
		if not is_instance_valid(p) or p.chair == null or p.gone or p == me:
			continue
		var x := progress_of(p) * w
		track.draw_circle(Vector2(x, y), 7.5, Color.BLACK)
		track.draw_circle(Vector2(x, y), 5.5, p.color)
	if me != null and is_instance_valid(me) and me.chair != null and not me.gone:
		var mx := progress_of(me) * w
		track.draw_circle(Vector2(mx, y), 10.5, Color.WHITE)
		track.draw_circle(Vector2(mx, y), 8.0, me.color)


# ================================================================ plaquinhas

func _make_tag() -> Label3D:
	var t := Label3D.new()
	t.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	t.fixed_size = true
	t.pixel_size = TAG_PIXEL
	t.font_size = TAG_FONT
	t.outline_size = 10
	t.outline_modulate = Color.BLACK
	t.no_depth_test = true
	t.render_priority = 2
	t.outline_render_priority = 1
	m.add_child(t)
	return t


func _update_tags() -> void:
	for p in tags.keys():
		if not is_instance_valid(p) or not m.players.has(p):
			if is_instance_valid(tags[p]):
				tags[p].queue_free()
			tags.erase(p)
	var me = m._mouse_player()
	for p in m.players:
		if not is_instance_valid(p) or p.chair == null:
			continue
		if not tags.has(p):
			tags[p] = _make_tag()
		var t: Label3D = tags[p]
		# some pra quem saiu e, na primeira pessoa, a do proprio jogador
		t.visible = not p.gone and not (p == me and m.aiming)
		if not t.visible:
			continue
		t.text = name_of(p)
		var col: Color = p.color
		t.modulate = col.lightened(0.35)
		var base: Vector3 = p.focus_position()
		t.global_position = base + Vector3.UP * (TAG_HEIGHT if p.seated else TAG_HEIGHT_DOWN)
