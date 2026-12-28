extends CharacterBody3D
# Lutador do duelo: anda a pe, da soco, apara (parry) e da rasteira.
# Quem comanda (teclado ou robo) preenche `cmd` e depois chama step(delta).
#
# Triangulo: soco ganha da rasteira (pega na recuperacao), parry ganha do soco,
# rasteira ganha do parry (nao da pra aparar). Pulo desvia da rasteira.

const VolScript = preload("res://voluntario.gd")

const SPEED := 5.6
const ACCEL := 55.0             # freada seca dos golpes (soco, parry); andar usa as de baixo
# Andar (modelo do Quake/Karlson): o corpo tem embalo. Empurra na direcao pedida com forca que
# cai conforme chega na velocidade maxima (arranca na hora, encosta macio), e o que sobra pro
# lado ou pra tras morre num atrito separado (contra-movimento: solta e para, sem patinar).
const GROUND_ACCEL := 46.0      # arranque (m/s2) parado
const GROUND_ACCEL_END := 14.0  # ja quase na velocidade maxima
const FRICTION := 7.0           # atrito: perde 7x a velocidade por segundo...
const STOP_SPEED := 4.5         # ...mas nunca menos que isso x FRICTION (senao nunca para)
const OVER_FRICTION := 7.0      # acima da velocidade de corrida o chao freia devagar: o embalo dura
const OVER_TURN := 3.5          # embalado, o rumo vira pro lado pedido sem perder velocidade (rad/s)
const AIR_ACCEL := 10.0         # no ar vira o rumo aos poucos, sem ganhar velocidade
const GRAV := 24.0
const FALL_MULT := 1.25         # desce mais rapido do que sobe: pulo menos flutuante
const JUMP := 8.0
const COYOTE := 0.1             # ainda pula esse tempo depois de sair da borda
const JUMP_BUFFER := 0.12       # pulo apertado um pouco antes de tocar o chao vale ao tocar
# Corpo como coisa fisica: leva um pedaco do embalo que tinha quando apanha, quica ao cair
# nocauteado, escorrega da beirada quando esta pendurado nela e empurra o corpo do outro.
const KNOCK_KEEP := 0.3         # fracao do proprio embalo que soma no empurrao de um golpe
const KNOCK_KEEP_MAX := 2.5
const BOUNCE := 0.32            # quique de quem cai nocauteado ou derrubado
const BOUNCE_MIN := 4.0         # so quica se bater no chao mais rapido que isso
const EDGE_SLIP := 14.0         # com o pe pra fora da borda o corpo escorrega pra fora (m/s2 x inclinacao)
const BODY_PUSH := 0.6          # andar contra o outro: os dois seguem com essa fracao da velocidade
const HP_MAX := 100.0
const PUNCH_WINDUP := 0.22      # braco armando: e o aviso pra quem vai aparar
const PUNCH_TIME := 0.5         # duracao total do soco
const PUNCH_RANGE := 1.5
const PUNCH_DMG := 12.0
const PUNCH_PUSH := 6.5
const PARRY_WINDOW := 0.25      # janela em que o parry funciona
const PARRY_TIME := 0.6         # depois da janela fica aberto ate aqui
const PARRY_STUN := 0.9
# Guarda segurada: depois da janela perfeita o parry vira guarda enquanto o botao fica apertado.
# A guarda nao apara: o golpe entra fraco, sem atordoar ninguem, e cada pancada gasta o tempo
# que resta (soma em `st`). Aos PARRY_HOLD segundos ela quebra. So cobre a frente; a rasteira
# continua passando por baixo.
const PARRY_HOLD := 3.0         # tempo maximo de defesa (parry + guarda), contado em `st`
const GUARD_DMG := 0.3          # fracao do dano que passa pela guarda
const GUARD_PUSH := 0.35        # fracao do empurrao que passa
const GUARD_COST_PUNCH := 0.55  # segundos de guarda que um soco segurado gasta
const GUARD_COST_KICK := 0.9    # idem voadora
const GUARD_WALK := 1.6         # da pra andar devagar com a guarda fechada
const GUARD_BREAK_STUN := 1.0   # guarda quebrada na pancada: aberto esse tempo
const GUARD_TIRE_STUN := 0.6    # guarda que cansou sozinha (segurou os 3 s): mais leve
const GUARD_BREAK_CD := 2.0     # depois de quebrar, a defesa fica esse tempo sem voltar
# Pisao: soco apertado perto de quem esta caido. Um por queda; quem esta no chao pode levantar
# antes da hora apertando pulo (a partir de TECH_TIME), mas levanta com menos protecao.
const PISAO_TIME := 0.5
const PISAO_HIT := 0.25
const PISAO_RANGE := 1.5
const PISAO_DMG := 9.0
const PISAO_FLOOR := 0.4        # depois do pisao o caido fica pelo menos isso no chao (pra reagir)
const TECH_TIME := 0.55
const RISE_IMMUNE := 0.5        # levantou na hora certa: protegido esse tempo (nao da pra emendar outra queda)
const TECH_IMMUNE := 0.2        # levantou antes apertando pulo
# Marcas de pancada (campo hit_kind e evento de rede): o boneco e os bracos reagem conforme o tipo.
const HIT_SOCO := 0
const HIT_VOADORA := 1
const HIT_PISAO := 2            # levou pisao no chao (zera stomp_t)
const HIT_RASTEIRA := 3
const HIT_GUARDA := 4           # segurou na guarda (zera blocked_t)
const HIT_APAROU := 5           # parry perfeito (zera blocked_t)
const HIT_REBATIDO := 6         # bateu e foi aparado
const HIT_QUEBRA := 7           # a guarda quebrou (zera guard_broken_t)
# Congelada curtinha dos dois no impacto (hitstop), por tipo de marca. Da peso sem custar nada.
const HITSTOP := [0.05, 0.08, 0.06, 0.04, 0.03, 0.07, 0.07, 0.06]
# Deslize (estilo Crab Game): segura a tecla correndo e o corpo vai pro chao com pouco atrito,
# levando o embalo. Solta pra levantar; pular no meio leva a velocidade junto.
const SWEEP_SPEED := 9.0        # arranque minimo do deslize
const SWEEP_BOOST := 2.5        # soma na velocidade que ja tinha
const SWEEP_MAX := 12.0
const SWEEP_FRICTION := 6.0
const SWEEP_STOP := 2.6         # abaixo disso levanta sozinho
const SWEEP_MIN := 0.5          # tempo minimo no chao (robo, que so da um toque)
const SWEEP_TAP := 0.22         # tempo minimo pra quem segura a tecla: soltou, levanta
const SWEEP_RAMP := 0.12        # o arranque entra nesse tempo (empurrao), nao num passo so (estalo)
const SWEEP_TIME := 1.8         # tempo maximo
const SWEEP_STEER := 1.7        # o quanto da pra curvar deslizando (rad/s)
const SWEEP_CD := 1.1           # entre um arranque e outro (contado do comeco)
const SWEEP_DMG := 8.0
const SWEEP_REACH := 1.05
const RISE_TIME := 0.2          # levantando: aberto pra soco
const DOWN_TIME := 1.3
# Voadora: soco apertado no ar. Vai pra frente com o pe; acerta mais forte, mas da pra aparar
# e quem erra cai aberto.
const KICK_SPEED := 8.5
const KICK_RANGE := 1.4
const KICK_DMG := 16.0
const KICK_PUSH := 9.5
const KICK_TIME := 0.9
const KICK_LAND := 0.32

var cmd := {"move": Vector2.ZERO, "punch": false, "parry": false, "sweep": false, "jump": false, "hold": false, "block": false}
var foe = null
var model = null
var nome := ""
var hp := HP_MAX
var state := "livre"
var st := 0.0
var stun_dur := 0.3
var facing := Vector3(0.0, 0.0, 1.0)
var punch_done := false
var punch_n := 0            # conta os socos: a primeira pessoa alterna a mao
var kick_hit := false
var was_air := false
var slide_v := 0.0          # velocidade do deslize no passo anterior, antes de bater em algo
var slide_push := 0.0       # quanto do arranque do deslize ainda falta entrar (m/s)
var slide_rate := 0.0       # e em que ritmo entra (m/s2)
var air_t := 0.0            # tempo sem chao (coyote)
var jump_buf := 9.0         # tempo desde que pediu pulo
var jumped := false         # saiu do chao pulando (nao vale coyote)
var shove := Vector3.ZERO   # empurrao do corpo do outro, pra somar no proximo passo
var blocked_t := 9.0        # tempo desde o ultimo parry que deu certo (pra animar o tranco)
var guard_broken_t := 9.0   # tempo desde que a guarda quebrou (pose/bracos de guarda quebrada)
var hit_kind := -1          # ultima marca de pancada (HIT_*), valida enquanto hit_t for recente
var hit_ang := 0.0          # de onde veio, em relacao a frente de quem levou (0 = de frente, PI = por tras, + = pela esquerda)
var hit_t := 9.0            # tempo desde a ultima marca que da reacao em pe ou queda
var stomp_t := 9.0          # tempo desde que levou pisao no chao
var stomped := false        # ja levou o pisao desta queda
var hitstop := 0.0          # congelado esse tempo (impacto)
var fx: Array = []          # marcas novas (tipo * 8 + direcao): o duelo manda pros clientes e limpa
var _want_block := false    # apertou a defesa sem poder defender e continua segurando: entra assim que der
var _buf := {}              # apertos que cairam durante a congelada: valem no passo seguinte
var sweep_hit := false
var sweep_cd := 0.0
var parry_cd := 0.0
var immune := 0.0
var dead := false
var events: Array = []     # "soco", "bloqueio", "rasteira", "nocaute": o duelo le e limpa
# Rede: quem defende de longe ve o soco atrasado, entao o parry dele chega atrasado no host.
# Com parry_grace > 0 o soco que acertou fica "pendurado" esse tempo: se o parry chegar
# nesse meio tempo, vale como aparado. Sozinho (ou robo) fica 0 e nada muda.
var parry_grace := 0.0
var pending_att = null
var pending_t := 0.0
var pending_push := Vector3.ZERO
# No cliente o lutador e marionete: so recebe do host onde esta e o que esta fazendo.
var emote := ""          # emote tocando (estado do boneco); andar, bater ou apanhar cancela
var puppet := false
var net_pos := Vector3.ZERO
var net_yaw := 0.0
var net_floor := true
var net_speed := 0.0
var net_fresh := true


func setup(cfg: Dictionary) -> void:
	nome = str(cfg.get("name", "?"))
	var shape := CapsuleShape3D.new()
	shape.radius = 0.32
	shape.height = 1.7
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = 0.85
	add_child(cs)
	model = VolScript.new()
	add_child(model)
	model.build(cfg)
	model.guard = true
	model.fight = true


func _start(s: String) -> void:
	state = s
	st = 0.0


func _face_foe(max_dist: float) -> void:
	if foe == null:
		return
	var d: Vector3 = foe.global_position - global_position
	d.y = 0.0
	if d.length() > 0.05 and d.length() < max_dist:
		facing = d.normalized()


# Ajuda de mira pequena pra quem joga em primeira pessoa: so acerta o rumo do soco se o
# adversario ja esta quase no meio da tela (uns 25 graus) e perto.
func _aim_assist() -> void:
	if foe == null:
		return
	var d: Vector3 = foe.global_position - global_position
	d.y = 0.0
	if d.length() > 0.05 and d.length() < 2.5 and facing.dot(d.normalized()) > 0.9:
		facing = d.normalized()


func step(delta: float) -> void:
	if _frozen(delta):
		return
	_block_latch()
	_pending_step(delta)
	st += delta
	guard_broken_t += delta
	hit_t += delta
	stomp_t += delta
	sweep_cd = maxf(0.0, sweep_cd - delta)
	parry_cd = maxf(0.0, parry_cd - delta)
	immune = maxf(0.0, immune - delta)
	var floor_now := is_on_floor()
	var mv: Vector2 = cmd["move"]
	var want := Vector3(mv.x, 0.0, mv.y)
	# primeira pessoa (gente): cmd["look"] diz pra onde olha; anda relativo ao olhar (W = frente)
	var aimed: bool = cmd.has("look")
	var look_dir := facing
	if aimed:
		var ly: float = cmd["look"]
		look_dir = Vector3(sin(ly), 0.0, cos(ly))
		want = look_dir * (-mv.y) + Vector3(-look_dir.z, 0.0, look_dir.x) * mv.x
	if want.length() > 1.0:
		want = want.normalized()
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	if emote != "" and (state != "livre" or not floor_now or want.length() > 0.1 or cmd["punch"] or cmd["parry"] or cmd["sweep"] or cmd["jump"]):
		emote = ""
	blocked_t += delta
	var landed := was_air and floor_now
	was_air = not floor_now
	# pulo: vale um pouco depois de sair da borda (coyote) e um pouco antes de tocar o chao
	# (buffer). So conta o aperto em estados em que o corpo e de quem joga.
	if floor_now:
		air_t = 0.0
		if velocity.y <= 0.01:
			jumped = false
	else:
		air_t += delta
	jump_buf += delta
	if cmd["jump"] and (state == "livre" or state == "rasteira" or state == "levanta" or state == "pouso" or state == "voadora"):
		jump_buf = 0.0
	var can_jump := floor_now or (air_t <= COYOTE and not jumped and velocity.y <= 0.0)
	var want_jump := jump_buf <= JUMP_BUFFER
	if landed and state == "livre" and cmd.get("hold", false):
		sweep_cd = 0.0      # pulo + agachar: cai ja deslizando, sem esperar
	match state:
		"livre":
			if floor_now:
				hv = _ground_move(hv, want, SPEED, delta)
			else:
				hv = _air_move(hv, want, SPEED, delta)
			if aimed:
				facing = look_dir
			elif want.length() > 0.1:
				facing = want.normalized()
			if can_jump and want_jump:
				_jump()
			if cmd["punch"] and not floor_now and velocity.y < JUMP * 0.75:
				_start("voadora")
				kick_hit = false
				if aimed:
					_aim_assist()
				else:
					_face_foe(4.0)
				hv = facing * maxf(KICK_SPEED, hv.dot(facing) + 1.5)
				velocity.y = maxf(velocity.y, 2.0)
			elif cmd["punch"] and _stomp_ok(aimed):
				_start_stomp()
			elif cmd["punch"]:
				_start("soco")
				punch_done = false
				punch_n += 1
				if aimed:
					_aim_assist()
				else:
					_face_foe(3.5)
			elif cmd["parry"] and parry_cd <= 0.0:
				_start("parry")
				if not aimed:
					_face_foe(4.0)
				if pending_att != null:
					_pending_step(0.0)     # o parry chegou dentro da folga: vale ja
			elif (cmd["sweep"] or (cmd.get("hold", false) and landed and hv.length() > SPEED * 0.7)) and sweep_cd <= 0.0 and floor_now:
				_start("rasteira")
				sweep_hit = false
				sweep_cd = SWEEP_CD
				# desliza pro lado em que esta andando (parado: pra onde olha), levando o embalo.
				# O arranque nao entra de uma vez (dava um estalo de velocidade): vira um empurrao
				# curto, repartido pelos primeiros passos do deslize.
				if want.length() > 0.1:
					facing = want.normalized()
				var along := maxf(0.0, hv.dot(facing))
				var slide_to := minf(SWEEP_MAX, maxf(SWEEP_SPEED, along + SWEEP_BOOST))
				slide_push = maxf(0.0, slide_to - along)
				slide_rate = slide_push / SWEEP_RAMP
				# a rasteira vale pela velocidade que o deslize vai ter (encostado no outro o
				# corpo nem chega a ganhar velocidade)
				slide_v = slide_to
		"soco":
			hv = hv.move_toward(facing * (2.6 if st < PUNCH_WINDUP + 0.06 else 0.0), ACCEL * delta)
			if st >= PUNCH_WINDUP and not punch_done:
				punch_done = true
				_punch()
			if st >= PUNCH_TIME:
				_start("livre")
		"parry":
			# janela perfeita no comeco; depois e guarda enquanto o botao estiver segurado.
			# Toque rapido (ou robo/codigo antigo sem "block"): dura PARRY_TIME, como sempre.
			var blk: bool = cmd.get("block", false)
			if aimed:
				facing = look_dir
			else:
				_face_foe(4.0)
			var gw := want * GUARD_WALK if (blk and st > PARRY_WINDOW) else Vector3.ZERO
			# empurrado na guarda escorrega um pouco em vez de travar no lugar
			hv = hv.move_toward(gw, (ACCEL if hv.length() <= GUARD_WALK + 0.3 else 14.0) * delta)
			if blk and st >= PARRY_TIME and st - delta < PARRY_TIME:
				events.append("segurou")      # passou do toque: esta segurando a guarda (so estatistica)
			if st >= PARRY_HOLD:
				_guard_break(false)
			elif not blk and st >= PARRY_TIME:
				_start("livre")
				parry_cd = 0.25
		"pisao":
			hv = hv.move_toward(Vector3.ZERO, ACCEL * delta)
			if st >= PISAO_HIT and not punch_done:
				punch_done = true
				_stomp()
			if st >= PISAO_TIME:
				_start("livre")
		"rasteira":
			# deslize: o embalo do comeco vai morrendo num atrito baixo; da pra curvar um pouco
			# virando o olhar; soltar a tecla levanta; pular leva a velocidade junto
			if floor_now:
				hv = hv.move_toward(Vector3.ZERO, SWEEP_FRICTION * delta)
			if slide_push > 0.0:
				var add := minf(slide_push, slide_rate * delta)
				slide_push -= add
				hv += facing * add
			if aimed and hv.length() > 0.5:
				var cur_a := atan2(hv.x, hv.z)
				var want_a := atan2(look_dir.x, look_dir.z)
				var diff := wrapf(want_a - cur_a, -PI, PI)
				if absf(diff) < 1.4:
					var na := cur_a + clampf(diff, -SWEEP_STEER * delta, SWEEP_STEER * delta)
					hv = Vector3(sin(na), 0.0, cos(na)) * hv.length()
			if hv.length() > 0.5:
				facing = hv.normalized()
			# vale a velocidade com que vinha: ao encostar no outro o corpo para, e sem isso a
			# rasteira nunca derrubava
			if hv.length() > 3.0 or slide_v > 3.0:
				_sweep_check()
			slide_v = hv.length() if slide_push <= 0.0 else maxf(hv.length(), slide_v)
			# quem segura a tecla (gente) levanta assim que solta; o robo da so um toque
			var min_t := SWEEP_TAP if cmd.has("hold") else SWEEP_MIN
			if can_jump and want_jump and st > 0.12:
				slide_push = 0.0
				_jump()
				_start("livre")
			elif st >= SWEEP_TIME or (st > 0.15 and slide_push <= 0.0 and hv.length() < SWEEP_STOP) or (st >= min_t and not cmd.get("hold", false)):
				slide_push = 0.0
				_start("levanta")
		"voadora":
			_kick_check()
			if (floor_now and st > 0.12) or st >= KICK_TIME:
				_start("pouso")
		"pouso":
			# caiu da voadora: escorrega um pouco, aberto pra apanhar
			if floor_now:
				hv = hv.move_toward(Vector3.ZERO, 16.0 * delta)
			if st >= KICK_LAND:
				_start("livre")
		"levanta":
			# levantando do deslize: as pernas ja sao de quem joga (anda, vira e pula igual a
			# "livre", levando o embalo); so os golpes esperam o RISE_TIME
			if floor_now:
				hv = _ground_move(hv, want, SPEED, delta)
			else:
				hv = _air_move(hv, want, SPEED, delta)
			if aimed:
				facing = look_dir
			elif want.length() > 0.1:
				facing = want.normalized()
			if can_jump and want_jump:
				_jump()
				_start("livre")
			elif st >= RISE_TIME:
				_start("livre")
		"atordoado":
			if floor_now:
				hv = hv.move_toward(Vector3.ZERO, 9.0 * delta)
			if st >= stun_dur:
				_start("livre")
		"caido":
			if floor_now:
				hv = hv.move_toward(Vector3.ZERO, 7.0 * delta)
			# levanta sozinho no fim, ou antes apertando pulo (com menos protecao)
			var tech: bool = st >= TECH_TIME and st < DOWN_TIME and cmd["jump"]
			if st >= DOWN_TIME or tech:
				_start("livre")
				immune = TECH_IMMUNE if tech else RISE_IMMUNE
				stomped = false
				if tech:
					events.append("levanta_rapido")
		"ko":
			if floor_now:
				hv = hv.move_toward(Vector3.ZERO, 4.0 * delta)
	# pendurado na borda (o chao inclina debaixo da capsula): atordoado, caido ou nocauteado o
	# corpo escorrega pra fora e despenca, em vez de parar equilibrado no canto. Em pe, segura.
	if floor_now and (state == "atordoado" or state == "caido" or state == "ko"):
		var fn := get_floor_normal()
		if fn.y < 0.985:
			hv += Vector3(fn.x, 0.0, fn.z) * EDGE_SLIP * delta
	# o outro veio andando contra mim: entra depois do atrito, senao parado eu nunca cederia
	hv += shove
	shove = Vector3.ZERO
	velocity.x = hv.x
	velocity.z = hv.z
	velocity.y -= GRAV * (FALL_MULT if velocity.y < 0.0 else 1.0) * delta
	var fall_v := velocity.y
	move_and_slide()
	_after_move(hv, fall_v, floor_now)
	var turn_fast: bool = aimed and (state == "livre" or state == "levanta" or state == "pouso")
	if turn_fast:
		rotation.y = atan2(look_dir.x, look_dir.z)
	else:
		rotation.y = lerp_angle(rotation.y, atan2(facing.x, facing.z), clampf(delta * 14.0, 0.0, 1.0))
	_animate(delta, floor_now, hv.length())


# ---------------------------------------------------------------- movimento

func _jump() -> void:
	velocity.y = JUMP
	jumped = true
	jump_buf = 9.0


# Atrito do chao: perde uma fracao da velocidade por segundo, com um piso (STOP_SPEED) pra
# parar de vez em vez de ir morrendo sem fim.
func _friction(v: Vector3, delta: float) -> Vector3:
	var l := v.length()
	if l < 0.0001:
		return Vector3.ZERO
	var drop := maxf(l, STOP_SPEED) * FRICTION * delta
	return v * (maxf(0.0, l - drop) / l)


# Andar no chao. `want` e a direcao pedida (tamanho 0..1), `top` a velocidade maxima.
func _ground_move(hv: Vector3, want: Vector3, top: float, delta: float) -> Vector3:
	var wl := want.length()
	if wl < 0.05:
		return _friction(hv, delta)
	var w := want / wl
	var target := top * minf(wl, 1.0)
	var along := hv.dot(w)
	if hv.length() > top + 0.3 and along > 0.0:
		# vindo embalado (saiu de um deslize ou de um pulo): nao trava. O rumo vira pro lado
		# pedido levando a velocidade, que vai caindo devagar ate a de corrida
		var keep := maxf(target, hv.length() - OVER_FRICTION * delta)
		var cur_a := atan2(hv.x, hv.z)
		var diff := wrapf(atan2(w.x, w.z) - cur_a, -PI, PI)
		var na := cur_a + clampf(diff, -OVER_TURN * delta, OVER_TURN * delta)
		return Vector3(sin(na), 0.0, cos(na)) * keep
	# o que vai pro lado (ou pra tras) do que foi pedido morre no atrito: vira sem patinar
	var side := _friction(hv - w * along, delta)
	if along < 0.0:
		along = minf(0.0, along + maxf(-along, STOP_SPEED) * FRICTION * delta)
	if along < target:
		var k := clampf(along / target, 0.0, 1.0)
		along = minf(target, along + lerpf(GROUND_ACCEL, GROUND_ACCEL_END, k) * delta)
	else:
		along = maxf(target, along - maxf(along, STOP_SPEED) * FRICTION * delta)
	return w * along + side


# No ar: empurra pouco na direcao pedida e nunca passa da velocidade que ja tinha (ou da de
# corrida). Da pra virar o rumo e frear, nao pra ganhar velocidade.
func _air_move(hv: Vector3, want: Vector3, top: float, delta: float) -> Vector3:
	var wl := want.length()
	if wl < 0.05:
		return hv
	var cap := maxf(hv.length(), top)
	var out := hv + want * AIR_ACCEL * delta
	if out.length() > cap:
		out = out.normalized() * cap
	return out


# Empurrao de golpe: soma com um pedaco do embalo que o corpo ja tinha (quem vem correndo
# pra cima do soco voa menos; quem ja ia pra tras voa mais).
func _knock(push: Vector3) -> Vector3:
	var keep := Vector3(velocity.x, 0.0, velocity.z) * KNOCK_KEEP
	if keep.length() > KNOCK_KEEP_MAX:
		keep = keep.normalized() * KNOCK_KEEP_MAX
	return push + keep


# Depois de andar: quique de quem cai derrubado e corpo empurrando corpo.
func _after_move(hv: Vector3, fall_v: float, floor_before: bool) -> void:
	if not floor_before and is_on_floor() and fall_v < -BOUNCE_MIN and (state == "ko" or state == "caido"):
		velocity.y = -fall_v * BOUNCE
		velocity.x *= 0.8
		velocity.z *= 0.8
	# Dois CharacterBody3D se travam ao encostar (quem corre batia numa parede). Aqui quem
	# anda contra o outro reparte a velocidade: os dois seguem juntos, mais devagar.
	if foe == null or not is_instance_valid(foe) or foe.puppet:
		return
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		if c.get_collider() != foe:
			continue
		var n := -c.get_normal()
		n.y = 0.0
		if n.length() < 0.3:
			continue      # em cima da cabeca do outro: nao empurra
		n = n.normalized()
		var into := hv.dot(n)
		if into <= 0.2:
			continue
		# quem esta firme (aparando, batendo) cede menos; quem esta no chao ou tonto, mais
		var share := BODY_PUSH
		if foe.state == "parry" or foe.state == "soco":
			share = BODY_PUSH * 0.5
		var v := into * share
		var his: float = foe.velocity.dot(n)
		if his < v:
			foe.shove = n * (v - his)
		var mine := velocity.dot(n)
		if mine < v:
			velocity += n * (v - mine)
		break


func _animate(delta: float, floor_now: bool, speed: float) -> void:
	match state:
		"livre":
			if not floor_now:
				model.animate(delta, "pulo")
			elif emote != "" and speed < 1.5:
				model.animate(delta, emote)
			elif speed > 0.6:
				model.animate(delta, "andando", 0.0, speed)
			else:
				model.animate(delta, "parado")
		"soco":
			model.alt = punch_n % 2 == 0
			model.animate(delta, "soco", st / PUNCH_TIME)
		"parry":
			model.perfect = st <= PARRY_WINDOW
			model.strain = clampf(st / PARRY_HOLD, 0.0, 1.0)
			model.jolt_t = blocked_t
			model.animate(delta, "parry", st)
		"pisao":
			model.animate(delta, "pisao", st / PISAO_TIME)
		"rasteira":
			model.animate(delta, "rasteira", maxf(st, 0.001))
		"voadora":
			model.animate(delta, "voadora", st)
		"pouso":
			model.animate(delta, "pouso")
		"levanta":
			model.animate(delta, "parado")
		"atordoado":
			# a reacao conta do instante da pancada (hit_t), nao do estado: apanhar de novo ja
			# atordoado recomeca o tranco. Marca velha (objeto da plateia etc.) = pancada generica.
			var fresh: bool = hit_t <= st + 0.2
			model.hit_kind = hit_kind if fresh else -1
			model.hit_ang = hit_ang if fresh else 0.0
			model.animate(delta, "atordoado", maxf(minf(st, hit_t), 0.001))
		"caido":
			model.stomp_t = stomp_t
			model.down_left = DOWN_TIME - st
			model.animate(delta, "caido", maxf(st, 0.001))
		_:
			model.stomp_t = 9.0
			model.down_left = 9.0
			model.animate(delta, "caido", maxf(st, 0.001))


# ---------------------------------------------------------------- impacto: marca e congelada

# Congelado no impacto: nao anda, nao conta tempo, nao anima. O que for apertado nesse meio
# tempo fica guardado e vale no primeiro passo depois (senao o clique se perdia).
func _frozen(delta: float) -> bool:
	if hitstop > 0.0:
		hitstop -= delta
		for k in ["punch", "parry", "sweep"]:
			if cmd.get(k, false):
				_buf[k] = true
		return true
	if not _buf.is_empty():
		for k in _buf:
			cmd[k] = true
		_buf.clear()
	return false


# Apertou a defesa no meio de um soco, atordoado ou na recarga e continuou segurando: a guarda
# sobe assim que puder, sem precisar apertar de novo. Cada aperto vale uma entrada so (segurar
# depois de um parry perfeito nao da outra janela perfeita de graca).
func _block_latch() -> void:
	if cmd["parry"]:
		_want_block = true
	if state == "parry" or not cmd.get("block", false):
		_want_block = false
	elif _want_block:
		cmd["parry"] = true


# Anota uma pancada: tipo e de onde veio. O boneco e os bracos leem hit_kind/hit_ang/hit_t (e
# stomp_t, blocked_t, guard_broken_t); o duelo manda `fx` pros clientes. `att` = quem bateu
# (null: ninguem); `freeze_att`: quem bateu congela junto.
func _mark(kind: int, att, freeze_att: bool = true) -> void:
	var ang := 0.0
	if att != null and is_instance_valid(att):
		var d: Vector3 = att.global_position - global_position
		d.y = 0.0
		if d.length() > 0.05:
			d = d.normalized()
			# x local = esquerda do boneco (a frente e +Z)
			ang = atan2(d.dot(Vector3(facing.z, 0.0, -facing.x)), d.dot(facing))
	var dir8 := wrapi(roundi(ang / (PI / 4.0)), 0, 8)
	_apply_mark(kind, dir8)
	fx.append(kind * 8 + dir8)
	if freeze_att and att != null and is_instance_valid(att):
		att.hitstop = maxf(att.hitstop, float(HITSTOP[kind]))


func _apply_mark(kind: int, dir8: int) -> void:
	hitstop = maxf(hitstop, float(HITSTOP[kind]))
	match kind:
		HIT_PISAO:
			stomp_t = 0.0
		HIT_GUARDA, HIT_APAROU:
			blocked_t = 0.0
		_:
			hit_kind = kind
			hit_ang = wrapf(float(dir8) * PI / 4.0, -PI, PI)
			hit_t = 0.0
			if kind == HIT_QUEBRA:
				guard_broken_t = 0.0


# Leva dano e empurrao pelo take_hit (pra fisica ser uma so), mas continua no estado em que
# estava: guarda que segurou a pancada, caido que levou pisao.
func _hit_keep(dmg: float, push: Vector3) -> void:
	var s := state
	var t := st
	take_hit(dmg, push, 0.0)
	if not dead:
		state = s
		st = t


# ---------------------------------------------------------------- guarda

# A guarda so cobre a frente (meia volta): pelas costas o golpe entra inteiro.
func _guard_covers(att) -> bool:
	if state != "parry":
		return false
	var d: Vector3 = att.global_position - global_position
	d.y = 0.0
	return d.length() < 0.2 or facing.dot(d.normalized()) > -0.1


func _guard_hit(att, dmg: float, push: Vector3, cost: float) -> void:
	events.append("guarda")
	_mark(HIT_GUARDA, att)
	_hit_keep(dmg * GUARD_DMG, Vector3(push.x, 0.0, push.z) * GUARD_PUSH)
	if dead:
		return
	st += cost
	if st >= PARRY_HOLD:
		_guard_break(true)


# Quebrou: na pancada (aberto um bom tempo) ou de cansaco (mais leve). Nos dois casos a defesa
# entra em recarga.
func _guard_break(by_hit: bool) -> void:
	events.append("quebra" if by_hit else "quebra_tempo")
	stun(GUARD_BREAK_STUN if by_hit else GUARD_TIRE_STUN, -facing * (2.5 if by_hit else 0.8) + Vector3.UP * (1.5 if by_hit else 0.0))
	_mark(HIT_QUEBRA, null)
	parry_cd = GUARD_BREAK_CD


# ---------------------------------------------------------------- pisao

func _stomp_ok(aimed: bool) -> bool:
	if foe == null or foe.dead or foe.state != "caido" or foe.stomped or not is_on_floor():
		return false
	var d: Vector3 = foe.global_position - global_position
	var dy := absf(d.y)
	d.y = 0.0
	if d.length() > PISAO_RANGE or dy > 0.7:
		return false
	# em primeira pessoa precisa estar mais ou menos olhando pra ele
	return not aimed or d.length() < 0.3 or facing.dot(d.normalized()) > 0.4


func _start_stomp() -> void:
	_start("pisao")
	punch_done = false
	var d: Vector3 = foe.global_position - global_position
	d.y = 0.0
	if d.length() > 0.05:
		facing = d.normalized()


func _stomp() -> void:
	if foe == null or foe.dead:
		return
	var d: Vector3 = foe.global_position - global_position
	var dy := absf(d.y)
	d.y = 0.0
	if d.length() <= PISAO_RANGE + 0.3 and dy < 0.8:
		foe.receive_stomp(self)


# Levou pisao no chao: dano, quica, e fica um minimo no chao pra reacao aparecer. So um por queda,
# e ao levantar vem a protecao de sempre: nao da pra prender ninguem no chao.
func receive_stomp(att) -> void:
	if dead or state != "caido" or stomped:
		return
	stomped = true
	events.append("pisao")
	_mark(HIT_PISAO, att)
	_hit_keep(PISAO_DMG, att.facing * 1.0 + Vector3.UP * 2.2)
	if not dead:
		st = minf(st, DOWN_TIME - PISAO_FLOOR)


func _punch() -> void:
	if foe == null or foe.dead:
		return
	var d: Vector3 = foe.global_position - global_position
	var dy := absf(d.y)
	d.y = 0.0
	if d.length() <= PUNCH_RANGE and dy < 1.2 and (d.length() < 0.2 or facing.dot(d.normalized()) > 0.3):
		foe.receive_punch(self)


func receive_punch(att) -> void:
	if dead:
		return
	if state == "parry" and st <= PARRY_WINDOW:
		events.append("bloqueio")
		_mark(HIT_APAROU, att, false)
		att.stun(PARRY_STUN, -att.facing * 4.0 + Vector3.UP * 2.0)
		att._mark(HIT_REBATIDO, self, false)
		_start("livre")
		parry_cd = 0.15
		return
	if immune > 0.0 or state == "caido":
		return      # quem esta no chao so leva pisao: o soco passa por cima
	var push: Vector3 = att.facing * PUNCH_PUSH + Vector3.UP * 2.5
	if _guard_covers(att):
		_guard_hit(att, PUNCH_DMG, push, GUARD_COST_PUNCH)
		return
	if parry_grace > 0.0 and state == "livre" and pending_att == null:
		pending_att = att
		pending_t = parry_grace
		pending_push = push
		return
	events.append("soco")
	_mark(HIT_SOCO, att)
	take_hit(PUNCH_DMG, push, 0.32)


# Soco pendurado (ver parry_grace): vira aparado se o parry comecou, ou acerta quando o tempo acaba.
func _pending_step(delta: float) -> void:
	if pending_att == null:
		return
	if dead:
		pending_att = null
		return
	if state == "parry":
		var att = pending_att
		pending_att = null
		events.append("bloqueio")
		_mark(HIT_APAROU, att if is_instance_valid(att) else null, false)
		if is_instance_valid(att) and not att.dead:
			att.stun(PARRY_STUN, -att.facing * 4.0 + Vector3.UP * 2.0)
			att._mark(HIT_REBATIDO, self, false)
		_start("livre")
		parry_cd = 0.15
		return
	# so vence no passo seguinte ao fim da folga: o comando de parry que chegou neste passo
	# ainda nao foi lido quando esta funcao roda (ela e a primeira coisa do step)
	if pending_t > 0.0:
		pending_t -= delta
	else:
		var late_att = pending_att
		pending_att = null
		if immune <= 0.0 and state != "caido":
			events.append("soco")
			_mark(HIT_SOCO, late_att if is_instance_valid(late_att) else null)
			take_hit(PUNCH_DMG, pending_push, 0.32)


# ---------------------------------------------------------------- marionete (cliente de rede)

func make_puppet() -> void:
	puppet = true
	collision_layer = 0
	collision_mask = 0
	net_pos = position
	net_yaw = rotation.y


func net_apply(new_state: String, pos: Vector3, yaw: float, new_st: float, new_hp: float, floor_now: bool, is_dead: bool, dt: float) -> void:
	var flat := Vector2(pos.x - net_pos.x, pos.z - net_pos.z).length()
	net_speed = lerpf(net_speed, flat / maxf(dt, 0.001), 0.5)
	net_pos = pos
	net_yaw = yaw
	net_floor = floor_now
	if state == "parry" and new_state == "livre" and st < PARRY_WINDOW + 0.12:
		blocked_t = 0.0      # o parry acabou antes da hora: foi porque aparou
	if new_state != state or absf(new_st - st) > 0.25:
		st = new_st
	state = new_state
	hp = new_hp
	dead = is_dead


# O host avisou na hora que um golpe comecou (nao espera o proximo retrato).
func net_act(new_state: String) -> void:
	if new_state == "soco" and state != "soco":
		punch_n += 1
	if state != new_state:
		state = new_state
		st = 0.0


# O host avisou uma marca de pancada (ver _mark): mesma reacao e mesma congelada que la.
func net_fx(code: int) -> void:
	var kind := code >> 3
	if kind < 0 or kind >= HITSTOP.size():
		return
	_apply_mark(kind, code & 7)
	# quem bateu congela junto (menos em rasteira e parry, igual ao host)
	if foe != null and is_instance_valid(foe) and (kind == HIT_SOCO or kind == HIT_VOADORA or kind == HIT_PISAO or kind == HIT_GUARDA):
		foe.hitstop = maxf(foe.hitstop, float(HITSTOP[kind]))


func puppet_step(delta: float) -> void:
	if hitstop > 0.0:
		hitstop -= delta       # congelada do impacto: segura o tempo e a pose
		return
	st += delta
	blocked_t += delta
	guard_broken_t += delta
	hit_t += delta
	stomp_t += delta
	var k := 1.0 - exp(-delta * 18.0)
	if net_fresh or position.distance_to(net_pos) > 3.0:
		position = net_pos
		rotation.y = net_yaw
		net_fresh = false
	else:
		position = position.lerp(net_pos, k)
		rotation.y = lerp_angle(rotation.y, net_yaw, k)
	facing = Vector3(sin(net_yaw), 0.0, cos(net_yaw))
	if emote != "" and (state != "livre" or net_speed > 1.5):
		emote = ""
	_animate(delta, net_floor, net_speed)


func take_hit(dmg: float, push: Vector3, stun_time: float) -> void:
	if dead:
		return
	hp = maxf(0.0, hp - dmg)
	velocity = _knock(push)
	if hp <= 0.0:
		dead = true
		velocity = push * 1.7 + Vector3.UP * 4.0
		events.append("nocaute")
		_start("ko")
	else:
		stun_dur = stun_time
		_start("atordoado")


func stun(time: float, push: Vector3) -> void:
	if dead:
		return
	stun_dur = time
	velocity = _knock(push)
	_start("atordoado")


func _kick_check() -> void:
	if kick_hit or foe == null or foe.dead:
		return
	var d: Vector3 = foe.global_position - global_position
	var dy := absf(d.y)
	d.y = 0.0
	if d.length() <= KICK_RANGE and dy < 1.5 and (d.length() < 0.25 or facing.dot(d.normalized()) > 0.2):
		kick_hit = true
		foe.receive_kick(self)


# Levou voadora. Parry na janela apara igual a soco (e derruba quem veio voando).
func receive_kick(att) -> void:
	if dead:
		return
	if state == "parry" and st <= PARRY_WINDOW:
		events.append("bloqueio")
		_mark(HIT_APAROU, att, false)
		att.velocity = -att.facing * 5.0 + Vector3.UP * 3.0
		att._start("caido")
		att.stomped = false
		att._mark(HIT_REBATIDO, self, false)
		_start("livre")
		parry_cd = 0.15
		return
	if immune > 0.0 or state == "caido":
		return
	var push: Vector3 = att.facing * KICK_PUSH + Vector3.UP * 4.0
	if _guard_covers(att):
		_guard_hit(att, KICK_DMG, push, GUARD_COST_KICK)
		att.velocity = -att.facing * 2.5 + Vector3.UP * 3.0
		return
	events.append("voadora")
	_mark(HIT_VOADORA, att)
	take_hit(KICK_DMG, push, 0.55)
	# quem acerta quica pra tras e cai em pe
	att.velocity = -att.facing * 2.5 + Vector3.UP * 3.0


func _sweep_check() -> void:
	if sweep_hit or foe == null or foe.dead:
		return
	var d: Vector3 = foe.global_position - global_position
	var dy := absf(d.y)
	d.y = 0.0
	if d.length() < SWEEP_REACH and dy < 0.5:
		sweep_hit = true
		foe.trip(self)


func trip(att) -> void:
	if dead or immune > 0.0 or state == "caido" or not is_on_floor():
		return
	events.append("rasteira")
	_mark(HIT_RASTEIRA, att, false)
	stomped = false
	hp = maxf(0.0, hp - SWEEP_DMG)
	velocity = _knock(att.facing * 4.5 + Vector3.UP * 3.0)
	if hp <= 0.0:
		dead = true
		events.append("nocaute")
		_start("ko")
	else:
		_start("caido")
