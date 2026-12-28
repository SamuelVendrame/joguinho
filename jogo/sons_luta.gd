extends Node
# Sons do Duelo (e base dos sons do Prop Hunt, ver sons_prop.gd). Tudo sintetizado em codigo,
# nenhum arquivo de audio.
#
# Este no OBSERVA o jogo de fora: a cada passo de fisica olha os dois lutadores (estado, vida,
# chao, velocidade), os objetos arremessados e a fase do torneio, e decide sozinho o que tocar.
# Ninguem chama "toca tal som" de dentro do combate. Por isso funciona igual no host, sozinho e
# no cliente de rede (onde os lutadores sao marionetes), e continua funcionando quando o codigo
# de combate muda: estado que ele nao conhece e simplesmente ignorado.
#
# Basta um add_child(preload("res://sons_luta.gd").new()) dentro da cena do duelo.

# ---- Numeros para brincar ----
const VOLUME_DB := -2.0        # volume geral de tudo que sai daqui (canal "Luta")
const MUSICA := true           # batuque baixinho durante a luta (false desliga)
const MUSICA_DB := -14.0
const CHIADO_DB := -15.0       # arrasto do deslize na velocidade maxima
const MURMURIO_DB := -21.0     # plateia cochichando ao fundo
const TETO_DB := -1.5          # o limitador do canal nao deixa passar disso (varios sons juntos nao estouram)
const UNIDADE := 7.0           # ate essa distancia (m) o som chega cheio; depois cai com a distancia
const OUVE_ATE := 70.0
const PASSO_M := 1.75          # um som de passo a cada tantos metros andados
const VOZ_BASE := 0.8          # tom da voz do primeiro personagem
const VOZ_PASSO := 0.065       # diferenca de tom de um personagem pro outro
const OOH_ESPERA := 1800       # ms entre uma reacao da plateia e outra
const R := 22050
const R2 := 11025              # sons graves ou abafados sao gerados na metade da taxa (metade do custo)
const CANAL := "Luta"

# nome -> [volume em dB, variacao aleatoria de tom, intervalo minimo em ms entre dois iguais do
# mesmo dono]. Os WAV sao todos normalizados no mesmo pico; e aqui que um fica mais alto que o outro.
const MIX := {
	"soco_vento": [-17.0, 0.09, 220],
	"soco_impacto": [-2.0, 0.1, 60],
	"parry_arma": [-19.5, 0.08, 220],
	"parry_ok": [-4.0, 0.05, 150],
	"guarda": [-2.0, 0.1, 80],
	"guarda_quebra": [-2.5, 0.05, 250],
	"deslize_inicio": [-17.0, 0.08, 250],
	"deslize_curto": [-17.5, 0.08, 200],
	"rasteira_derruba": [-2.0, 0.08, 150],
	"kiai": [-13.5, 0.03, 200],
	"vento_longo": [-16.0, 0.08, 150],
	"voadora_impacto": [-2.0, 0.07, 150],
	"passo": [-11.0, 0.12, 110],
	"pulo": [-23.0, 0.06, 150],
	"pouso": [-4.0, 0.1, 120],
	"tombo": [-4.5, 0.1, 150],
	"ai": [-15.0, 0.03, 120],
	"uff": [-12.0, 0.03, 120],
	"grito_queda": [-14.5, 0.03, 600],
	"nocaute": [-2.0, 0.04, 400],
	"pisao": [-2.0, 0.08, 150],
	"chamada": [-15.5, 0.0, 400],
	"bip": [-23.5, 0.0, 60],
	"gongo": [-2.0, 0.0, 400],
	"buzina": [-11.0, 0.02, 400],
	"alarme": [-20.5, 0.0, 800],
	"caneca": [-11.0, 0.08, 60],
	"toc": [-8.5, 0.1, 60],
	"teclado": [-4.0, 0.08, 60],
	"plateia_ooh": [-9.0, 0.06, 500],
	"plateia_viva": [-14.5, 0.04, 500],
	"carimbo": [-2.0, 0.0, 400],
	"fanfarra": [-14.0, 0.0, 800],
	"tique": [-10.0, 0.0, 60],
}

# Banco de sons: gerado uma vez por execucao do jogo e reaproveitado se a cena for aberta de novo.
static var banco: Dictionary = {}
static var gerou_ms: int = -1
static var gerou_bytes: int = 0
static var rz: PackedFloat32Array = PackedFloat32Array()     # ruido branco pronto (nao sorteia por amostra)

var jogo = null
var na_cara: Array[AudioStreamPlayer] = []      # sons meus (primeira pessoa) e avisos do jogo: sem distancia
var no_mundo: Array[AudioStreamPlayer3D] = []   # sons com lugar na ilha
var prox_cara := 0
var prox_mundo := 0
var chiado: Array[AudioStreamPlayer] = []       # arrasto do deslize, um por lutador
var chiado_v: Array[float] = [0.0, 0.0]
var chiado_seg: Array[float] = [0.0, 0.0]
var chiado_alvo: Array[float] = [0.0, 0.0]
var musica: AudioStreamPlayer
var murmurio: AudioStreamPlayer
var ultimo := {}               # "nome+dono" -> ms em que tocou por ultimo
var fila: Array = []           # sons marcados pra daqui a pouco: [tempo que falta, nome, tom]
var olhos: Array = []          # o que eu vi de cada lutador no passo anterior
var fase := -1
var bip_n := 0
var avisou_ilha := false
var caidos := {}               # objetos arremessados que ja fizeram barulho ao cair
var obj_t := 9.0               # tempo desde o ultimo objeto que caiu, e onde
var obj_pos := Vector3.ZERO
var ooh_ms := 0
# depuracao (os testes ligam): cada som disparado vira [nome, dono, tempo da luta, tocou na cara?]
var debug := false
var registro: Array = []
var contagem := {}
var barrados := {}           # quantas vezes a trava contra rajada segurou cada som


# O que eu lembro de um lutador de um passo pro outro.
class Olho:
	var id := 0
	var est := ""
	var ant := ""
	var hp := 0.0
	var chao := true
	var y := 0.0
	var ar_t := 0.0
	var topo := 0.0
	var andou := 0.0
	var pe := false
	var bt := 9.0
	var gq := 9.0
	var parry_cd := 0.0
	var gritou := false
	var morto := false


func _ready() -> void:
	jogo = get_parent()
	name = "Sons"
	gerar()
	_canal()
	for i in 6:
		var pl := AudioStreamPlayer.new()
		pl.bus = CANAL
		add_child(pl)
		na_cara.append(pl)
	for i in 10:
		var p3 := AudioStreamPlayer3D.new()
		p3.bus = CANAL
		p3.unit_size = UNIDADE
		p3.max_db = 0.0
		p3.max_distance = OUVE_ATE
		p3.attenuation_filter_cutoff_hz = 20500.0     # sem abafar com a distancia: golpe tem que ser seco
		add_child(p3)
		no_mundo.append(p3)
	for i in 2:
		var c := AudioStreamPlayer.new()
		c.bus = CANAL
		c.stream = banco["deslize_loop"]
		add_child(c)
		chiado.append(c)
		olhos.append(Olho.new())
	musica = AudioStreamPlayer.new()
	musica.bus = CANAL
	musica.stream = banco["batuque"]
	musica.volume_db = MUSICA_DB
	add_child(musica)
	murmurio = AudioStreamPlayer.new()
	murmurio.bus = CANAL
	murmurio.stream = banco["murmurio"]
	murmurio.volume_db = MURMURIO_DB
	add_child(murmurio)


# Saindo da cena (ou do jogo): cala tudo, senao sobra som tocando sem dono.
func _exit_tree() -> void:
	for c in get_children():
		if c is AudioStreamPlayer or c is AudioStreamPlayer3D:
			c.stop()


# Canal proprio com limitador: o volume geral fica num lugar so e varios sons juntos nao clipam.
func _canal() -> void:
	var i := AudioServer.get_bus_index(CANAL)
	if i < 0:
		AudioServer.add_bus()
		i = AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, CANAL)
		AudioServer.set_bus_send(i, "Master")
		var lim := AudioEffectHardLimiter.new()
		lim.ceiling_db = TETO_DB
		lim.pre_gain_db = 0.0
		lim.release = 0.08
		AudioServer.add_bus_effect(i, lim)
	AudioServer.set_bus_volume_db(i, VOLUME_DB)


# ---------------------------------------------------------------- tocar

# dono = o boneco que fez o som (null = aviso do jogo). Se o dono sou eu em primeira pessoa (ou
# nao tem dono), toca "na cara"; senao toca no lugar dele, com distancia e lado.
func tocar(nome: String, quem: int, dono, pos: Vector3, tom: float = 1.0, db: float = 0.0) -> void:
	if not banco.has(nome):
		return
	var m: Array = MIX.get(nome, [-8.0, 0.0, 60])
	# trava contra rajada: o mesmo som do mesmo dono nao repete colado (tempo de relogio, entao
	# os testes acelerados tambem nao viram metralhadora)
	var agora := Time.get_ticks_msec()
	var chave := nome if quem < 0 else nome + str(quem)
	if agora - int(ultimo.get(chave, -100000)) < int(m[2]):
		if debug:
			barrados[nome] = int(barrados.get(nome, 0)) + 1
		return
	ultimo[chave] = agora
	contagem[nome] = int(contagem.get(nome, 0)) + 1
	var var_tom: float = m[1]
	var p := tom * (1.0 + randf_range(-var_tom, var_tom))
	var vol: float = float(m[0]) + db
	var cheio: bool = dono == null or dono == _eu()
	if debug:
		registro.append([nome, quem, _relogio(), cheio])
	if cheio:
		var pl := na_cara[prox_cara]
		prox_cara = (prox_cara + 1) % na_cara.size()
		pl.stream = banco[nome]
		pl.pitch_scale = p
		pl.volume_db = vol
		pl.play()
	else:
		var p3 := no_mundo[prox_mundo]
		prox_mundo = (prox_mundo + 1) % no_mundo.size()
		p3.position = pos
		p3.stream = banco[nome]
		p3.pitch_scale = p
		p3.volume_db = vol
		p3.play()


func depois(t: float, nome: String, tom: float = 1.0) -> void:
	fila.append([t, nome, tom])


# Quem sou eu quando estou lutando em primeira pessoa (os meus sons nao atenuam).
func _eu():
	if jogo == null or not jogo.get("fp_on"):
		return null
	return jogo.fa if jogo.human_i == jogo.ia else jogo.fb


func _relogio() -> float:
	var t = jogo.get("fight_t")
	return float(t) if t != null else 0.0


# Quanto do volume chega na camera (pros sons continuos, que nao usam o tocador 3D).
func _perto(dono, pos: Vector3) -> float:
	if dono != null and dono == _eu():
		return 1.0
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return 1.0
	return clampf(UNIDADE / maxf(cam.global_position.distance_to(pos), 0.01), 0.0, 1.0)


func _voz_de(i: int) -> float:
	return VOZ_BASE + VOZ_PASSO * float(maxi(i, 0) % 8)


func _ooh(db: float = 0.0) -> void:
	var agora := Time.get_ticks_msec()
	if agora - ooh_ms < OOH_ESPERA:
		return
	ooh_ms = agora
	tocar("plateia_ooh", -1, null, Vector3.ZERO, 1.0, db)


# ---------------------------------------------------------------- observar

func _physics_process(delta: float) -> void:
	if jogo == null:
		return
	if fila.size() > 0:
		var i := 0
		while i < fila.size():
			var it: Array = fila[i]
			it[0] = float(it[0]) - delta
			if float(it[0]) <= 0.0:
				tocar(str(it[1]), -1, null, Vector3.ZERO, float(it[2]))
				fila.remove_at(i)
			else:
				i += 1
	_observa(delta)


func _observa(delta: float) -> void:
	_olha_torneio(delta)
	_olha_lutador(0, jogo.fa, jogo.ia, delta)
	_olha_lutador(1, jogo.fb, jogo.ib, delta)


func _olha_torneio(delta: float) -> void:
	var f: int = jogo.state
	if f != fase:
		fase = f
		if f == jogo.INTRO:
			tocar("chamada", -1, null, Vector3.ZERO)
			bip_n = 0
			avisou_ilha = false
			caidos.clear()
			if not murmurio.playing:
				murmurio.play()
		elif f == jogo.FIGHT:
			tocar("gongo", -1, null, Vector3.ZERO)
			if MUSICA:
				musica.pitch_scale = 1.0
				musica.play()
		elif f == jogo.RESULT:
			musica.stop()
			tocar("buzina", -1, null, Vector3.ZERO)
			depois(0.25, "plateia_viva")
		elif f == jogo.CHAMP:
			musica.stop()
			murmurio.stop()
			tocar("carimbo", -1, null, Vector3.ZERO)
			depois(0.4, "fanfarra")
			depois(0.5, "plateia_viva")
		else:
			musica.stop()
			murmurio.stop()
			fila.clear()
	if f == jogo.INTRO:
		# contagem: dois bips antes do gongo
		var t: float = jogo.state_t
		if (bip_n == 0 and t >= 1.0) or (bip_n == 1 and t >= 1.5):
			bip_n += 1
			tocar("bip", -1, null, Vector3.ZERO)
	elif f == jogo.FIGHT:
		var r = jogo.get("radius")
		if r != null:
			var cheio: float = jogo.ISLAND_R
			if not avisou_ilha and float(r) < cheio - 0.03:
				avisou_ilha = true
				tocar("alarme", -1, null, Vector3.ZERO)
			# a ilha encolhendo aperta o batuque
			if musica.playing:
				musica.pitch_scale = 1.0 + 0.14 * clampf((cheio - float(r)) / maxf(cheio - float(jogo.MIN_R), 0.1), 0.0, 1.0)
	# objetos que a plateia joga: barulho quando batem no chao
	obj_t += delta
	var lista = jogo.get("thrown")
	if lista != null:
		for t in lista:
			if float(t["t"]) < float(t["dur"]):
				continue
			var node = t["node"]
			if not is_instance_valid(node):
				continue
			var nid: int = node.get_instance_id()
			if caidos.has(nid):
				continue
			caidos[nid] = true
			var at: Vector3 = t["to"]
			obj_t = 0.0
			obj_pos = at
			var mesh = node.mesh
			if mesh is BoxMesh:
				tocar("teclado" if mesh.size.x > 0.6 else "toc", -1, node, at, 1.0 if mesh.size.x > 0.6 else 1.25)
			elif mesh is CylinderMesh and mesh.top_radius < 0.1:
				tocar("toc", -1, node, at, 0.75)       # cone de plastico: oco e grave
			else:
				tocar("caneca", -1, node, at)


func _olha_lutador(k: int, f, idx: int, delta: float) -> void:
	var o: Olho = olhos[k]
	if f == null or not is_instance_valid(f):
		o.id = 0
		_chia(k, null, Vector3.ZERO, 0.0, 1.0, delta)
		return
	var est: String = f.state
	var hp: float = f.hp
	var marionete: bool = f.puppet
	var chao: bool = f.net_floor if marionete else f.is_on_floor()
	var vel: float = f.net_speed if marionete else Vector2(f.velocity.x, f.velocity.z).length()
	var pos: Vector3 = f.global_position + Vector3.UP
	var bt_v = f.get("blocked_t")
	var bt: float = float(bt_v) if bt_v != null else 9.0
	var gq_v = f.get("guard_broken_t")
	var gq: float = float(gq_v) if gq_v != null else 9.0
	if o.id != f.get_instance_id():
		# lutador novo: so anota como ele esta, sem tocar nada
		o.id = f.get_instance_id()
		o.est = est
		o.ant = est
		o.hp = hp
		o.chao = chao
		o.y = pos.y
		o.ar_t = 0.0
		o.topo = pos.y
		o.andou = 0.0
		o.bt = bt
		o.gq = gq
		o.parry_cd = 0.0
		o.gritou = false
		o.morto = f.dead
		return
	var foe = f.foe
	var tem_foe: bool = foe != null and is_instance_valid(foe)
	var foe_est: String = foe.state if tem_foe else ""
	var voz := _voz_de(idx)
	o.parry_cd = maxf(0.0, o.parry_cd - delta)
	var mudou := est != o.est
	var apanhou := hp < o.hp - 0.4

	# --- apanhou: o impacto depende de quem bateu ---
	if apanhou:
		var forte := false
		if obj_t < 0.25 and Vector2(obj_pos.x - pos.x, obj_pos.z - pos.z).length() < 1.6:
			pass      # foi objeto da plateia: o barulho do objeto ja tocou
		elif foe_est == "voadora" or (foe_est == "pouso" and float(foe.st) < 0.2):
			tocar("voadora_impacto", k, f, pos)
			forte = true
		elif foe_est == "pisao":
			tocar("pisao", k, f, pos)
		elif foe_est == "rasteira" or (mudou and est == "caido"):
			tocar("rasteira_derruba", k, f, pos)
		else:
			tocar("soco_impacto", k, f, pos)
		if hp <= 0.0:
			tocar("nocaute", k, f, pos)
			tocar("uff", k, f, pos, voz * 0.85)
			_ooh(2.0)
		else:
			tocar("uff" if forte or randf() < 0.35 else "ai", k, f, pos, voz)
			if forte:
				_ooh()

	# --- aparou / segurou na guarda ---
	if bt < o.bt - 0.05 and bt < 0.2 and o.parry_cd <= 0.0:
		o.parry_cd = 0.3
		# aparada perfeita: quem bateu ficou tonto ou caiu, ou a minha guarda ja abriu.
		# Senao foi pancada segurada na guarda (parry segurado): som abafado.
		var perfeito := est != "parry"
		if tem_foe and (foe_est == "atordoado" or foe_est == "caido") and float(foe.st) < 0.25:
			perfeito = true
		if perfeito:
			tocar("parry_ok", k, f, pos)
			_ooh(-3.0)
		else:
			tocar("guarda", k, f, pos)
	if gq < o.gq - 0.05 and gq < 0.2:
		tocar("guarda_quebra", k, f, pos)
		_ooh()

	# --- mudou de estado ---
	if mudou:
		match est:
			"soco":
				tocar("soco_vento", k, f, pos)
			"parry":
				tocar("parry_arma", k, f, pos)
			"rasteira":
				tocar("deslize_inicio", k, f, pos)
			"voadora":
				tocar("kiai", k, f, pos, voz)
				tocar("vento_longo", k, f, pos)
			"pouso":
				tocar("pouso", k, f, pos)
			"pisao":
				tocar("soco_vento", k, f, pos, 0.72)
			"caido":
				if not apanhou:
					tocar("tombo", k, f, pos)
			"atordoado":
				# ficou tonto sem perder vida depois de atacar: foi aparado. Reserva pro caso de
				# o blocked_t do defensor nao ter sido zerado (ex.: retrato de rede).
				if not apanhou and (o.est == "soco" or o.est == "voadora" or o.est == "pisao") and tem_foe:
					var od: Olho = olhos[1 - k]
					if od.parry_cd <= 0.0 and (foe_est == "parry" or od.est == "parry" or od.ant == "parry"):
						od.parry_cd = 0.3
						tocar("parry_ok", 1 - k, foe, foe.global_position + Vector3.UP)
						_ooh(-3.0)

	# --- pulo, pouso, passos ---
	if o.chao and not chao:
		o.ar_t = 0.0
		o.topo = pos.y
		if est == "livre" and not apanhou and pos.y > o.y + 0.005 and (o.est == "livre" or o.est == "rasteira" or o.est == "levanta"):
			tocar("pulo", k, f, pos, 0.9 + 0.5 * (voz - VOZ_BASE))
	elif not chao:
		o.ar_t += delta
		o.topo = maxf(o.topo, pos.y)
	elif not o.chao:
		# so conta como queda se caiu de alguma altura (na chamada o boneco fica "no ar" parado
		# a 5 cm do chao e nao pode fazer barulho quando a luta comeca)
		# Os limites tem folga de proposito: no cliente a altura chega suavizada pela rede, e o
		# tranco de um soco (uns 13 cm) nao pode virar som num lado e nao no outro.
		var queda := o.topo - pos.y
		if est == "caido" or est == "ko":
			if queda > 0.07:
				tocar("tombo", k, f, pos)      # corpo batendo no chao
		elif est != "pouso" and est != "atordoado" and queda > 0.5:
			tocar("pouso", k, f, pos, 1.0, clampf((queda - 1.3) * 4.0, -5.0, 2.0))
	if chao and est == "livre" and vel > 1.2:
		o.andou += vel * delta
		if o.andou >= PASSO_M:
			o.andou = 0.0
			o.pe = not o.pe
			tocar("passo", k, f, pos, 1.08 if o.pe else 0.94)
	elif est != "livre":
		o.andou = PASSO_M * 0.6      # o primeiro passo depois de um golpe vem logo

	# --- arrasto do deslize: acompanha a velocidade e some suave ---
	var alvo := 0.0
	if est == "rasteira" and chao:
		alvo = clampf((vel - 2.0) / 7.0, 0.0, 1.0)
	_chia(k, f, pos, alvo, 0.82 + 0.4 * clampf(vel / 12.0, 0.0, 1.0), delta)

	# --- caiu da ilha: grito que vai sumindo ---
	if not o.gritou and not chao and pos.y < 0.2 and hp > 0.0 and pos.y < o.y:
		o.gritou = true
		tocar("grito_queda", k, f, pos, voz)
		_ooh()

	if est != o.est:
		o.ant = o.est
	o.est = est
	o.hp = hp
	o.chao = chao
	o.y = pos.y
	o.bt = bt
	o.gq = gq
	o.morto = f.dead


# Chiado continuo de um lutador deslizando. alvo 0 = some (uns 0,15 s) e desliga o tocador.
func _chia(k: int, dono, pos: Vector3, alvo: float, tom: float, delta: float) -> void:
	var v: float = chiado_v[k]
	if alvo <= 0.0 and v <= 0.0:
		return
	# Segura um instante antes de comecar a sumir: no cliente o estado pode piscar por um
	# retrato de rede atrasado, e sem isso o chiado desligava e religava no meio do deslize.
	if alvo > 0.0:
		chiado_seg[k] = 0.07
		chiado_alvo[k] = alvo
	elif chiado_seg[k] > 0.0:
		chiado_seg[k] -= delta
		alvo = chiado_alvo[k]
	var passo := delta * (12.0 if alvo > v else 6.5)
	v = move_toward(v, alvo, passo)
	chiado_v[k] = v
	var pl := chiado[k]
	if v <= 0.004:
		chiado_v[k] = 0.0
		if pl.playing:
			pl.stop()
			if debug:
				registro.append(["deslize_loop_fim", k, _relogio()])
		return
	if not pl.playing:
		pl.play(randf() * 0.5)
		contagem["deslize_loop"] = int(contagem.get("deslize_loop", 0)) + 1
		if debug:
			registro.append(["deslize_loop", k, _relogio()])
	pl.pitch_scale = tom
	pl.volume_db = CHIADO_DB + linear_to_db(maxf(v * _perto(dono, pos), 0.001))


# ================================================================ sintese

# Gera o banco inteiro (uma vez). Estatico: o script que exporta os WAV chama sem montar a cena.
static func gerar() -> void:
	if not banco.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	# ruido sempre igual: o som que o dono ouviu no WAV exportado e o mesmo do jogo
	var rng := RandomNumberGenerator.new()
	rng.seed = 5190519
	rz.resize(65536)
	for i in 65536:
		rz[i] = rng.randf() * 2.0 - 1.0

	# --- soco ---
	# o vento do soco cresce enquanto o braco arma e estoura junto com o golpe (0,2 s; PUNCH_WINDUP e 0,22)
	_guarda("soco_vento", _vento(0.3, 450.0, 2300.0, 900.0, 0.55, 0.68, 11), R)
	_guarda("soco_impacto", _pancada(0.17, 215.0, 92.0, 38.0, 30.0, 1.35, 62.0, 0.6, 1.2, 101), R)
	# --- parry / guarda ---
	_guarda("parry_arma", _vento(0.09, 900.0, 2600.0, 1800.0, 0.8, 0.4, 301), R)
	_guarda("parry_ok", _metal(0.5, 830.0, [1.0, 1.007, 2.76, 5.4, 8.93], [10.0, 9.0, 15.0, 24.0, 38.0], [0.8, 0.55, 0.75, 0.5, 0.3], 1.3, 401, R), R)
	_guarda("guarda", _pancada(0.15, 230.0, 135.0, 50.0, 42.0, 0.55, 75.0, 0.16, 0.3, 501), R)
	_guarda("guarda_quebra", _quebra(), R)
	# --- deslize ---
	_guarda("deslize_inicio", _vento(0.22, 2600.0, 1500.0, 800.0, 0.7, 0.18, 601), R)
	_guarda("deslize_curto", _vento(0.6, 2200.0, 1700.0, 900.0, 0.9, 0.12, 651), R)
	_guarda("deslize_loop", _arrasto(), R, true)
	var der := _vento(0.11, 1400.0, 2800.0, 1500.0, 0.9, 0.15, 701)
	der.resize(int(0.36 * R))
	_soma(der, _pancada(0.28, 120.0, 52.0, 30.0, 17.0, 0.5, 30.0, 0.14, 0.2, 711), int(0.06 * R), 1.6)
	_guarda("rasteira_derruba", der, R)
	# --- voadora ---
	_guarda("kiai", _voz(0.27, 430.0, 640.0, 560.0, 320.0, 850.0, 2300.0, 1250.0, 0.3, 0.0, 0.1, 0.5), R)
	_guarda("vento_longo", _vento(0.42, 350.0, 1700.0, 500.0, 0.5, 0.55, 801), R)
	_guarda("voadora_impacto", _pancada(0.34, 140.0, 46.0, 22.0, 13.0, 1.15, 34.0, 0.45, 1.6, 901), R)
	# --- andar ---
	_guarda("passo", _pancada(0.075, 150.0, 85.0, 60.0, 75.0, 0.6, 110.0, 0.3, 0.15, 1001), R)
	_guarda("pulo", _apito_curto(0.13, 230.0, 540.0), R)
	_guarda("pouso", _pancada(0.16, 115.0, 55.0, 40.0, 30.0, 0.6, 55.0, 0.2, 0.3, 1101), R)
	_guarda("tombo", _pancada(0.27, 100.0, 46.0, 26.0, 19.0, 0.7, 30.0, 0.12, 0.25, 1201), R)
	# --- vozes ---
	_guarda("ai", _voz(0.26, 600.0, 690.0, 420.0, 850.0, 850.0, 1250.0, 1250.0, 1.0, 0.2, 0.05, 0.6), R)
	_guarda("uff", _voz(0.3, 250.0, 300.0, 165.0, 470.0, 400.0, 900.0, 760.0, 1.0, 0.15, 0.25, 0.8), R)
	_guarda("grito_queda", _voz(1.4, 660.0, 780.0, 300.0, 850.0, 800.0, 1250.0, 1150.0, 1.0, 0.7, 0.05, 1.5), R)
	# --- fim de luta ---
	_guarda("nocaute", _pancada(0.62, 92.0, 33.0, 12.0, 6.5, 0.9, 17.0, 0.3, 1.6, 1301), R)
	var pis := _pancada(0.26, 98.0, 40.0, 24.0, 16.0, 0.7, 40.0, 0.25, 0.8, 1401)
	_soma(pis, _apito_curto(0.09, 1250.0, 2150.0), int(0.035 * R), 0.22)      # guincho de brinquedo
	_guarda("pisao", pis, R)
	# --- avisos do jogo ---
	_guarda("chamada", _notas([[0.0, 0.5, 659.25], [0.32, 0.62, 523.25]], 5.5, 0.35, 0.15, 0.0, R2), R2)
	_guarda("bip", _notas([[0.0, 0.09, 990.0]], 2.0, 0.0, 0.3, 0.0, R), R)
	_guarda("gongo", _metal(1.5, 92.0, [1.0, 1.52, 2.27, 2.95, 4.1, 5.63, 11.2, 16.7], [1.7, 2.1, 2.7, 3.3, 4.6, 6.0, 10.0, 14.0], [1.0, 0.8, 0.7, 0.55, 0.5, 0.4, 0.3, 0.2], 0.5, 1501, R2), R2)
	_guarda("buzina", _buzina(), R)
	_guarda("alarme", _notas([[0.0, 0.13, 880.0], [0.14, 0.13, 660.0], [0.28, 0.13, 880.0], [0.42, 0.13, 660.0], [0.56, 0.13, 880.0], [0.7, 0.13, 660.0]], 1.5, 0.0, 0.3, 0.0, R2), R2)
	_guarda("tique", _metal(0.04, 2400.0, [1.0, 1.7], [110.0, 160.0], [0.6, 0.3], 1.0, 1601, R), R)
	# --- objetos da plateia ---
	_guarda("caneca", _metal(0.2, 2150.0, [1.0, 1.58, 2.41, 3.3], [36.0, 44.0, 60.0, 80.0], [1.0, 0.6, 0.4, 0.25], 0.6, 1701, R), R)
	_guarda("toc", _metal(0.14, 520.0, [1.0, 2.7], [32.0, 58.0], [1.0, 0.5], 0.5, 1801, R), R)
	_guarda("teclado", _teclado(), R)
	# --- plateia ---
	_guarda("plateia_ooh", _coro(), R2)
	_guarda("plateia_viva", _palmas(), R2)
	_guarda("murmurio", _cochicho(), R2, true)
	# --- final ---
	_guarda("carimbo", _carimbo(), R)
	_guarda("fanfarra", _fanfarra(), R)
	_guarda("batuque", _batuque(), R2, true)
	gerou_ms = int((Time.get_ticks_usec() - t0) / 1000)


# Normaliza no mesmo pico, tira o clique do comeco e do fim e guarda como WAV de 16 bits.
static func _guarda(nome: String, o: PackedFloat32Array, rate: int, laco: bool = false) -> void:
	var n := o.size()
	var como_lista := Array(o)
	var pico: float = maxf(float(como_lista.max()), -float(como_lista.min()))
	var g := 0.89 / maxf(pico, 0.0001) * 32767.0
	var data := PackedByteArray()
	data.resize(n * 2)
	var sobe := 0 if laco else 6      # so o bastante pra nao comecar num degrau: o estalo do golpe fica
	var desce := 0 if laco else int(0.006 * rate)
	for i in n:
		var s := o[i] * g
		if i < sobe:
			s *= float(i) / float(sobe)
		elif i >= n - desce:
			s *= float(n - 1 - i) / float(desce)
		data.encode_s16(i * 2, int(s))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	if laco:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = n
	banco[nome] = wav
	gerou_bytes += n * 2


static func _soma(dst: PackedFloat32Array, src: PackedFloat32Array, em: int, g: float) -> void:
	var n := mini(src.size(), dst.size() - em)
	for i in n:
		dst[em + i] += src[i] * g


# Emenda de laco: os ultimos `xf` amostras (alem de n) entram por baixo do comeco.
static func _emenda(o: PackedFloat32Array, n: int, xf: int) -> PackedFloat32Array:
	for i in xf:
		var u := float(i) / float(xf)
		o[i] = o[i] * u + o[n + i] * (1.0 - u)
	o.resize(n)
	return o


# "Whoosh": ruido num filtro passa-faixa cujo centro vai de fa a fb (no pico) e depois a fc.
static func _vento(dur: float, fa: float, fb: float, fc: float, q: float, pico: float, sem: int) -> PackedFloat32Array:
	var n := int(dur * R)
	var o := PackedFloat32Array()
	o.resize(n)
	var low := 0.0
	var band := 0.0
	var k := TAU / float(R)
	for i in n:
		var u := float(i) / float(n)
		var fr := 0.0
		var env := 0.0
		if u < pico:
			var a := u / pico
			fr = fa + (fb - fa) * a
			env = a * a
		else:
			var b := (u - pico) / (1.0 - pico)
			fr = fb + (fc - fb) * b
			env = (1.0 - b) * (1.0 - b)
		var f := fr * k
		low += f * band
		var high := rz[(i + sem) & 65535] - low - q * band
		band += f * high
		o[i] = band * env
	return o


# Pancada: corpo grave que desce de f0 a f1 + ruido filtrado curto + estalo de 2 ms no comeco.
# lp_k = quanto do agudo do ruido passa (0,1 abafado ... 0,6 estalado).
static func _pancada(dur: float, f0: float, f1: float, queda_tom: float, decai: float, ruido: float, decai_r: float, lp_k: float, clique: float, sem: int) -> PackedFloat32Array:
	var n := int(dur * R)
	var o := PackedFloat32Array()
	o.resize(n)
	var ph := 0.0
	var e := 1.0
	var de := exp(-decai / float(R))
	var er := ruido * sqrt((2.0 - lp_k) / lp_k)      # compensa o volume que o filtro tira
	var der := exp(-decai_r / float(R))
	var ef := f0 - f1
	var def := exp(-queda_tom / float(R))
	var lp := 0.0
	var lp2 := 0.0
	var nclq := int(0.002 * R)
	var k := TAU / float(R)
	for i in n:
		ph += (f1 + ef) * k
		ef *= def
		var x := rz[(i + sem) & 65535]
		lp += (x - lp) * lp_k
		lp2 += (lp - lp2) * 0.03
		var s := sin(ph) * e + (lp - lp2) * er
		if i < nclq:
			s += x * clique * (1.0 - float(i) / float(nclq))
		e *= de
		er *= der
		o[i] = s
	return o


# Coisa que tine: parciais desafinados (multiplos de `base`), cada um morrendo no seu tempo,
# mais um estalo de ruido agudo no comeco (`tapa`).
static func _metal(dur: float, base: float, mult: Array, decais: Array, ganhos: Array, tapa: float, sem: int, rate: int) -> PackedFloat32Array:
	var n := int(dur * rate)
	var o := PackedFloat32Array()
	o.resize(n)
	var np := mult.size()
	var inc := PackedFloat32Array()
	var env := PackedFloat32Array()
	var den := PackedFloat32Array()
	for j in np:
		inc.append(TAU * base * float(mult[j]) / float(rate))
		env.append(float(ganhos[j]))
		den.append(exp(-float(decais[j]) / float(rate)))
	var et := tapa
	var det := exp(-140.0 / float(rate))
	var lp := 0.0
	for i in n:
		var s := 0.0
		for j in np:
			s += sin(inc[j] * float(i)) * env[j]
			env[j] *= den[j]
		if et > 0.002:
			var x := rz[(i + sem) & 65535]
			lp += (x - lp) * 0.35
			s += (x - lp) * et
			et *= det
		o[i] = s
	return o


# Voz boba: dente de serra (as cordas) passando por dois ressonadores (a boca). O tom vai de f0
# ao pico (nos primeiros 18%) e cai ate f1; as duas ressonancias vao de (a1, a2) a (b1, b2) ate
# `vira` do tempo — e isso que muda a vogal ("i" pra "a" no "iá!").
static func _voz(dur: float, f0: float, fp: float, f1: float, a1: float, b1: float, a2: float, b2: float, vira: float, tremor: float, sopro: float, queda: float) -> PackedFloat32Array:
	var n := int(dur * R)
	var o := PackedFloat32Array()
	o.resize(n)
	var ph := 0.0
	var l1 := 0.0
	var d1 := 0.0
	var l2 := 0.0
	var d2 := 0.0
	var k := TAU / float(R)
	for i in n:
		var u := float(i) / float(n)
		var f := (f0 + (fp - f0) * (u / 0.18)) if u < 0.18 else (fp + (f1 - fp) * ((u - 0.18) / 0.82))
		if tremor > 0.0:
			f *= 1.0 + 0.1 * tremor * sin(u * dur * 44.0) * u
		ph += f / float(R)
		if ph >= 1.0:
			ph -= 1.0
		var src := ph * 2.0 - 1.0 + sopro * rz[i & 65535]
		var v := minf(u / vira, 1.0)
		var g1 := (a1 + (b1 - a1) * v) * k
		l1 += g1 * d1
		d1 += g1 * (src - l1 - 0.16 * d1)
		var g2 := (a2 + (b2 - a2) * v) * k
		l2 += g2 * d2
		d2 += g2 * (src - l2 - 0.13 * d2)
		var env := minf(u * 25.0, 1.0) * pow(1.0 - u, queda)
		o[i] = (d1 + 0.7 * d2 + 0.1 * src) * env
	return o


# Apito de embolo curto (pulo, guincho do pisao).
static func _apito_curto(dur: float, f0: float, f1: float) -> PackedFloat32Array:
	var n := int(dur * R)
	var o := PackedFloat32Array()
	o.resize(n)
	var ph := 0.0
	for i in n:
		var u := float(i) / float(n)
		ph += TAU * (f0 + (f1 - f0) * u) / float(R)
		o[i] = (sin(ph) + 0.25 * sin(ph * 2.0)) * sin(PI * u)
	return o


# Notas limpas de alto-falante (chamada, bip, alarme): [comeco, duracao, frequencia].
# decai = quanto a nota morre (sino) ; h2/h3 = harmonicos.
static func _notas(lista: Array, decai: float, h2: float, h3: float, _vib: float, rate: int) -> PackedFloat32Array:
	var fim := 0.0
	for nt in lista:
		fim = maxf(fim, float(nt[0]) + float(nt[1]))
	var o := PackedFloat32Array()
	o.resize(int(fim * rate))
	for nt in lista:
		var i0 := int(float(nt[0]) * rate)
		var nn := int(float(nt[1]) * rate)
		var w := TAU * float(nt[2]) / float(rate)
		var e := 1.0
		var de := exp(-decai / float(rate))
		var borda := int(0.006 * rate)
		for j in nn:
			var a := w * float(j)
			var s := (sin(a) + h2 * sin(a * 2.0) + h3 * sin(a * 3.0)) * e
			if j < borda:
				s *= float(j) / float(borda)
			elif j > nn - borda:
				s *= float(nn - j) / float(borda)
			e *= de
			o[i0 + j] += s
	return o


# Guarda quebrando: estalo seco, um "pióóu" descendo e o baque.
static func _quebra() -> PackedFloat32Array:
	var n := int(0.5 * R)
	var o := PackedFloat32Array()
	o.resize(n)
	var ph := 0.0
	var ph2 := 0.0
	var er := 1.4
	var der := exp(-28.0 / float(R))
	var lp := 0.0
	for i in n:
		var t := float(i) / float(R)
		var u := float(i) / float(n)
		var f := 520.0 + 1500.0 * exp(-t * 9.0)
		ph += TAU * f / float(R)
		ph2 += TAU * f * 1.48 / float(R)
		var x := rz[(i + 2001) & 65535]
		lp += (x - lp) * 0.5
		var s := (sin(ph) + 0.6 * sin(ph2)) * 0.55 * exp(-t * 7.0) * minf(t * 60.0, 1.0)
		s += lp * er
		er *= der
		o[i] = s * (1.0 - u * u)
	_soma(o, _pancada(0.3, 140.0, 50.0, 30.0, 16.0, 0.4, 40.0, 0.2, 0.6, 2011), 0, 1.1)
	return o


# Arrasto do deslize (laco): ruido de faixa media com "graos" irregulares, tipo roupa no piso.
static func _arrasto() -> PackedFloat32Array:
	var n := int(0.9 * R)
	var xf := int(0.12 * R)
	var o := PackedFloat32Array()
	o.resize(n + xf)
	var low := 0.0
	var band := 0.0
	var grao := 0.0
	var f := 1750.0 * TAU / float(R)
	for i in n + xf:
		low += f * band
		var high := rz[(i + 3001) & 65535] - low - 1.1 * band
		band += f * high
		grao += (absf(rz[(i * 7 + 77) & 65535]) - grao) * 0.004
		o[i] = (band + 0.12 * high) * (0.45 + 1.1 * grao)
	return _emenda(o, n, xf)


# Buzina de torcida ("BÉÉÉ"): duas notas, cada uma com dois dentes de serra desafinados.
static func _buzina() -> PackedFloat32Array:
	var n := int(0.72 * R)
	var o := PackedFloat32Array()
	o.resize(n)
	var p1 := 0.0
	var p2 := 0.0
	var p3 := 0.0
	var p4 := 0.0
	var lp := 0.0
	for i in n:
		var u := float(i) / float(n)
		var cai := 1.0 - 0.05 * maxf(0.0, u - 0.7) / 0.3      # murcha no fim
		var b := cai / float(R)
		p1 = fmod(p1 + 415.0 * b, 1.0)
		p2 = fmod(p2 + 419.0 * b, 1.0)
		p3 = fmod(p3 + 523.0 * b, 1.0)
		p4 = fmod(p4 + 528.5 * b, 1.0)
		var s := p1 + p2 + p3 + p4 - 2.0
		lp += (s - lp) * 0.42
		o[i] = lp * minf(u * 45.0, 1.0) * minf((1.0 - u) * 9.0, 1.0)
	return o


# Teclado caindo: varias teclas estalando uma atras da outra.
static func _teclado() -> PackedFloat32Array:
	var o := PackedFloat32Array()
	o.resize(int(0.3 * R))
	var quando := [0.0, 0.035, 0.06, 0.105, 0.14, 0.2]
	var forca := [1.0, 0.6, 0.8, 0.5, 0.65, 0.35]
	for j in quando.size():
		var tecla := _metal(0.05, 1700.0 + 260.0 * float((j * 5) % 4), [1.0, 2.3], [95.0, 140.0], [0.5, 0.3], 1.2, 2101 + j * 400, R)
		_soma(o, tecla, int(float(quando[j]) * R), float(forca[j]))
	_soma(o, _pancada(0.12, 190.0, 110.0, 40.0, 40.0, 0.4, 60.0, 0.2, 0.2, 2201), 0, 0.7)
	return o


# Plateia fazendo "ooOOooh": cinco vozes desafinadas subindo e descendo juntas, na vogal O.
static func _coro() -> PackedFloat32Array:
	var n := int(1.1 * R2)
	var o := PackedFloat32Array()
	o.resize(n)
	var base := PackedFloat32Array([148.0, 187.0, 226.0, 291.0, 342.0])
	var ph := PackedFloat32Array([0.0, 0.3, 0.6, 0.1, 0.8])
	var l1 := 0.0
	var d1 := 0.0
	var l2 := 0.0
	var d2 := 0.0
	var g1 := 440.0 * TAU / float(R2)
	var g2 := 830.0 * TAU / float(R2)
	for i in n:
		var u := float(i) / float(n)
		var sobe := 1.0 + 0.22 * sin(PI * minf(u * 1.5, 1.0)) - 0.1 * u
		var src := 0.0
		for j in 5:
			var p := ph[j] + base[j] * sobe * (1.0 + 0.012 * sin(u * 31.0 + float(j) * 2.1)) / float(R2)
			if p >= 1.0:
				p -= 1.0
			ph[j] = p
			src += p - 0.5
		src = src * 0.4 + 0.25 * rz[(i + 4001) & 65535]
		l1 += g1 * d1
		d1 += g1 * (src - l1 - 0.3 * d1)
		l2 += g2 * d2
		d2 += g2 * (src - l2 - 0.3 * d2)
		o[i] = (d1 + 0.6 * d2) * minf(u * 7.0, 1.0) * pow(1.0 - u, 0.8)
	return o


# Palmas e festa: muitos estalos curtos de ruido em momentos sorteados, mais densos no comeco.
static func _palmas() -> PackedFloat32Array:
	var n := int(1.7 * R2)
	var o := PackedFloat32Array()
	o.resize(n)
	var low := 0.0
	var band := 0.0
	var f := 1500.0 * TAU / float(R2)
	var e := 0.0
	for i in n:
		var u := float(i) / float(n)
		# a cada amostra, uma chance pequena de alguem bater palma
		var sorte := rz[(i * 3 + 5001) & 65535]
		if sorte > 0.955 + 0.03 * u:
			e = maxf(e, 0.4 + 0.6 * absf(rz[(i + 9) & 65535]))
		e *= 0.988
		low += f * band
		var high := rz[(i + 5101) & 65535] * (e + 0.12) - low - 0.9 * band
		band += f * high
		o[i] = (band + 0.3 * high) * minf(u * 12.0, 1.0) * pow(1.0 - u, 0.7)
	return o


# Cochicho da plateia (laco): duas faixas de ruido "falando" em ritmos diferentes.
static func _cochicho() -> PackedFloat32Array:
	var n := int(2.4 * R2)
	var xf := int(0.3 * R2)
	var o := PackedFloat32Array()
	o.resize(n + xf)
	var l1 := 0.0
	var d1 := 0.0
	var l2 := 0.0
	var d2 := 0.0
	var g1 := 380.0 * TAU / float(R2)
	var g2 := 950.0 * TAU / float(R2)
	var m1 := 0.0
	var m2 := 0.0
	for i in n + xf:
		# cada faixa abre e fecha num ritmo de silaba (ruido bem lento)
		m1 += (absf(rz[((i >> 8) * 131 + 6001) & 65535]) - m1) * 0.004
		m2 += (absf(rz[((i >> 8) * 197 + 6301) & 65535]) - m2) * 0.006
		l1 += g1 * d1
		d1 += g1 * (rz[(i + 6101) & 65535] * m1 - l1 - 0.5 * d1)
		l2 += g2 * d2
		d2 += g2 * (rz[(i + 6201) & 65535] * m2 - l2 - 0.6 * d2)
		o[i] = d1 + 0.5 * d2
	return _emenda(o, n, xf)


# Carimbo: o clique da alavanca e, logo depois, a batida pesada na mesa.
static func _carimbo() -> PackedFloat32Array:
	var o := PackedFloat32Array()
	o.resize(int(0.5 * R))
	_soma(o, _metal(0.05, 1300.0, [1.0, 2.6], [90.0, 130.0], [0.5, 0.3], 1.0, 7001, R), 0, 0.45)
	_soma(o, _pancada(0.4, 105.0, 44.0, 20.0, 12.0, 0.9, 30.0, 0.22, 1.5, 7101), int(0.075 * R), 1.0)
	return o


# "Ta-da-dááá" de kazoo: onda de pulso anasalada, tres notas, a ultima com tremido e uma terca.
static func _fanfarra() -> PackedFloat32Array:
	var n := int(1.15 * R)
	var o := PackedFloat32Array()
	o.resize(n)
	var notas := [[0.0, 0.11, 392.0], [0.14, 0.11, 392.0], [0.28, 0.85, 523.25]]
	var low := 0.0
	var band := 0.0
	var g := 1150.0 * TAU / float(R)
	for nt in notas:
		var i0 := int(float(nt[0]) * R)
		var nn := mini(int(float(nt[1]) * R), n - i0)
		var freq: float = nt[2]
		var longa := float(nt[1]) > 0.3
		var p := 0.0
		var p3 := 0.0
		for j in nn:
			var u := float(j) / float(nn)
			var vib := 1.0 + (0.012 * sin(float(j) / float(R) * TAU * 6.5) if longa else 0.0)
			p = fmod(p + freq * vib / float(R), 1.0)
			var src := (1.0 if p < 0.3 else -0.43)
			if longa:
				p3 = fmod(p3 + freq * 1.26 * vib / float(R), 1.0)
				src += 0.6 * (1.0 if p3 < 0.3 else -0.43)
			low += g * band
			var high := src - low - 0.45 * band
			band += g * high
			var env := minf(u * (40.0 if longa else 12.0), 1.0) * (minf((1.0 - u) * 5.0, 1.0) if longa else minf((1.0 - u) * 4.0, 1.0))
			o[i0 + j] += (band + 0.3 * src) * env
	return o


# Batuque de tensao (laco de 4 s, 120 por minuto): surdo grave, um tom mais alto e chocalho.
# Fica bem baixo debaixo da luta; a ilha encolhendo acelera ele.
static func _batuque() -> PackedFloat32Array:
	var passo := int(0.125 * R2)          # uma semicolcheia
	var n := passo * 32
	var o := PackedFloat32Array()
	o.resize(n)
	var surdo := [0, 6, 8, 14, 16, 22, 24, 27, 30]
	var tom := [4, 12, 20, 28, 29]
	for s in surdo:
		_tambor(o, int(s) * passo, 82.0, 46.0, 9.0, 1.0)
	for s in tom:
		_tambor(o, int(s) * passo, 190.0, 120.0, 16.0, 0.55)
	for s in 32:
		# chocalho: toda semicolcheia, mais forte no contratempo
		var forca := 0.5 if s % 4 == 2 else 0.2
		var i0 := s * passo
		var e := forca
		var lp := 0.0
		for j in mini(int(0.05 * R2), n - i0):
			var x := rz[(i0 + j + 8001) & 65535]
			lp += (x - lp) * 0.5
			o[i0 + j] += (x - lp) * e
			e *= 0.994
	return o


static func _tambor(o: PackedFloat32Array, i0: int, f0: float, f1: float, decai: float, g: float) -> void:
	var nn := int(0.3 * R2)
	var n := o.size()
	var ph := 0.0
	var e := g
	var de := exp(-decai / float(R2))
	var ef := f0 - f1
	var def := exp(-30.0 / float(R2))
	for j in nn:
		ph += TAU * (f1 + ef) / float(R2)
		ef *= def
		# o laco da a volta: o rabo do ultimo tambor cai no comeco, e a emenda nao estala
		var idx := (i0 + j) % n
		# os harmonicos e o estalinho da baqueta sao o que se ouve em caixinha de notebook/celular,
		# que nao reproduz o grave do surdo
		var s := sin(ph) + 0.45 * sin(ph * 2.0) + 0.25 * sin(ph * 3.0)
		if j < 40:
			s += rz[(i0 + j) & 65535] * (1.0 - float(j) / 40.0) * 0.8
		o[idx] += s * e * minf(float(j) / 30.0, 1.0)
		e *= de
