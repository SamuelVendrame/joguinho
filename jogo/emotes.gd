extends Control
# Rodinha de emotes. Quem usa: segura a tecla -> open(); manda o movimento do mouse em feed();
# solta a tecla -> close() devolve o indice escolhido (ou -1). Funciona com o mouse preso ou solto.
# Os nomes de LIST sao estados do boneco (voluntario.gd animate).

const UI = preload("res://ui.gd")

const LIST := [["danca", "REQUEBRA"], ["torcida", "COMEMORA"], ["aceno", "ACENA"], ["triste", "LAMENTA"],
	["samba", "SAMBA"], ["pombo", "POMBO"]]      # novos sempre no fim: o indice vai pela rede
const TIMES := [8.0, 3.0, 2.5, 3.0, 8.0, 6.0]      # quanto tempo cada um dura (andar ou bater cancela antes)
const R_IN := 62.0
const R_OUT := 190.0
const CENTER := Vector2(640.0, 360.0)

var aim := Vector2.ZERO
var pick := -1
var font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(1280.0, 720.0)
	font = UI.font(true)
	visible = false


func open() -> void:
	aim = Vector2.ZERO
	pick = -1
	visible = true
	queue_redraw()


func feed(rel: Vector2) -> void:
	if not visible:
		return
	aim = (aim + rel).limit_length(120.0)
	var was := pick
	pick = -1
	if aim.length() > 26.0:
		var n := LIST.size()
		var a := fposmod(atan2(aim.x, -aim.y), TAU)      # 0 = pra cima, cresce no sentido do relogio
		pick = int(fposmod(a + PI / float(n), TAU) / (TAU / float(n))) % n
	if pick != was:
		queue_redraw()
	queue_redraw()


func close() -> int:
	var p := pick if visible else -1
	visible = false
	return p


static func id_of(k: int) -> String:
	return str(LIST[k][0]) if k >= 0 and k < LIST.size() else ""


static func time_of(k: int) -> float:
	return float(TIMES[k]) if k >= 0 and k < TIMES.size() else 0.0


func _slice(a0: float, a1: float, r0: float, r1: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var steps := 14
	for i in steps + 1:
		var a := lerpf(a0, a1, float(i) / float(steps))
		pts.append(CENTER + Vector2(sin(a), -cos(a)) * r1)
	for i in steps + 1:
		var a := lerpf(a1, a0, float(i) / float(steps))
		pts.append(CENTER + Vector2(sin(a), -cos(a)) * r0)
	return pts


func _draw() -> void:
	var n := LIST.size()
	var step := TAU / float(n)
	draw_circle(CENTER, R_OUT + 8.0, Color(UI.INK.r, UI.INK.g, UI.INK.b, 0.55))
	for i in n:
		var mid := float(i) * step
		var gap := 0.03
		var on := i == pick
		var pts := _slice(mid - step * 0.5 + gap, mid + step * 0.5 - gap, R_IN, R_OUT + (10.0 if on else 0.0))
		draw_colored_polygon(pts, UI.ORANGE if on else UI.PAPER)
		pts.append(pts[0])
		draw_polyline(pts, UI.INK, 3.0, true)
		var at := CENTER + Vector2(sin(mid), -cos(mid)) * (R_IN + R_OUT) * 0.5
		var txt := str(LIST[i][1])
		var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		draw_string(font, at + Vector2(-w * 0.5, 8.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, UI.PAPER if on else UI.INK)
	draw_circle(CENTER, R_IN - 8.0, UI.INK)
	var t2 := "EMOTE"
	var w2 := font.get_string_size(t2, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	draw_string(font, CENTER + Vector2(-w2 * 0.5, 6.0), t2, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, UI.WARN)
	draw_circle(CENTER + aim * 0.4, 5.0, UI.WARN)
