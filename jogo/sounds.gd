extends Node
# Sons de desenho animado dos bonecos, todos gerados por codigo (nenhum arquivo de audio).
# Funciona igual no host, no local e no cliente: os sons saem das mudancas de estado
# que cada maquina ja enxerga (sentado/ejetado, pernada), nao de mensagens de rede.

# ---- Numeros para brincar ----
const VOLUME_DB := -4.0        # volume geral dos bonecos
const HEAR_DIST := 70.0        # alem disso (m) nao se ouve
const FLY_SPEED := 9.0         # boneco ejetado mais rapido que isso grita; mais devagar so faz "ai"
const VOICE_STEP := 0.09       # diferenca de tom entre um boneco e outro
const RATE := 22050

var main
var bank := {}                 # nome -> AudioStreamWAV
var pool: Array[AudioStreamPlayer] = []
var next_player := 0
var was_seated := {}
var was_kick := {}
var eject_wait := {}           # jogador -> tempo ate decidir entre grito e "ai"


func setup(m) -> void:
	main = m
	for i in 10:
		var pl := AudioStreamPlayer.new()
		add_child(pl)
		pool.append(pl)
	bank["grito"] = _voice(0.95, 520.0, 760.0, 230.0, 0.55)
	bank["ai"] = _voice(0.28, 600.0, 680.0, 420.0, 0.2)
	bank["quack"] = _quack()
	bank["bonk"] = _bonk()
	bank["pop"] = _sweep(0.09, 280.0, 950.0, 0.0)
	bank["squeak"] = _sweep(0.2, 1400.0, 2700.0, 1.0)
	bank["tchau"] = _sweep(0.55, 1900.0, 380.0, 0.0)
	bank["foguete"] = _sweep(0.6, 500.0, 2600.0, 0.0)
	bank["estouro"] = _boom()
	bank["manobra"] = _sweep(0.3, 900.0, 1900.0, 0.0)


func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	return wav


# Voz boba tipo "aaAAaah": harmonicos realcados nas frequencias da vogal A, com tremido.
func _voice(dur: float, f_start: float, f_peak: float, f_end: float, wobble: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var u := float(i) / float(n)
		var f := lerpf(f_start, f_peak, u / 0.18) if u < 0.18 else lerpf(f_peak, f_end, (u - 0.18) / 0.82)
		f *= 1.0 + 0.06 * wobble * sin(u * dur * 44.0) * u * 2.0
		phase += TAU * f / float(RATE)
		var s := 0.0
		for k in range(1, 9):
			var hf := f * float(k)
			var g := exp(-pow((hf - 850.0) / 320.0, 2.0)) + 0.7 * exp(-pow((hf - 1250.0) / 380.0, 2.0)) + 0.12
			s += sin(phase * float(k)) * g / float(k)
		var env := minf(u * 25.0, 1.0) * pow(1.0 - u, 0.6)
		out[i] = s * env * 0.9
	return _wav(out)


# Pato de borracha: dois "quacks" anasalados.
func _quack() -> AudioStreamWAV:
	var n := int(0.34 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / float(RATE)
		var local := fmod(t, 0.17)
		var f := 360.0 - 120.0 * (local / 0.17)
		phase += TAU * f / float(RATE)
		var s := 0.0
		for k in range(1, 10):
			var hf := f * float(k)
			var g := exp(-pow((hf - 1100.0) / 260.0, 2.0)) + 0.8 * exp(-pow((hf - 2300.0) / 400.0, 2.0))
			s += sin(phase * float(k)) * g
		var env := sin(PI * minf(local / 0.13, 1.0))
		out[i] = s * env * 0.5 * (0.75 + 0.25 * sin(t * 300.0))
	return _wav(out)


# "Tonk" de bloco de madeira.
func _bonk() -> AudioStreamWAV:
	var n := int(0.22 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / float(RATE)
		var s := sin(TAU * 540.0 * t) * exp(-t * 30.0) + 0.5 * sin(TAU * 1460.0 * t) * exp(-t * 55.0)
		s += randf_range(-1.0, 1.0) * 0.5 * exp(-t * 400.0)
		out[i] = s * 0.8
	return _wav(out)


# Estouro de fogos: pancada grave com chiado.
func _boom() -> AudioStreamWAV:
	var n := int(0.7 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / float(RATE)
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.25)
		out[i] = (lp * 1.5 * exp(-t * 6.0) + sin(TAU * 70.0 * t) * exp(-t * 9.0) + randf_range(-1.0, 1.0) * 0.25 * exp(-t * 3.0) * absf(sin(t * 90.0))) * 0.8
	return _wav(out)


# Apito de embolo indo de uma nota a outra (shape 1 = sobe e desce, tipo brinquedo de apertar).
func _sweep(dur: float, f0: float, f1: float, shape: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var u := float(i) / float(n)
		var mix := sin(PI * u) if shape > 0.5 else u
		var f := lerpf(f0, f1, mix)
		phase += TAU * f / float(RATE)
		out[i] = (sin(phase) + 0.25 * sin(phase * 2.0)) * sin(PI * u) * 0.6
	return _wav(out)


func play(sound: String, at: Vector3, pitch: float = 1.0, gain: float = 1.0) -> void:
	if main == null or main.cam == null or not bank.has(sound):
		return
	var d: float = main.cam.global_position.distance_to(at)
	var loud := clampf(1.0 - d / HEAR_DIST, 0.0, 1.0) * gain
	if loud <= 0.02:
		return
	var pl := pool[next_player]
	next_player = (next_player + 1) % pool.size()
	pl.stream = bank[sound]
	pl.pitch_scale = pitch
	pl.volume_db = VOLUME_DB + linear_to_db(loud)
	pl.play()


func _voice_pitch(p) -> float:
	return 0.82 + VOICE_STEP * float(p.index) + randf_range(-0.04, 0.04)


func _process(delta: float) -> void:
	if main == null:
		return
	for p in main.players:
		if p.chair == null or p.gone:
			continue
		var seated: bool = p.seated
		var before: bool = was_seated.get(p, true)
		var pos: Vector3 = p.focus_position()
		if before and not seated:
			# acabou de sair da cadeira: toca o "tonk" ja e decide o grito daqui a pouco,
			# quando der pra ver se ele saiu voando ou so caiu
			play("bonk", pos, randf_range(0.9, 1.15))
			eject_wait[p] = [0.12, pos]
		elif not before and seated:
			play("pop", pos, randf_range(0.95, 1.2))
			eject_wait.erase(p)
		was_seated[p] = seated

		if eject_wait.has(p):
			var w: Array = eject_wait[p]
			w[0] -= delta
			if w[0] <= 0.0:
				var start: Vector3 = w[1]
				var speed := pos.distance_to(start) / 0.12
				eject_wait.erase(p)
				if speed > FLY_SPEED:
					play("grito", pos, _voice_pitch(p))
					play("tchau", pos, randf_range(0.9, 1.1), 0.6)
				else:
					play("ai", pos, _voice_pitch(p))

		var kicking: bool = p.kick_anim > 0.0
		if kicking and not was_kick.get(p, false):
			play("quack", pos, 0.9 + VOICE_STEP * float(p.index))
		was_kick[p] = kicking
