extends Node3D
# Sons do RECADASTRAMENTO FACIAL, todos sintetizados aqui (o jogo nao tem arquivo de som).
# play3d(): som com lugar no mundo (flash e passos dos outros, "psiu"). ui(): som so seu.
# Sem placa de som (driver "dummy") os players existem e simplesmente nao tocam.

const RATE := 22050

var bank := {}
var pool3d: Array = []
var pool_ui: Array = []
var next3d := 0
var next_ui := 0
var music: AudioStreamPlayer


func _ready() -> void:
	bank["clique"] = _clique()
	bank["carga"] = _tone_sweep(1.15, 700.0, 5200.0, 0.1, 2.2)
	bank["pronto"] = _tone_sweep(0.07, 2100.0, 2500.0, 0.3, 1.0)
	bank["ok"] = _ok()
	bank["nao"] = _buzz(0.2, 132.0)
	bank["psiu"] = _psiu()
	bank["zumbido"] = _zumbido()
	bank["passo"] = _thump(0.07, 95.0, 0.5, 0.5)
	bank["pouso"] = _thump(0.13, 70.0, 0.8, 0.6)
	bank["pulo"] = _tone_sweep(0.11, 240.0, 520.0, 0.25, 1.0)
	bank["desliza"] = _whoosh(0.55)
	bank["papel"] = _papel()
	bank["bip"] = _tone_sweep(0.1, 880.0, 880.0, 0.35, 1.0)
	bank["bip2"] = _tone_sweep(0.4, 1320.0, 1320.0, 0.35, 1.0)
	bank["carimbo"] = _thump(0.3, 55.0, 1.0, 0.9)
	bank["voce"] = _voce()
	bank["cutuca"] = _cutuca()
	for i in 16:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 6.0
		p.max_distance = 45.0
		add_child(p)
		pool3d.append(p)
	for i in 8:
		var q := AudioStreamPlayer.new()
		add_child(q)
		pool_ui.append(q)
	music = AudioStreamPlayer.new()
	music.volume_db = -19.0
	add_child(music)


func play3d(sound: String, at: Vector3, pitch: float = 1.0, db: float = 0.0) -> void:
	if not bank.has(sound):
		return
	var p: AudioStreamPlayer3D = pool3d[next3d]
	next3d = (next3d + 1) % pool3d.size()
	p.position = at
	p.stream = bank[sound]
	p.pitch_scale = pitch
	p.volume_db = db
	p.play()


func ui(sound: String, pitch: float = 1.0, db: float = 0.0) -> void:
	if not bank.has(sound):
		return
	var p: AudioStreamPlayer = pool_ui[next_ui]
	next_ui = (next_ui + 1) % pool_ui.size()
	p.stream = bank[sound]
	p.pitch_scale = pitch
	p.volume_db = db
	p.play()


# Musiquinha de sala de espera. Montada so na primeira vez que toca (custa ~0,3 s) e nunca
# em teste sem tela.
func music_on(on: bool) -> void:
	if not on:
		music.stop()
		return
	if DisplayServer.get_name() == "headless":
		return
	if music.stream == null:
		music.stream = _muzak()
	if not music.playing:
		music.play()


# ---------------------------------------------------------------- sintese

func _wav(s: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(s.size() * 2)
	for i in s.size():
		data.encode_s16(i * 2, int(clampf(s[i], -1.0, 1.0) * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = s.size()
	return wav


func _buf(dur: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(dur * RATE))
	return out


# Tom que desliza de f0 a f1. shape > 1 segura o grave e sobe no fim (carga de flash).
func _tone_sweep(dur: float, f0: float, f1: float, vol: float, shape: float) -> AudioStreamWAV:
	var out := _buf(dur)
	var n := out.size()
	var ph := 0.0
	for i in n:
		var u := float(i) / float(n)
		ph += TAU * lerpf(f0, f1, pow(u, shape)) / float(RATE)
		out[i] = sin(ph) * vol * minf(u * 40.0, 1.0) * minf((1.0 - u) * 14.0, 1.0)
	return _wav(out)


# Obturador + flash: dois estalos secos e um "pof" abafado.
func _clique() -> AudioStreamWAV:
	var out := _buf(0.3)
	var n := out.size()
	var lp := 0.0
	for i in n:
		var t := float(i) / float(RATE)
		var s := 0.0
		if t < 0.012:
			s += randf_range(-1.0, 1.0) * (1.0 - t / 0.012) * 0.8
		if t > 0.045 and t < 0.06:
			s += randf_range(-1.0, 1.0) * (1.0 - (t - 0.045) / 0.015) * 0.6
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.18)
		s += lp * exp(-t * 16.0) * 1.3
		s += sin(TAU * 3400.0 * t) * exp(-t * 30.0) * 0.12
		out[i] = s * 0.75
	return _wav(out)


# Cadastro aceito: batida de carimbo e uma campainha de guiche.
func _ok() -> AudioStreamWAV:
	var out := _buf(0.6)
	var n := out.size()
	for i in n:
		var t := float(i) / float(RATE)
		var s := sin(TAU * 62.0 * t) * exp(-t * 26.0) * 0.9
		s += randf_range(-1.0, 1.0) * exp(-t * 70.0) * 0.4
		var tb := t - 0.07
		if tb > 0.0:
			s += (sin(TAU * 1568.0 * tb) + 0.5 * sin(TAU * 2349.0 * tb) + 0.25 * sin(TAU * 3136.0 * tb)) * exp(-tb * 7.5) * 0.26
		out[i] = s
	return _wav(out)


func _buzz(dur: float, f: float) -> AudioStreamWAV:
	var out := _buf(dur)
	var n := out.size()
	for i in n:
		var t := float(i) / float(RATE)
		var u := float(i) / float(n)
		var sq := 1.0 if fmod(t * f, 1.0) < 0.5 else -1.0
		out[i] = (sq * 0.3 + sin(TAU * f * 0.5 * t) * 0.25) * minf(u * 50.0, 1.0) * minf((1.0 - u) * 20.0, 1.0)
	return _wav(out)


# "Psssiu": chiado agudo e um assobiozinho que cai.
func _psiu() -> AudioStreamWAV:
	var out := _buf(0.46)
	var n := out.size()
	var last := 0.0
	var ph := 0.0
	for i in n:
		var t := float(i) / float(RATE)
		var w := randf_range(-1.0, 1.0)
		var hi := w - last          # diferenca = so o agudo do ruido
		last = w
		var s := 0.0
		if t < 0.27:
			s += hi * 0.42 * minf(t * 60.0, 1.0) * minf((0.27 - t) * 22.0, 1.0)
		var tb := t - 0.24
		if tb > 0.0:
			var u := tb / 0.22
			ph += TAU * lerpf(2300.0, 1250.0, u) / float(RATE)
			s += sin(ph) * 0.3 * minf(tb * 80.0, 1.0) * maxf(1.0 - u, 0.0)
		out[i] = s
	return _wav(out)


# Zumbido no ouvido depois do flash.
func _zumbido() -> AudioStreamWAV:
	var out := _buf(1.5)
	var n := out.size()
	for i in n:
		var t := float(i) / float(RATE)
		var u := float(i) / float(n)
		out[i] = (sin(TAU * 3150.0 * t) + 0.4 * sin(TAU * 3190.0 * t)) * 0.16 * minf(t * 40.0, 1.0) * pow(1.0 - u, 1.6)
	return _wav(out)


func _thump(dur: float, f: float, vol: float, noise: float) -> AudioStreamWAV:
	var out := _buf(dur)
	var n := out.size()
	var lp := 0.0
	for i in n:
		var t := float(i) / float(RATE)
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.12)
		out[i] = (sin(TAU * f * t * (1.0 - t * 1.5)) * exp(-t / dur * 5.0) + lp * noise * exp(-t / dur * 9.0)) * vol
	return _wav(out)


func _whoosh(dur: float) -> AudioStreamWAV:
	var out := _buf(dur)
	var n := out.size()
	var lp := 0.0
	for i in n:
		var u := float(i) / float(n)
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.05 + 0.2 * (1.0 - u))
		out[i] = lp * 0.8 * minf(u * 18.0, 1.0) * pow(1.0 - u, 1.3)
	return _wav(out)


func _papel() -> AudioStreamWAV:
	var out := _buf(0.2)
	var n := out.size()
	var last := 0.0
	var gate := 0.0
	for i in n:
		var u := float(i) / float(n)
		if i % 90 == 0:
			gate = randf()
		var w := randf_range(-1.0, 1.0)
		out[i] = (w - last) * 0.3 * gate * sin(u * PI)
		last = w
	return _wav(out)


# Cutucao no ombro: dois toques secos ("toc toc").
func _cutuca() -> AudioStreamWAV:
	var out := _buf(0.26)
	var n := out.size()
	for i in n:
		var t := float(i) / float(RATE)
		var s := 0.0
		for t0 in [0.0, 0.12]:
			var tt: float = t - t0
			if tt >= 0.0:
				s += sin(TAU * 210.0 * tt) * exp(-tt * 55.0) * 0.8 + randf_range(-1.0, 1.0) * exp(-tt * 140.0) * 0.3
		out[i] = s
	return _wav(out)


# Voce foi fotografado: duas notas descendo (tipo "erro" de sistema antigo).
func _voce() -> AudioStreamWAV:
	var out := _buf(0.42)
	var n := out.size()
	for i in n:
		var t := float(i) / float(RATE)
		var f := 660.0 if t < 0.18 else 440.0
		var tt := t if t < 0.18 else t - 0.18
		var sq := 1.0 if fmod(t * f, 1.0) < 0.5 else -1.0
		out[i] = (sq * 0.16 + sin(TAU * f * t) * 0.2) * exp(-tt * 9.0)
	return _wav(out)


# Bossa de elevador em laco (8 compassos, ~15 s): baixo, acorde de "piano eletrico" e chimbal.
# Amostrada na metade da taxa pra montar rapido; e musica de fundo de reparticao, pode ser abafada.
func _muzak() -> AudioStreamWAV:
	var rate := 11025
	var bpm := 128.0
	var beat := 60.0 / bpm
	var bars := 8
	var n := int(float(bars) * 4.0 * beat * float(rate))
	var out := PackedFloat32Array()
	out.resize(n)
	# Dm7  G7  Cmaj7  A7  (duas vezes)
	var chords := [[146.83, 174.61, 220.0, 261.63], [196.0, 246.94, 293.66, 349.23], [130.81, 164.81, 196.0, 246.94], [110.0, 138.59, 164.81, 196.0]]
	var bossa := [0.0, 1.5, 3.0, 4.0, 5.5, 7.0]       # batida da bossa em 2 compassos (em tempos)
	for b in bars:
		var ch: Array = chords[b % 4]
		var t0 := float(b) * 4.0 * beat
		# baixo: tonica no 1, quinta no 3
		for k in 2:
			_note(out, rate, t0 + float(k) * 2.0 * beat, beat * 1.6, float(ch[0]) * (0.5 if k == 0 else 0.75), 0.3, 5.0, 1)
		for hit in bossa:
			var hb: float = hit
			if int(hb / 4.0) != b % 2:
				continue
			var th := t0 + fmod(hb, 4.0) * beat
			for f in ch:
				_note(out, rate, th, beat * 0.9, float(f) * 2.0, 0.065, 7.0, 3)
		for k in 8:
			var tn := t0 + float(k) * 0.5 * beat
			var i0 := int(tn * float(rate))
			for i in int(0.03 * float(rate)):
				if i0 + i < n:
					out[i0 + i] += randf_range(-1.0, 1.0) * 0.05 * (1.0 - float(i) / (0.03 * float(rate))) * (1.0 if k % 2 == 1 else 0.5)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(out[i], -1.0, 1.0) * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	return wav


func _note(out: PackedFloat32Array, rate: int, t0: float, dur: float, f: float, vol: float, decay: float, harm: int) -> void:
	var i0 := int(t0 * float(rate))
	var cnt := int(dur * float(rate))
	var n := out.size()
	var w := TAU * f / float(rate)
	for i in cnt:
		var j := (i0 + i) % n          # o rabo da ultima nota dobra pro comeco: o laco nao estala
		var t := float(i) / float(rate)
		var s := sin(w * float(i))
		if harm >= 3:
			s += 0.3 * sin(w * 2.0 * float(i)) + 0.12 * sin(w * 3.0 * float(i))
		out[j] += s * vol * exp(-t * decay) * minf(t * 200.0, 1.0)
