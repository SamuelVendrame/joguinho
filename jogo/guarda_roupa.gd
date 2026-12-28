extends Control
# Tela "MEU PRESO": o jogador monta o voluntario que usa nos minigames a pe (duelo, cadeiras,
# prop hunt). Uma linha por categoria (anterior / proximo), previa girando, ALEATORIO.
# A escolha fica em user://preso.json (roupas.gd), separada do visual.json do modo corrida.
#
#   var ui = load("res://guarda_roupa.gd").new()
#   layer.add_child(ui)
#   ui.closed.connect(func(): ...)      # ja salvou

signal closed

const UI = preload("res://ui.gd")
const Roupas = preload("res://roupas.gd")
const VolScript = preload("res://voluntario.gd")

const SPIN := 0.8               # rad/s da previa girando
const ROW_H := 45.0

var code := ""
var root: Control
var vp: SubViewport
var turn: Node3D
var doll = null
var names: Array = []           # Label do item de cada categoria
var summary: Label
var done := false
var pose := "parado"
var pose_t := 0.0


func _fit() -> void:
	# tela base 1280x720 centralizada (o projeto estica; em tela mais larga sobra borda escura)
	position = Vector2.ZERO
	size = get_viewport_rect().size
	if root != null:
		root.position = ((size - Vector2(1280.0, 720.0)) * 0.5).floor()


func _ready() -> void:
	code = Roupas.carrega()
	top_level = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UI.theme()
	var bg := ColorRect.new()
	bg.color = Color(0.09, 0.095, 0.11)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	root = Control.new()
	root.size = Vector2(1280.0, 720.0)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_fit()
	get_viewport().size_changed.connect(_fit)

	UI.hazard(root, Vector2(0.0, 0.0), Vector2(1280.0, 10.0))
	UI.text(root, "MEU PRESO", Vector2(40.0, 16.0), Vector2(500.0, 50.0), 40, UI.WARN)
	UI.text(root, "ficha de vestuario do voluntario  -  vale no duelo, nas cadeiras e no prop hunt",
		Vector2(290.0, 26.0), Vector2(700.0, 34.0), 18, UI.LIGHT, HORIZONTAL_ALIGNMENT_LEFT, false)

	# ---- esquerda: a ficha, uma linha por categoria ----
	var n := Roupas.CATS.size()
	var sheet_h := 44.0 + n * ROW_H + 34.0
	UI.panel(root, Vector2(40.0, 76.0), Vector2(640.0, sheet_h), "paper")
	var head := ColorRect.new()
	head.color = UI.INK
	head.position = Vector2(42.0, 78.0)
	head.size = Vector2(636.0, 28.0)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(head)
	UI.text(root, "FORMULARIO 27-B  -  ROUPA E APARENCIA", Vector2(52.0, 78.0), Vector2(600.0, 28.0), 16, UI.PAPER)
	var y := 114.0
	for i in n:
		if i == Roupas.N_ROUPA:
			# daqui pra baixo e o corpo
			var ln := ColorRect.new()
			ln.color = UI.LINE
			ln.position = Vector2(56.0, y + 14.0)
			ln.size = Vector2(608.0, 2.0)
			ln.mouse_filter = Control.MOUSE_FILTER_IGNORE
			root.add_child(ln)
			UI.text(root, "CORPO", Vector2(300.0, y + 3.0), Vector2(120.0, 24.0), 15, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER).add_theme_stylebox_override("normal", UI.box(UI.PAPER))
			y += 30.0
		UI.text(root, str(Roupas.CATS[i]["nome"]), Vector2(58.0, y), Vector2(190.0, 40.0), 19, UI.MUTED)
		var prev := _btn("<", Vector2(250.0, y), Vector2(46.0, 40.0), _step.bind(i, -1))
		var nl := UI.text(root, "", Vector2(300.0, y), Vector2(310.0, 40.0), 22, UI.INK, HORIZONTAL_ALIGNMENT_CENTER)
		names.append(nl)
		_btn(">", Vector2(614.0, y), Vector2(46.0, 40.0), _step.bind(i, 1))
		if i == 0:
			prev.grab_focus.call_deferred()
		y += ROW_H

	# ---- direita: previa e botoes ----
	UI.panel(root, Vector2(716.0, 76.0), Vector2(524.0, 470.0), "paper")
	var holder := SubViewportContainer.new()
	holder.position = Vector2(720.0, 80.0)
	holder.size = Vector2(516.0, 462.0)
	holder.stretch = true
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(holder)
	vp = SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	holder.add_child(vp)
	_build_preview()
	UI.panel(root, Vector2(716.0, 556.0), Vector2(524.0, 52.0), "dark")
	summary = UI.text(root, "", Vector2(728.0, 558.0), Vector2(500.0, 48.0), 16, UI.LIGHT, HORIZONTAL_ALIGNMENT_LEFT, false)
	UI.wrap_text(summary, Vector2(500.0, 48.0))
	_btn("ALEATORIO", Vector2(716.0, 620.0), Vector2(168.0, 52.0), _on_random)
	_btn("TIRAR TUDO", Vector2(894.0, 620.0), Vector2(168.0, 52.0), _on_clear)
	_btn("SALVAR E VOLTAR", Vector2(1072.0, 620.0), Vector2(168.0, 52.0), _on_back).add_theme_font_size_override("font_size", 19)
	UI.hazard(root, Vector2(0.0, 710.0), Vector2(1280.0, 10.0))
	_refresh()


func _btn(txt: String, pos: Vector2, sz: Vector2, cb: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.position = pos
	b.size = sz
	# o tema da margem larga pros botoes do menu; aqui os de seta sao estreitos
	for st in ["normal", "hover", "pressed", "focus"]:
		var sb: StyleBoxFlat = theme.get_stylebox(st, "Button").duplicate()
		sb.content_margin_left = 4.0
		sb.content_margin_right = 4.0
		b.add_theme_stylebox_override(st, sb)
	b.pressed.connect(cb)
	root.add_child(b)
	return b


func _build_preview() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.74, 0.76, 0.74)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1.0, 1.0, 1.0)
	env.ambient_light_energy = 0.75
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40.0, 150.0, 0.0)
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 34.0
	vp.add_child(cam)
	cam.look_at_from_position(Vector3(0.0, 1.35, 4.25), Vector3(0.0, 1.12, 0.0), Vector3.UP)
	cam.current = true
	# regua de fichamento atras do boneco
	for k in 5:
		var mark := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(3.2, 0.012, 0.01)
		mark.mesh = bm
		var mm := StandardMaterial3D.new()
		mm.albedo_color = Color(0.6, 0.62, 0.6)
		mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mark.material_override = mm
		mark.position = Vector3(0.0, 0.4 + k * 0.4, -1.2)
		vp.add_child(mark)
	turn = Node3D.new()
	vp.add_child(turn)
	turn.rotation.y = 0.5


func _cfg() -> Dictionary:
	var cfg := {"skin": Roupas.PELES[1], "hair": Roupas.CABELOS[0], "wing": Color(0.24, 0.55, 0.95), "hair_style": "curto",
		"number": "0027", "mustache": false, "glasses": false, "detail": true, "roupa": code}
	Roupas.corpo(cfg, code)
	return cfg


func _refresh() -> void:
	for i in names.size():
		var l: Label = names[i]
		l.text = Roupas.nome_item(code, i)
	if summary != null:
		summary.text = "VESTE: " + Roupas.resumo(code)
	if turn == null:
		return
	if doll != null:
		doll.queue_free()
	doll = VolScript.new()
	turn.add_child(doll)
	doll.build(_cfg())


func _step(cat: int, dir: int) -> void:
	code = Roupas.com(code, cat, Roupas.indice(code, cat) + dir)
	_refresh()


func _on_random() -> void:
	code = Roupas.sorteio_completo()
	_refresh()


func _on_clear() -> void:
	# tira so a roupa; o corpo escolhido fica
	for i in Roupas.N_ROUPA:
		code = Roupas.com(code, i, 0)
	_refresh()


func _on_back() -> void:
	if done:
		return
	done = true
	Roupas.salva(code)
	closed.emit()
	queue_free()


func _process(delta: float) -> void:
	if turn == null or doll == null:
		return
	turn.rotate_y(SPIN * delta)
	# de vez em quando ele comemora, pra dar pra ver a roupa mexendo
	pose_t += delta
	if pose_t > 6.0:
		pose_t = 0.0
		pose = "torcida" if pose == "parado" else "parado"
	elif pose != "parado" and pose_t > 1.6:
		pose = "parado"
	doll.animate(delta, pose)


# Esc fecha (e nao deixa a tecla chegar no menu, que fecharia o jogo).
func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_on_back()
