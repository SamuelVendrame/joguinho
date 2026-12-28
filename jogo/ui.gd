extends RefCounted
# Kit de interface do jogo: a cara de "reparticao publica" (papel, tarja amarela e preta,
# cracha, carimbo). Todas as telas e minigames devem montar a interface por aqui,
# pra ficar tudo com a mesma aparencia.
#
# Uso: const UI = preload("res://ui.gd")
#   UI.hazard(layer, Vector2(0, 0), Vector2(1280, 10))
#   var card = UI.card(layer, Vector2(40, 24), Vector2(380, 70), nome, cor)   # cracha com barra
#   UI.set_bar(card["bar"], 0.6)
#   var b = UI.banner(layer, 250.0)   ;   UI.set_banner(b, "TITULO", "linha de baixo")
#   UI.keys(layer, [["WASD", "anda"], ["J", "soco"]])
#   var s = UI.stamp(layer, Vector2(640, 170))   ;   UI.set_stamp(s, "APROVADO")
# As medidas sao pra tela base de 1280x720 (o projeto estica sozinho).

const PAPER := Color(0.97, 0.96, 0.93)
const INK := Color(0.11, 0.115, 0.125)
const MUTED := Color(0.38, 0.39, 0.37)
const LINE := Color(0.79, 0.77, 0.72)
const WARN := Color(0.95, 0.76, 0.11)
const ORANGE := Color(0.95, 0.4, 0.11)
const RED := Color(0.85, 0.14, 0.1)
const GREEN := Color(0.18, 0.66, 0.43)
const DARK := Color(0.09, 0.095, 0.11, 0.93)
const LIGHT := Color(0.93, 0.93, 0.9)

static var _font: Font = null
static var _font_bold: Font = null
static var _stripes: ImageTexture = null


# Letra estreita do sistema (Bahnschrift vem no Windows 10 e 11); se nao achar, usa a padrao.
static func font(bold: bool = false) -> Font:
	if _font == null:
		_font = _system_font(500)
		_font_bold = _system_font(700)
	return _font_bold if bold else _font


static func _system_font(weight: int) -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Arial Narrow", "Liberation Sans Narrow", "DejaVu Sans Condensed"])
	f.font_weight = weight
	f.font_stretch = 82
	f.allow_system_fallback = true
	return f


static func box(bg: Color, border: Color = Color(0, 0, 0, 0), border_w: int = 0, radius: int = 3, pad: float = 0.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad * 0.55
	sb.content_margin_bottom = pad * 0.55
	return sb


# Painel solto. kind: "paper" (papel com borda e sombra seca), "dark" (chapa escura), "line" (so borda)
static func panel(parent: Node, pos: Vector2, size: Vector2, kind: String = "paper") -> Panel:
	var p := Panel.new()
	p.position = pos
	p.size = size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb: StyleBoxFlat
	if kind == "dark":
		sb = box(DARK, Color(0, 0, 0, 0), 0, 3)
	elif kind == "line":
		sb = box(Color(0, 0, 0, 0), INK, 2, 3)
	else:
		sb = box(PAPER, INK, 2, 3)
		sb.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
		sb.shadow_size = 1
		sb.shadow_offset = Vector2(4.0, 4.0)
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	return p


# Texto. outline > 0: contorno escuro (pra texto solto em cima do 3D).
static func text(parent: Node, txt: String, pos: Vector2, size: Vector2, px: int, col: Color = INK,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, bold: bool = true, outline: int = 0) -> Label:
	var l := Label.new()
	l.text = txt
	l.position = pos
	l.size = size
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.clip_text = true
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	style_label(l, px, col, bold, outline)
	parent.add_child(l)
	return l


# Liga a quebra de linha num texto (o tamanho tem que ser dado de novo depois de ligar).
static func wrap_text(l: Label, size: Vector2) -> Label:
	l.clip_text = false
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	l.size = size
	return l


static func style_label(l: Label, px: int, col: Color = INK, bold: bool = true, outline: int = 0) -> void:
	l.add_theme_font_override("font", font(bold))
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", outline)
	l.add_theme_color_override("font_outline_color", Color(0.04, 0.04, 0.05))


# Tarja de obra (listras amarelas e pretas).
static func hazard(parent: Node, pos: Vector2, size: Vector2) -> TextureRect:
	if _stripes == null:
		var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		for y in 32:
			for x in 32:
				img.set_pixel(x, y, WARN if ((x + y) % 32) < 16 else INK)
		_stripes = ImageTexture.create_from_image(img)
	var t := TextureRect.new()
	t.texture = _stripes
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_TILE
	t.position = pos
	t.size = size
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(t)
	return t


# Barra (vida, cinto, tempo). Devolve {back, fill, w}.
static func bar(parent: Node, pos: Vector2, size: Vector2, col: Color = GREEN) -> Dictionary:
	var back := ColorRect.new()
	back.color = INK
	back.position = pos
	back.size = size
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(back)
	var fill := ColorRect.new()
	fill.color = col
	fill.position = pos + Vector2(3.0, 3.0)
	fill.size = size - Vector2(6.0, 6.0)
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(fill)
	return {"back": back, "fill": fill, "w": size.x - 6.0}


static func set_bar(b: Dictionary, frac: float, col = null) -> void:
	var fill: ColorRect = b["fill"]
	fill.size.x = float(b["w"]) * clampf(frac, 0.0, 1.0)
	if col != null:
		fill.color = col


static func show_bar(b: Dictionary, on: bool) -> void:
	b["back"].visible = on
	b["fill"].visible = on


# Cracha: cartao de papel com faixa colorida, nome e (opcional) barra embaixo.
# right = true espelha (faixa e texto pra direita). Devolve {root, name, sub, bar}.
static func card(parent: Node, pos: Vector2, size: Vector2, title: String, col: Color, with_bar: bool = true, right: bool = false) -> Dictionary:
	var root := Control.new()
	root.position = pos
	root.size = size
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(root)
	panel(root, Vector2.ZERO, size, "paper")
	var strip := ColorRect.new()
	strip.color = col
	strip.position = Vector2(size.x - 14.0 if right else 2.0, 2.0)
	strip.size = Vector2(12.0, size.y - 4.0)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(strip)
	var x0 := 12.0 if right else 24.0
	var w := size.x - 36.0
	var al := HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT
	var name_h := size.y * (0.52 if with_bar else 0.62)
	var nl := text(root, title, Vector2(x0, 3.0), Vector2(w, name_h), int(name_h * 0.72), INK, al, true)
	var sub := text(root, "", Vector2(x0, name_h), Vector2(w, size.y - name_h - 4.0), 15, MUTED, al, false)
	var b = null
	if with_bar:
		b = bar(root, Vector2(x0, size.y - 24.0), Vector2(w, 16.0), GREEN)
		sub.visible = false
	return {"root": root, "name": nl, "sub": sub, "bar": b, "strip": strip}


# Faixa de aviso no meio da tela: titulo grande em papel com tarja em cima e embaixo, e uma
# linha menor. Some sozinha quando os dois textos estao vazios. Devolve {root, big, sub}.
static func banner(parent: Node, y: float, width: float = 860.0) -> Dictionary:
	var root := Control.new()
	root.position = Vector2((1280.0 - width) * 0.5, y)
	root.size = Vector2(width, 150.0)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.visible = false
	parent.add_child(root)
	var back := panel(root, Vector2.ZERO, Vector2(width, 150.0), "paper")
	var top := hazard(root, Vector2(2.0, 2.0), Vector2(width - 4.0, 8.0))
	var big := text(root, "", Vector2(16.0, 12.0), Vector2(width - 32.0, 74.0), 54, INK, HORIZONTAL_ALIGNMENT_CENTER, true)
	var sub := text(root, "", Vector2(24.0, 84.0), Vector2(width - 48.0, 60.0), 21, MUTED, HORIZONTAL_ALIGNMENT_CENTER, false)
	wrap_text(sub, Vector2(width - 48.0, 60.0))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return {"root": root, "big": big, "sub": sub, "back": back, "top": top, "w": width}


static func set_banner(b: Dictionary, big: String, sub: String = "", col: Color = INK) -> void:
	var root: Control = b["root"]
	root.visible = big != "" or sub != ""
	var bl: Label = b["big"]
	var sl: Label = b["sub"]
	bl.text = big
	bl.add_theme_color_override("font_color", col)
	sl.text = sub
	var lines := sub.count("\n") + 1 if sub != "" else 0
	var h := 96.0 + lines * 28.0 if sub != "" else 98.0
	if big == "":
		h = 40.0 + lines * 28.0
		sl.position.y = 22.0
	else:
		sl.position.y = 84.0
	sl.size = Vector2(float(b["w"]) - 48.0, lines * 28.0 + 6.0)
	bl.visible = big != ""
	var back: Panel = b["back"]
	back.size.y = h
	root.size.y = h


# Tira de controles no pe da tela: [["WASD", "anda"], ["J", "soco"], ...]. Devolve o HBox.
static func keys(parent: Node, items: Array, y: float = 676.0) -> Control:
	var root := Control.new()
	root.position = Vector2(0.0, y)
	root.size = Vector2(1280.0, 44.0)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(root)
	panel(root, Vector2.ZERO, Vector2(1280.0, 44.0), "dark")
	var row := HBoxContainer.new()
	row.position = Vector2(20.0, 7.0)
	row.size = Vector2(1240.0, 30.0)
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.name = "Row"
	root.add_child(row)
	set_keys(root, items)
	return root


static func set_keys(root: Control, items: Array) -> void:
	var row: Node = root.get_node("Row")
	for c in row.get_children():
		row.remove_child(c)
		c.queue_free()
	for it in items:
		var k := str(it[0])
		if k != "":
			var cap := PanelContainer.new()
			cap.add_theme_stylebox_override("panel", box(PAPER, INK, 2, 4, 9.0))
			cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var kl := Label.new()
			kl.text = k
			style_label(kl, 16, INK, true)
			cap.add_child(kl)
			row.add_child(cap)
		var al := Label.new()
		al.text = str(it[1]) + "   "
		style_label(al, 17, LIGHT, false)
		al.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(al)


# Etiqueta pequena escura (rodada, fase, contador). Devolve o Label; o fundo acompanha o tamanho dado.
static func chip(parent: Node, txt: String, pos: Vector2, size: Vector2, px: int = 18, col: Color = WARN) -> Label:
	panel(parent, pos, size, "dark")
	return text(parent, txt, pos, size, px, col, HORIZONTAL_ALIGNMENT_CENTER, true)


# Prancheta: painel de papel com titulo e um texto de varias linhas. Devolve {root, title, body}.
static func sheet(parent: Node, pos: Vector2, size: Vector2, title: String) -> Dictionary:
	var root := Control.new()
	root.position = pos
	root.size = size
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(root)
	panel(root, Vector2.ZERO, size, "paper")
	var head := ColorRect.new()
	head.color = INK
	head.position = Vector2(2.0, 2.0)
	head.size = Vector2(size.x - 4.0, 26.0)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(head)
	var tl := text(root, title, Vector2(10.0, 2.0), Vector2(size.x - 20.0, 26.0), 16, PAPER, HORIZONTAL_ALIGNMENT_LEFT, true)
	var body := text(root, "", Vector2(10.0, 32.0), Vector2(size.x - 20.0, size.y - 38.0), 17, INK, HORIZONTAL_ALIGNMENT_LEFT, false)
	body.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	return {"root": root, "title": tl, "body": body, "back": root.get_child(0)}


# Ajusta a altura da prancheta ao numero de linhas.
static func set_sheet(sh: Dictionary, txt: String, line_h: float = 22.0) -> void:
	var body: Label = sh["body"]
	body.text = txt
	var h := 44.0 + maxf(1.0, float(txt.count("\n"))) * line_h
	body.size.y = h - 38.0
	var back: Panel = sh["back"]
	back.size.y = h


# Carimbo vermelho torto. Devolve {root, label}. set_stamp("") esconde.
static func stamp(parent: Node, center: Vector2, width: float = 900.0) -> Dictionary:
	var root := Panel.new()
	root.size = Vector2(width, 96.0)
	root.position = center - root.size * 0.5
	root.pivot_offset = root.size * 0.5
	root.rotation = -0.07
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := box(Color(0.97, 0.96, 0.93, 0.88), RED, 6, 6)
	root.add_theme_stylebox_override("panel", sb)
	root.visible = false
	parent.add_child(root)
	var l := text(root, "", Vector2(10.0, 4.0), Vector2(width - 20.0, 88.0), 52, RED, HORIZONTAL_ALIGNMENT_CENTER, true)
	return {"root": root, "label": l}


static func set_stamp(s: Dictionary, txt: String) -> void:
	var root: Panel = s["root"]
	root.visible = txt != ""
	var l: Label = s["label"]
	l.text = txt


# Tema pros controles de verdade (botao, campo de texto, painel) no mesmo estilo.
static func theme() -> Theme:
	var t := Theme.new()
	t.default_font = font(true)
	t.default_font_size = 20
	var pn := box(Color(0.09, 0.095, 0.11, 0.94), INK, 2, 4, 26.0)
	t.set_stylebox("panel", "PanelContainer", pn)
	t.set_stylebox("normal", "Button", box(PAPER, INK, 2, 3, 18.0))
	t.set_stylebox("hover", "Button", box(WARN, INK, 2, 3, 18.0))
	t.set_stylebox("pressed", "Button", box(ORANGE, INK, 2, 3, 18.0))
	t.set_stylebox("disabled", "Button", box(Color(0.3, 0.31, 0.33, 0.8), INK, 2, 3, 18.0))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), ORANGE, 4, 3, 18.0))
	t.set_font_size("font_size", "Button", 24)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, "Button", INK)
	t.set_color("font_disabled_color", "Button", Color(0.62, 0.63, 0.65))
	t.set_stylebox("normal", "LineEdit", box(Color(0.02, 0.02, 0.03, 0.92), LINE, 2, 3, 14.0))
	t.set_stylebox("focus", "LineEdit", box(Color(0.02, 0.02, 0.03, 0.95), ORANGE, 2, 3, 14.0))
	t.set_font_size("font_size", "LineEdit", 24)
	return t
