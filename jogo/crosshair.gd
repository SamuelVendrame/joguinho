extends Control
# Mira da escopeta: um anel do tamanho do espalhamento dos chumbos + ponto no centro.
# A cor avisa o que o tiro vai fazer no alvo que esta na mira.

var radius := 40.0
var color := Color.WHITE
var caption := ""


func set_state(r: float, c: Color, text: String) -> void:
	if absf(r - radius) > 0.5 or c != color or text != caption:
		radius = r
		color = c
		caption = text
		queue_redraw()


func _draw() -> void:
	var c := size / 2.0
	draw_arc(c, radius + 1.5, 0.0, TAU, 64, Color(0.0, 0.0, 0.0, 0.6), 4.0, true)
	draw_arc(c, radius, 0.0, TAU, 64, color, 2.0, true)
	draw_circle(c, 4.5, Color(0.0, 0.0, 0.0, 0.6))
	draw_circle(c, 3.0, color)
	# quatro tracinhos em volta
	for i in 4:
		var d := Vector2.RIGHT.rotated(float(i) * PI / 2.0)
		draw_line(c + d * (radius + 6.0), c + d * (radius + 16.0), color, 2.0, true)
	if caption != "":
		var font := get_theme_default_font()
		var fs := 20
		var w := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var pos := c + Vector2(-w / 2.0, radius + 44.0)
		draw_string_outline(font, pos, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color.BLACK)
		draw_string(font, pos, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)
