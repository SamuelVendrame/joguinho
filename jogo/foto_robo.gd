extends RefCounted
# Robos do RECADASTRAMENTO FACIAL. think() devolve o mesmo `cmd` que o teclado preenche, entao o
# robo joga pelas mesmas regras e pela mesma fisica que gente (nao enxerga atras, nao ve
# atraves de biombo, fica cego com flash, gira o "mouse" com velocidade limitada).
#
# Cada um tem uma personalidade (KINDS). Os numeros foram pensados pra parecer gente (uma pessoa
# leva de 0,5 a 0,8 s entre ver um rosto e clicar em cima dele; o robo = react + o tempo de girar):
# demoram pra reagir, erram a mira de longe, gastam flash em quem virou a cara, caem no "psiu".

const Preso = preload("res://foto_preso.gd")

# react: segundos vendo o alvo antes de conseguir clicar. err: erro de mira (graus).
# cover: chance de tampar o rosto ao ver uma camera apontada. psiu: gosto por chamar de costas.
# curious: chance de virar quando ouve "psiu". turn: velocidade do "mouse" (rad/s).
# tap: chance de, vendo alguem de costas, chegar colado e cutucar o ombro.
# hunt: chance de ir atras de gente (o resto do tempo passeia). far: de quanto longe arrisca a foto (m).
# rest: depois de cada clique fica uns segundos "conferindo a foto" sem cacar ninguem (x este fator).
const KINDS := {
	"paparazzo": {"react": 0.45, "err": 3.2, "cover": 0.12, "psiu": 0.3, "curious": 0.3, "turn": 9.5, "hunt": 0.85, "far": 8.0, "rest": 0.9, "tap": 0.5},
	"timido": {"react": 0.55, "err": 4.5, "cover": 0.85, "psiu": 0.05, "curious": 0.25, "turn": 7.5, "hunt": 0.35, "far": 6.0, "rest": 1.3, "tap": 0.1},
	"traira": {"react": 0.42, "err": 3.6, "cover": 0.3, "psiu": 0.85, "curious": 0.15, "turn": 8.5, "hunt": 0.75, "far": 7.0, "rest": 1.0, "tap": 0.8},
	"distraido": {"react": 0.56, "err": 5.2, "cover": 0.2, "psiu": 0.1, "curious": 0.9, "turn": 5.5, "hunt": 0.5, "far": 6.5, "rest": 1.3, "tap": 0.15},
	"burocrata": {"react": 0.48, "err": 4.2, "cover": 0.45, "psiu": 0.3, "curious": 0.5, "turn": 7.5, "hunt": 0.6, "far": 7.0, "rest": 1.0, "tap": 0.3},
}
const ORDER := ["burocrata", "paparazzo", "timido", "traira", "distraido"]
const SEE_DIST := 15.0
const SEE_COS := 0.42          # enxerga ~65 graus pra cada lado


static func new_ai(c, i: int, rng: RandomNumberGenerator) -> Dictionary:
	var kind: String = ORDER[(i + rng.randi() % 2) % ORDER.size()]
	return {"kind": kind, "p": KINDS[kind], "mode": "ronda", "tgt": -1, "see_t": 0.0, "aim_off": Vector2.ZERO, "aim_t": 0.0,
		"path": [], "pi": 0, "wait": rng.randf_range(0.2, 1.4), "perc": rng.randf_range(0.0, 0.15), "yaw": c.yaw, "pitch": 0.0,
		"scan": 0.0, "scan_t": 0.0, "cover_t": 0.0, "flee_t": 0.0, "flee_dir": Vector2.ZERO, "threat": -1, "threat_t": 0.0,
		"stalk": -1, "stalk_t": 0.0, "psiu_roll": -1, "hear_t": 0.0, "hear_yaw": 0.0, "hear_wait": 0.0,
		"chk_t": 0.0, "chk_pos": c.pos, "jump_t": 0.0, "duck_t": 0.0, "strafe": 1.0, "strafe_t": 0.0, "blind_dir": Vector2.ZERO,
		"shots": 0, "idle_t": 0.0, "rest_t": 0.0, "poke_t": 0.0, "tap_roll": 0, "pounce_t": 0.0, "pounce_n": 0.0, "bore": -1, "bore_t": 0.0}


# O robo ouviu um "psiu" vindo de `from`. Curioso vira pra olhar (e mostra o rosto).
static func hear(g, c, a: Dictionary, from: Vector3) -> void:
	if c.blind_t > 0.0 or a["mode"] == "mira" or c.pos.distance_to(from) > 12.0:
		return
	var p: Dictionary = a["p"]
	if g.rng.randf() < float(p["curious"]):
		a["hear_wait"] = float(p["react"]) * g.rng.randf_range(0.8, 1.6)
		a["hear_t"] = g.rng.randf_range(0.7, 1.4)
		var d: Vector3 = from - c.pos
		a["hear_yaw"] = atan2(-d.x, -d.z)


# Levou um cutucao no ombro: vira pra quem cutucou, querendo ou nao.
static func poke(g, c, a: Dictionary, yaw: float) -> void:
	a["poke_t"] = 0.4
	a["hear_yaw"] = yaw
	a["hear_wait"] = 0.0
	a["hear_t"] = g.rng.randf_range(0.3, 0.8)
	a["flee_t"] = 0.0


static func think(g, c, a: Dictionary, delta: float) -> Dictionary:
	var cmd := Preso.blank()
	var p: Dictionary = a["p"]
	var rng: RandomNumberGenerator = g.rng
	a["perc"] = float(a["perc"]) - delta
	a["cover_t"] = maxf(0.0, float(a["cover_t"]) - delta)
	a["flee_t"] = maxf(0.0, float(a["flee_t"]) - delta)
	a["jump_t"] = maxf(0.0, float(a["jump_t"]) - delta)
	a["duck_t"] = maxf(0.0, float(a["duck_t"]) - delta)
	a["rest_t"] = maxf(0.0, float(a["rest_t"]) - delta)
	a["bore_t"] = maxf(0.0, float(a["bore_t"]) - delta)
	var want_yaw: float = a["yaw"]
	var want_pitch := 0.0
	var move := Vector2.ZERO

	if c.blind_t > 0.0:
		# cego: anda meio sem rumo e devagar, vira a cabeca a toa. Timido se encolhe atras do papel.
		if a["mode"] != "cego":
			a["mode"] = "cego"
			a["blind_dir"] = Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 0.7)
			a["scan"] = rng.randf_range(-1.2, 1.2)
			a["tgt"] = -1
			a["see_t"] = 0.0
			a["path"] = []
			if rng.randf() < float(p["cover"]):
				a["cover_t"] = c.blind_t + rng.randf_range(0.2, 0.8)
		move = a["blind_dir"]
		want_yaw = float(a["yaw"]) + float(a["scan"]) * delta
		cmd["cover"] = float(a["cover_t"]) > 0.0
		return _finish(c, a, cmd, move, want_yaw, 0.0, delta, 3.0)
	if a["mode"] == "cego":
		a["mode"] = "ronda"
		a["wait"] = rng.randf_range(0.1, 0.5)

	if float(a["poke_t"]) > 0.0:
		# cutucado: o corpo vira rapido pro lado de quem cutucou e nada mais importa por um instante
		a["poke_t"] = float(a["poke_t"]) - delta
		cmd["cover"] = float(a["cover_t"]) > 0.0
		return _finish(c, a, cmd, Vector2.ZERO, float(a["hear_yaw"]), 0.0, delta, 0.4)

	if float(a["perc"]) <= 0.0:
		var dtp := 0.1 + rng.randf_range(0.0, 0.04)
		a["perc"] = dtp
		_perceive(g, c, a, dtp)

	var tgt: int = a["tgt"]
	var threat: int = a["threat"]
	# --- alguem com a camera apontada pra mim e eu nao tenho como fotografar antes ---
	if threat >= 0 and threat != tgt and float(a["threat_t"]) >= float(p["react"]) and float(a["flee_t"]) <= 0.0 and float(a["cover_t"]) <= 0.0:
		var th = g.chars[threat]
		if rng.randf() < float(p["cover"]) and c.cover_m > 0.4 and not c.cover_lock:
			a["cover_t"] = rng.randf_range(0.7, 1.5)
		else:
			a["flee_t"] = rng.randf_range(0.9, 1.8)
			var away := Vector2(c.pos.x - th.pos.x, c.pos.z - th.pos.z).normalized().rotated(rng.randf_range(-0.7, 0.7))
			a["flee_dir"] = away
			if c.flat_speed() > 4.0 and rng.randf() < 0.4:
				a["duck_t"] = 0.6
		a["threat_t"] = 0.0
		a["path"] = []

	if float(a["flee_t"]) > 0.0:
		# de costas pra ameaca, andando pra longe
		var fd: Vector2 = a["flee_dir"]
		move = fd
		want_yaw = atan2(-fd.x, -fd.y)
		cmd["duck"] = float(a["duck_t"]) > 0.0
		cmd["cover"] = float(a["cover_t"]) > 0.0
		return _finish(c, a, cmd, move, want_yaw, 0.0, delta, 1.0)

	if tgt >= 0 and float(a["pounce_t"]) <= 0.0:
		# --- mirando em alguem que esta de rosto pra mim ---
		var t = g.chars[tgt]
		a["mode"] = "mira"
		a["aim_t"] = float(a["aim_t"]) - delta
		var d: float = c.pos.distance_to(t.pos)
		if float(a["aim_t"]) <= 0.0:
			a["aim_t"] = rng.randf_range(0.18, 0.4)
			var e: float = deg_to_rad(float(p["err"])) * (0.5 + d / 7.0) * (1.0 + t.flat_speed() / 8.0)
			a["aim_off"] = Vector2(rng.randfn(0.0, e), rng.randfn(0.0, e * 0.7))
		var to: Vector3 = t.face() - c.eye()
		var off: Vector2 = a["aim_off"]
		want_yaw = atan2(-to.x, -to.z) + off.x
		want_pitch = asin(clampf(to.y / maxf(to.length(), 0.01), -1.0, 1.0)) + off.y
		# anda de lado enquanto mira (alvo parado e alvo facil); paparazzo vai pra cima
		a["strafe_t"] = float(a["strafe_t"]) - delta
		if float(a["strafe_t"]) <= 0.0:
			a["strafe_t"] = rng.randf_range(0.4, 1.1)
			a["strafe"] = -1.0 if rng.randf() < 0.5 else 1.0
			if rng.randf() < 0.25:
				a["strafe"] = 0.0
		var fw := Vector2(-sin(float(a["yaw"])), -cos(float(a["yaw"])))
		var side := Vector2(fw.y, -fw.x) * float(a["strafe"])
		move = side * 0.8 + fw * (0.6 if d > 6.5 or a["kind"] == "paparazzo" else -0.15)
		var err := absf(wrapf(want_yaw - float(a["yaw"]), -PI, PI))
		if float(a["see_t"]) >= float(p["react"]) and err < 0.08 and c.cd <= 0.0 and float(a["cover_t"]) <= 0.0:
			cmd["shoot"] = true
			a["shots"] = int(a["shots"]) + 1
			a["see_t"] = 0.0
			a["tgt"] = -1
			a["path"] = []
			a["wait"] = rng.randf_range(0.0, 0.3)
			a["rest_t"] = rng.randf_range(3.0, 6.5) * float(p["rest"])
		cmd["cover"] = float(a["cover_t"]) > 0.0
		return _finish(c, a, cmd, move, want_yaw, want_pitch, delta, 1.0)

	if float(a["hear_t"]) > 0.0:
		# ouviu "psiu": depois do tempo de reacao, vira pra olhar e fica um instante parado
		a["hear_wait"] = float(a["hear_wait"]) - delta
		if float(a["hear_wait"]) <= 0.0:
			a["hear_t"] = float(a["hear_t"]) - delta
			return _finish(c, a, cmd, Vector2.ZERO, float(a["hear_yaw"]), 0.0, delta, 1.0)

	var stalk: int = a["stalk"]
	if stalk >= 0:
		# --- alguem de costas: chega perto por tras e (se for do tipo) chama ---
		var s = g.chars[stalk]
		a["stalk_t"] = float(a["stalk_t"]) - delta
		var ds: float = c.pos.distance_to(s.pos)
		var to2: Vector3 = s.face() - c.eye()
		want_yaw = atan2(-to2.x, -to2.z)
		want_pitch = asin(clampf(to2.y / maxf(to2.length(), 0.01), -1.0, 1.0))
		a["mode"] = "espreita"
		var tapper: bool = int(a["tap_roll"]) == 1 and c.tap_cd <= 0.0
		if ds > (1.3 if tapper else 4.5):
			move = Vector2(to2.x, to2.z).normalized()
		if float(a["pounce_t"]) > 0.0:
			# acabou de cutucar: fica com a camera no rosto e clica assim que ele aparece
			a["pounce_t"] = float(a["pounce_t"]) - delta
			move = Vector2.ZERO
			var fdir := Vector3(-to2.x, 0.0, -to2.z).normalized()
			var shown: bool = s.forward().dot(fdir) >= g.FACE_COS + 0.08 and not s.covering and s.blind_t <= 0.0
			a["pounce_n"] = float(a["pounce_n"]) + delta if shown else 0.0
			if float(a["pounce_n"]) >= float(p["react"]) * 0.3 and c.cd <= 0.0:
				cmd["shoot"] = true
				a["pounce_t"] = 0.0
				a["stalk"] = -1
				a["rest_t"] = rng.randf_range(3.0, 6.5) * float(p["rest"])
		elif tapper and ds < Preso.TAP_REACH - 0.3 and c.cd <= 0.3:
			cmd["tap"] = true
			a["tap_roll"] = 0
			a["pounce_t"] = 1.0
			a["pounce_n"] = 0.0
			a["stalk_t"] = maxf(float(a["stalk_t"]), 1.1)
		elif ds <= 4.5 and c.cd <= 0.15 and c.psiu_cd <= 0.0 and int(a["psiu_roll"]) == 1 and absf(wrapf(want_yaw - float(a["yaw"]), -PI, PI)) < 0.12:
			cmd["psiu"] = true
			a["psiu_roll"] = 0
			a["see_t"] = float(p["react"]) * 0.6       # ja esta com o dedo no botao
		if float(a["stalk_t"]) <= 0.0 or ds > 11.0:
			# nao deu: larga esse ai por um tempo e vai procurar outro (senao fica plantado atras dele)
			a["bore"] = stalk
			a["bore_t"] = rng.randf_range(6.0, 11.0)
			a["stalk"] = -1
			a["path"] = []
			a["wait"] = 0.0
		cmd["cover"] = float(a["cover_t"]) > 0.0
		return _finish(c, a, cmd, move, want_yaw, want_pitch, delta, 1.0)

	# --- ronda: vai ate um ponto olhando pros lados ---
	a["mode"] = "ronda"
	var path: Array = a["path"]
	var pi: int = a["pi"]
	if pi >= path.size():
		a["wait"] = float(a["wait"]) - delta
		a["idle_t"] = float(a["idle_t"]) + delta
		if float(a["wait"]) <= 0.0:
			_new_goal(g, c, a)
		# parado: varre a sala com os olhos
		a["scan_t"] = float(a["scan_t"]) - delta
		if float(a["scan_t"]) <= 0.0:
			a["scan_t"] = rng.randf_range(0.5, 1.3)
			a["scan"] = float(a["yaw"]) + rng.randf_range(-1.6, 1.6)
		want_yaw = a["scan"]
	else:
		var pt: Vector3 = path[pi]
		var flat := Vector2(pt.x - c.pos.x, pt.z - c.pos.z)
		if flat.length() < 0.55:
			a["pi"] = pi + 1
		move = flat.normalized()
		# olha pra onde anda, com espiadas pros lados (e de vez em quando pra tras)
		a["scan_t"] = float(a["scan_t"]) - delta
		if float(a["scan_t"]) <= 0.0:
			a["scan_t"] = rng.randf_range(0.7, 2.0)
			var r := rng.randf()
			a["scan"] = 0.0 if r < 0.45 else (rng.randf_range(-1.0, 1.0) if r < 0.9 else rng.randf_range(2.4, 3.8))
		want_yaw = atan2(-move.x, -move.y) + float(a["scan"])
		# preso? troca de destino e da um pulinho
		a["chk_t"] = float(a["chk_t"]) + delta
		if float(a["chk_t"]) > 1.2:
			var cp: Vector3 = a["chk_pos"]
			if cp.distance_to(c.pos) < 0.45:
				a["path"] = []
				a["wait"] = 0.0
				a["jump_t"] = 0.15
			a["chk_t"] = 0.0
			a["chk_pos"] = c.pos
		if a["kind"] == "paparazzo" and c.on_floor and c.flat_speed() > 6.0 and rng.randf() < delta * 0.25:
			a["jump_t"] = 0.1
	cmd["cover"] = float(a["cover_t"]) > 0.0
	return _finish(c, a, cmd, move, want_yaw, want_pitch, delta, 1.0)


# Gira o olhar ate o desejado com velocidade de mao (rapido quando esta longe, fino no fim).
static func _finish(c, a: Dictionary, cmd: Dictionary, move: Vector2, want_yaw: float, want_pitch: float, delta: float, slow: float) -> Dictionary:
	var p: Dictionary = a["p"]
	var dy := wrapf(want_yaw - float(a["yaw"]), -PI, PI)
	var rate := float(p["turn"]) / slow * (0.22 + minf(absf(dy) / 0.7, 1.0))
	a["yaw"] = wrapf(float(a["yaw"]) + clampf(dy, -rate * delta, rate * delta), -PI, PI)
	var dp := want_pitch - float(a["pitch"])
	a["pitch"] = float(a["pitch"]) + clampf(dp, -rate * 0.7 * delta, rate * 0.7 * delta)
	cmd["yaw"] = a["yaw"]
	cmd["pitch"] = a["pitch"]
	cmd["move"] = move.limit_length(1.0)
	cmd["jump"] = float(a["jump_t"]) > 0.0
	if float(a["duck_t"]) > 0.0:
		cmd["duck"] = true
	return cmd


# O que o robo esta vendo agora: presa (rosto virado pra ele), ameaca (camera apontada pra
# ele) e alguem de costas pra seguir.
static func _perceive(g, c, a: Dictionary, dt: float) -> void:
	var p: Dictionary = a["p"]
	var rng: RandomNumberGenerator = g.rng
	var fw := Vector3(-sin(float(a["yaw"])), 0.0, -cos(float(a["yaw"])))
	var eye: Vector3 = c.eye()
	var best := -1
	var best_s := -1.0
	var threat := -1
	var back := -1
	var back_d := 99.0
	var duo: bool = g.chars.size() <= 2
	var resting: bool = float(a["rest_t"]) > 0.0
	for o in g.chars:
		if o == c:
			continue
		var d3: Vector3 = o.pos - c.pos
		var d := Vector2(d3.x, d3.z).length()
		if d > SEE_DIST or d < 0.05:
			continue
		var dir := Vector3(d3.x, 0.0, d3.z) / d
		if fw.dot(dir) < SEE_COS:
			continue
		if not g.sala.los(eye, o.face()):
			continue
		var facing: float = o.forward().dot(-dir)        # 1 = de frente pra mim
		var can: bool = resting == false and facing >= g.FACE_COS + 0.05 and d <= minf(g.RANGE - 0.5, float(p["far"])) and not o.covering and o.blind_t <= 0.0 and (duo or o.idx != c.last_target)
		if can:
			var s := 10.0 - d + (4.0 if g.is_priority(o) else 0.0) + (2.0 if o.idx == int(a["tgt"]) else 0.0)
			if s > best_s:
				best_s = s
				best = o.idx
		elif not resting and facing < 0.2 and d < 9.0 and d < back_d and not (o.idx == int(a["bore"]) and float(a["bore_t"]) > 0.0) and not o.covering and o.blind_t <= 0.0 and (duo or o.idx != c.last_target):
			back = o.idx
			back_d = d
		# camera apontada pra mim, pronta, e o meu rosto esta a mostra pra ele
		if facing > 0.9 and d < g.RANGE and o.cd < 0.35 and o.blind_t <= 0.0 and c.forward().dot(dir) >= g.FACE_COS and not c.covering:
			threat = o.idx
	if best >= 0:
		if best == int(a["tgt"]):
			a["see_t"] = float(a["see_t"]) + dt
		else:
			a["tgt"] = best
			a["see_t"] = float(a["see_t"]) * 0.5
			a["aim_t"] = 0.0
	else:
		# perdeu o alvo de vista: a "prontidao" esfria aos poucos (se ele reaparece logo, nao recomeca do zero)
		a["see_t"] = maxf(0.0, float(a["see_t"]) - dt * 1.5)
		a["tgt"] = -1
	if threat >= 0:
		a["threat_t"] = float(a["threat_t"]) + dt if threat == int(a["threat"]) else 0.0
	else:
		a["threat_t"] = 0.0
	a["threat"] = threat
	if int(a["stalk"]) < 0 and back >= 0 and best < 0 and rng.randf() < 0.5:
		a["stalk"] = back
		a["stalk_t"] = rng.randf_range(2.5, 5.0)
		a["psiu_roll"] = 1 if rng.randf() < float(p["psiu"]) else 0
		a["tap_roll"] = 1 if rng.randf() < float(p["tap"]) else 0
		if int(a["tap_roll"]) == 1:
			a["psiu_roll"] = 0          # ou chama de longe, ou chega colado: os dois nao
	elif int(a["stalk"]) >= 0 and back != int(a["stalk"]) and best < 0:
		# perdeu de vista (ou ele virou e virou presa): desiste logo
		a["stalk_t"] = minf(float(a["stalk_t"]), 0.6)


static func _new_goal(g, c, a: Dictionary) -> void:
	var p: Dictionary = a["p"]
	var rng: RandomNumberGenerator = g.rng
	var to: Vector3 = g.sala.random_free(rng)
	if rng.randf() < float(p["hunt"]) and g.chars.size() > 1:
		# vai atras de alguem (de preferencia o prioritario), mas nao em cima: a uns metros
		var pick = g.chars[rng.randi() % g.chars.size()]
		for o in g.chars:
			if o != c and g.is_priority(o) and rng.randf() < 0.5:
				pick = o
		if pick != c:
			to = pick.pos + Vector3(rng.randf_range(-3.0, 3.0), 0.0, rng.randf_range(-3.0, 3.0))
	a["path"] = g.sala.path(c.pos, to)
	a["pi"] = 1 if a["path"].size() > 1 else 0
	a["wait"] = rng.randf_range(0.3, 1.6) * (1.8 if a["kind"] == "distraido" else 1.0)
	a["chk_t"] = 0.0
	a["chk_pos"] = c.pos
	a["idle_t"] = 0.0
