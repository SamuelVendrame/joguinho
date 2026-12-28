extends "res://sons_luta.gd"
# Sons do Prop Hunt que faltavam: passos, pulo, pouso, deslize, o vento e o impacto do soco do
# auditor, o carimbo de "baixado do inventario", comeco e fim da rodada e o relogio no final.
# (O apito, o "bonk" no item de verdade e os gritos continuam sendo tocados pelo prophunt.gd.)
#
# Mesmo jeito do duelo: este no so OBSERVA os bonecos (jogo.chars) e a fase da rodada, entao
# funciona igual no host e no cliente. Usa o mesmo banco de sons e os mesmos tocadores do
# sons_luta.gd.
#
# Cuidado de jogo: item disfarcado NAO faz som de movimento (entregaria o esconderijo), e
# enquanto o auditor esta de olho fechado ele tambem nao ouve ninguem correndo.

const OUVE_PASSO := 16.0       # passos so de quem esta ate essa distancia da camera

# O que eu lembro de cada boneco de um passo pro outro.
class Visto:
	var id := 0
	var est := ""
	var hp := 0.0
	var chao := true
	var y := 0.0
	var ar_t := 0.0
	var topo := 0.0
	var andou := 0.0
	var pe := false
	var morto := false

var vistos: Array = []
var fase_p := -1
var seg_ant := -1


# No prop hunt a camera e de terceira pessoa; os meus sons tocam cheios do mesmo jeito.
func _eu():
	return jogo.get("me")


func _relogio() -> float:
	var t = jogo.get("hunt_t")
	return float(t) if t != null else 0.0


func _observa(delta: float) -> void:
	var f: int = jogo.state
	if f != fase_p:
		fase_p = f
		seg_ant = -1
		if f == jogo.HIDE:
			tocar("chamada", -1, null, Vector3.ZERO)
		elif f == jogo.HUNT:
			tocar("gongo", -1, null, Vector3.ZERO)
		elif f == jogo.END:
			tocar("buzina", -1, null, Vector3.ZERO)
			depois(0.45, "carimbo")
		else:
			fila.clear()
	if f == jogo.SETUP:
		_chia(0, null, Vector3.ZERO, 0.0, 1.0, delta)
		return
	# relogio: tres bips antes do auditor entrar; tique-taque nos ultimos 10 s da auditoria
	if f == jogo.HIDE:
		var seg := int(ceil(float(jogo.HIDE_TIME) - float(jogo.state_t)))
		if seg != seg_ant:
			seg_ant = seg
			if seg >= 1 and seg <= 3:
				tocar("bip", -1, null, Vector3.ZERO)
	elif f == jogo.HUNT:
		var resta := int(ceil(float(jogo.ROUND_TIME) - float(jogo.hunt_t)))
		if resta != seg_ant:
			seg_ant = resta
			if resta >= 1 and resta <= 10:
				tocar("tique", -1, null, Vector3.ZERO, 1.0 if resta % 2 == 0 else 0.8, 4.0 if resta <= 3 else 0.0)

	var lista: Array = jogo.chars
	while vistos.size() < lista.size():
		vistos.append(Visto.new())
	var eu = _eu()
	var cam := get_viewport().get_camera_3d()
	var cam_pos := cam.global_position if cam != null else Vector3.ZERO
	# auditor de olho fechado nao ouve os outros se mexendo
	var surdo: bool = f == jogo.HIDE and eu != null and eu.role == "cacador"
	var chiou := false
	for i in lista.size():
		var c = lista[i]
		if c == null or not is_instance_valid(c):
			continue
		var v: Visto = vistos[i]
		var est: String = c.state
		var hp: float = c.hp
		var marionete: bool = c.puppet
		var chao: bool = c.net_floor if marionete else c.is_on_floor()
		var vel: float = c.net_speed if marionete else c.speed()
		var pos: Vector3 = c.global_position + Vector3.UP * 0.8
		if v.id != c.get_instance_id():
			v.id = c.get_instance_id()
			v.est = est
			v.hp = hp
			v.chao = chao
			v.y = pos.y
			v.ar_t = 0.0
			v.topo = pos.y
			v.andou = 0.0
			v.morto = c.dead
			continue
		var escondido: bool = c.role != "cacador"
		if escondido and hp < v.hp - 0.4:
			v.hp = hp
			tocar("soco_impacto", i, c, pos)
		if c.dead:
			if not v.morto:
				v.morto = true
				# item irregular baixado do inventario: carimbo. Auditor desligado: tombo.
				if escondido:
					tocar("carimbo", i, c, pos, 1.2, -5.0)
				else:
					tocar("tombo", i, c, pos)
			continue
		var mudo: bool = c.disguise != "" or (surdo and escondido)
		if est != v.est:
			if est == "soco" and not (surdo and escondido):
				tocar("soco_vento", i, c, pos)
			elif est == "desliza" and not mudo:
				tocar("deslize_inicio", i, c, pos)
				if c != eu:
					tocar("deslize_curto", i, c, pos)
		if not mudo:
			if v.chao and not chao:
				v.ar_t = 0.0
				v.topo = pos.y
				if pos.y > v.y + 0.005 and est != "ko":
					tocar("pulo", i, c, pos, 0.9 + 0.03 * float(i % 8))
			elif not chao:
				v.ar_t += delta
				v.topo = maxf(v.topo, pos.y)
			elif not v.chao and v.topo - pos.y > 0.3:
				tocar("pouso", i, c, pos, 1.0, clampf((v.topo - pos.y - 1.0) * 4.0, -5.0, 2.0))
			if chao and est == "livre" and vel > 1.2:
				v.andou += vel * delta
				if v.andou >= PASSO_M:
					v.andou = 0.0
					v.pe = not v.pe
					if c == eu or cam_pos.distance_to(pos) < OUVE_PASSO:
						tocar("passo", i, c, pos, 1.08 if v.pe else 0.94)
			# o chiado continuo e so pro meu deslize; o dos outros e o som curto la de cima
			if c == eu and est == "desliza" and chao:
				chiou = true
				_chia(0, c, pos, clampf((vel - 2.0) / 7.0, 0.0, 1.0), 0.82 + 0.4 * clampf(vel / 12.0, 0.0, 1.0), delta)
		v.est = est
		v.hp = hp
		v.chao = chao
		v.y = pos.y
	if not chiou:
		_chia(0, null, Vector3.ZERO, 0.0, 1.0, delta)
