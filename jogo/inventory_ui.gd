extends Control
# Tela de inventario: escolhe roupas, cores e acessorios do boneco, com previa girando.
# Autossuficiente: basta instanciar e adicionar numa CanvasLayer. Emite `closed` ao sair
# (ja salvou a escolha em user://visual.json).
#
#   var ui = load("res://inventory_ui.gd").new()
#   layer.add_child(ui)
#   ui.closed.connect(func(): ...)

signal closed

const Cosmetics = preload("res://cosmetics.gd")
const PlayerScript = preload("res://player.gd")

const PREVIEW_COLOR := Color(0.9, 0.2, 0.2)   # cor "do jogador" usada na previa
const SPIN_SPEED := 0.9                        # rad/s do boneco girando

var look := {}
var mannequin                 # player.gd em modo manequim (sem fisica ativa)
var pivot: Node3D
var item_buttons := {}        # "cat/id" -> Button
var summary: Label
var tabs: TabContainer
var done := false


func _fit_screen() -> void:
	position = Vector2.ZERO
	size = get_viewport_rect().size


func _ready() -> void:
	look = Cosmetics.load_saved()
	# Ocupa a tela inteira sempre, mesmo se o no pai nao tiver tamanho (o menu abre a tela
	# como filha de um no sem area, e ai as ancoras sozinhas deixavam tudo espremido no canto).
	top_level = true
	_fit_screen()
	get_viewport().size_changed.connect(_fit_screen)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.08, 0.11, 0.97)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 28)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)

	var title := Label.new()
	title.text = "PERSONALIZAR BONECO"
	title.add_theme_font_size_override("font_size", 34)
	root.add_child(title)

	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 24)
	root.add_child(row)

	# ---- esquerda: categorias em abas ----
	tabs = TabContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.size_flags_stretch_ratio = 1.5
	row.add_child(tabs)
	for cat in Cosmetics.CATS:
		_build_tab(cat)

	# ---- direita: previa + botoes ----
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 12)
	row.add_child(right)

	var holder := SubViewportContainer.new()
	holder.stretch = true
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.custom_minimum_size = Vector2(320.0, 320.0)
	right.add_child(holder)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	holder.add_child(vp)
	_build_preview(vp)

	summary = Label.new()
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.add_theme_font_size_override("font_size", 15)
	right.add_child(summary)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	right.add_child(buttons)
	var rnd := Button.new()
	rnd.text = "ALEATORIO"
	rnd.custom_minimum_size = Vector2(0.0, 48.0)
	rnd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rnd.pressed.connect(_on_random)
	buttons.add_child(rnd)
	var back := Button.new()
	back.text = "VOLTAR"
	back.custom_minimum_size = Vector2(0.0, 48.0)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.pressed.connect(_on_back)
	buttons.add_child(back)

	_refresh()


func _build_tab(cat: String) -> void:
	var scroll := ScrollContainer.new()
	scroll.name = Cosmetics.CAT_NAMES[cat]
	tabs.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(grid)
	for it in Cosmetics.CATALOG[cat]:
		var id: String = it[0]
		var b := Button.new()
		b.text = it[1]
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(150.0, 56.0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if it.size() > 2:
			# amostra da cor do lado do nome
			var c: Color = it[2]
			if c.a > 0.5:
				var sw := ColorRect.new()
				sw.color = c
				sw.custom_minimum_size = Vector2(18.0, 18.0)
				sw.position = Vector2(8.0, 19.0)
				sw.size = Vector2(18.0, 18.0)
				sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
				b.add_child(sw)
		b.pressed.connect(_on_item.bind(cat, id))
		grid.add_child(b)
		item_buttons[cat + "/" + id] = b


func _build_preview(vp: SubViewport) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.13, 0.15, 0.2)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1.0, 1.0, 1.0)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40.0, -35.0, 0.0)
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 40.0
	vp.add_child(cam)
	cam.position = Vector3(0.0, 1.25, -3.3)
	cam.look_at_from_position(cam.position, Vector3(0.0, 0.85, 0.0), Vector3.UP)
	cam.current = true

	pivot = Node3D.new()
	vp.add_child(pivot)
	# manequim: o mesmo boneco do jogo, com a cadeira congelada e sem entrar na corrida
	mannequin = PlayerScript.new()
	mannequin.index = 0
	mannequin.device = ""
	mannequin.color = PREVIEW_COLOR
	pivot.add_child(mannequin)
	mannequin.build(Vector3.ZERO)
	mannequin.active = false
	mannequin.chair.freeze = true


func _refresh() -> void:
	if mannequin != null:
		Cosmetics.apply(mannequin, look)
	for key in item_buttons:
		var b: Button = item_buttons[key]
		var parts: PackedStringArray = String(key).split("/")
		b.set_pressed_no_signal(look.get(parts[0], "") == parts[1])
	if summary != null:
		var lines: Array[String] = []
		for cat in Cosmetics.CATS:
			lines.append("%s: %s" % [Cosmetics.CAT_NAMES[cat], Cosmetics.item_name(cat, look[cat])])
		summary.text = "  |  ".join(lines)


func _on_item(cat: String, id: String) -> void:
	if not Cosmetics.has_item(cat, id):
		return
	look[cat] = id
	_refresh()


func _on_random() -> void:
	look = Cosmetics.random_look()
	_refresh()


func _on_back() -> void:
	if done:
		return
	done = true
	Cosmetics.save_look(look)
	closed.emit()
	queue_free()


func _process(delta: float) -> void:
	if pivot != null:
		pivot.rotate_y(SPIN_SPEED * delta)


# Esc fecha a tela (e nao deixa a tecla chegar no jogo, que fecharia tudo).
func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_on_back()
