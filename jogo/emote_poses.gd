extends RefCounted
# Poses dos emotes brasileiros (SAMBA e POMBO). Fica fora do voluntario.gd pra nao brigar com quem
# mexe nas poses de combate: la so tem o preload e um gancho que chama fill() antes do match.
#
# Tudo aqui e funcao continua do relogio do boneco (nada de alternar duas poses paradas): o quadril
# puxa o movimento, o tronco, os bracos e a cabeca seguem com atraso de fase, e os acentos saem de
# senos "apertados" (_snap). O boneco persegue o alvo com um lerp de ~18/s, entao nada aqui passa
# de ~25 rad/s, senao a amplitude some.
#
# Chaves de pose novas que estes emotes usam (declaradas no fim de POSE_KEYS do voluntario.gd):
#   hips_y  = giro do quadril (leva as pernas junto) em torno do eixo de pe
#   head_y  = cabeca vira pro lado          head_z = cabeca tomba pro ombro

const STATES := ["samba", "pombo"]

const SAMBA_HALF := 0.4       # segundos de cada lado do samba (um ciclo esquerda-direita = 0,8 s)
const POMBO_STEP := 0.46      # segundos de cada passo do pombo (uma bicada por passo)


static func has(state: String) -> bool:
	return STATES.has(state)


# seno com as pontas "seguradas": passa rapido pelo meio e demora nos extremos (da o estalo)
static func _snap(x: float, e: float = 0.6) -> float:
	var s := sin(x)
	return signf(s) * pow(absf(s), e)


static func fill(tgt: Dictionary, clock: float, state: String) -> void:
	if state == "samba":
		_samba(tgt, clock)
	elif state == "pombo":
		_pombo(tgt, clock)


# Samba no pe. O que faz alguem reconhecer de longe: joelhos sempre dobrados trocando de vez bem
# rapido (um joelho entra pra frente enquanto o outro segura o peso), quadril girando e caindo pro
# lado da perna solta, tronco quase parado em cima disso, cotovelos dobrados balancando ao contrario
# das pernas e um tremidinho de ombro por cima. A cada quatro compassos os bracos abrem e fecham,
# pra nao ficar um laco de 0,8 s igualzinho.
static func _samba(tgt: Dictionary, clock: float) -> void:
	var ph := clock * PI / SAMBA_HALF
	var s := sin(ph)
	var hip := _snap(ph, 0.55)                     # lado do peso: >0 = perna 1 solta, peso na perna 0
	var late := _snap(ph - 0.7, 0.7)               # tronco e bracos chegam depois do quadril
	var later := sin(ph - 1.3)                     # a cabeca chega por ultimo
	var tri := sin(ph * 3.0 + 0.4)                 # os tres apoios de cada compasso (tremido)
	var f0 := pow(maxf(0.0, -s), 0.6)              # quanto cada perna esta solta (0 = apoiada)
	var f1 := pow(maxf(0.0, s), 0.6)
	var slow := sin(ph * 0.125 - 0.5)              # onda lenta de 6,4 s: abre e fecha os bracos (comeca fechado)
	var open := smoothstep(0.15, 0.85, slow)       # 0 = bracos de passista junto do corpo, 1 = abertos
	# peso: o corpo afunda quando troca de perna e sobe um tico em cima do apoio
	tgt["pivot_y"] = -0.085 + absf(s) * 0.04 + tri * 0.009
	tgt["sway"] = -hip * 0.05                      # quadril vai pro lado do apoio (e cai do outro)
	tgt["pivot_z"] = 0.02 + sin(ph * 2.0 - 0.5) * 0.02
	tgt["hips_y"] = -hip * 0.3                    # o lado da perna solta gira pra frente
	tgt["splay"] = 0.06
	# perna solta: joelho entra pra frente, canela dobra pra tras (calcanhar sobe); a de apoio
	# fica so um pouco dobrada
	tgt["leg0_x"] = 0.1 - f0 * 0.62
	tgt["leg1_x"] = 0.1 - f1 * 0.62
	tgt["knee0"] = 0.34 + f0 * 1.05
	tgt["knee1"] = 0.34 + f1 * 1.05
	# tronco: desfaz o giro e o tombo do quadril (com atraso, e isso que da o rebolado) e treme
	tgt["body_y"] = hip * 0.12 + late * 0.17 + tri * 0.05      # o peito fica quase de frente
	tgt["body_z"] = hip * 0.1 + late * 0.05
	tgt["body_x"] = 0.07 + sin(ph * 2.0) * 0.025
	tgt["head_z"] = -later * 0.11
	tgt["head_y"] = later * 0.1 + slow * 0.22
	tgt["head_x"] = -0.05 - open * 0.1 + sin(ph * 2.0 - 0.9) * 0.04
	# bracos: fechado = cotovelo dobrado serrando ao contrario das pernas, junto do corpo; aberto =
	# bracos de passista (pro lado, abaixo do ombro, antebraco pra cima) empurrando um ombro de cada
	# vez. Nunca reto pro lado: vira aviaozinho.
	var sw := late * 0.42
	var wave := sin(ph * 2.0 - 1.6)                # maos ondulando no dobro do tempo
	tgt["arm0_x"] = lerpf(-0.2 + sw, -0.45 + sw * 0.8, open)
	tgt["arm1_x"] = lerpf(-0.2 - sw, -0.45 - sw * 0.8, open)
	tgt["arm0_z"] = lerpf(-0.55 - maxf(0.0, -late) * 0.14, -1.15 + late * 0.16, open)
	tgt["arm1_z"] = lerpf(0.55 + maxf(0.0, late) * 0.14, 1.15 + late * 0.16, open)
	tgt["elb0"] = lerpf(-1.2 + sw * 0.45, -1.1 - wave * 0.28, open)
	tgt["elb1"] = lerpf(-1.2 - sw * 0.45, -1.1 + wave * 0.28, open)


# Dancinha do pombo (comemoracao de gol): maos recolhidas no peito, cotovelos abertos feito asa
# batendo, peito estufado, e a cabeca bicando pra frente a cada passo enquanto o boneco marcha no
# lugar de joelho alto. De tempos em tempos olha pro lado de supetao, como pombo.
static func _pombo(tgt: Dictionary, clock: float) -> void:
	var ph := clock * PI / POMBO_STEP              # um passo a cada POMBO_STEP
	var s := sin(ph)
	var f0 := pow(maxf(0.0, -s), 0.7)
	var f1 := pow(maxf(0.0, s), 0.7)
	var peck := _snap(ph * 2.0 - 0.3, 0.45)        # bicada: uma por passo, com estalo
	var chest := sin(ph * 2.0 - 0.3 - 0.9)         # o peito vem atras da cabeca
	var flap := sin(ph * 2.0 - 0.3 - 1.7)          # as asas vem atras do peito
	var look := _snap(ph * 0.25, 0.25)             # olhada pro lado: fica, troca de supetao
	var side := _snap(ph - 0.5, 0.7)
	tgt["pivot_y"] = -0.05 + absf(s) * 0.035
	tgt["pivot_z"] = peck * 0.035
	tgt["sway"] = -side * 0.028
	tgt["hips_y"] = -side * 0.1
	tgt["splay"] = 0.07
	# marcha de joelho alto, pe caindo de volta no lugar
	tgt["leg0_x"] = 0.06 - f0 * 0.95
	tgt["leg1_x"] = 0.06 - f1 * 0.95
	tgt["knee0"] = 0.18 + f0 * 1.35
	tgt["knee1"] = 0.18 + f1 * 1.35
	# tronco inclinado, peito estufando; a cabeca vai na frente (queixo pra frente) e recolhe
	tgt["body_x"] = 0.2 + chest * 0.13
	tgt["body_y"] = side * 0.12 + look * 0.1
	tgt["body_z"] = side * 0.05
	tgt["head_x"] = -0.12 + peck * 0.34
	tgt["head_y"] = look * 0.48
	tgt["head_z"] = look * 0.08
	# asas: braco aberto pro lado, antebraco todo dobrado (mao no peito), cotovelo sobe e desce
	var up := 1.12 + flap * 0.3
	tgt["arm0_z"] = -up - f0 * 0.08
	tgt["arm1_z"] = up + f1 * 0.08
	tgt["arm0_x"] = 0.3 + flap * 0.08
	tgt["arm1_x"] = 0.3 + flap * 0.08
	tgt["elb0"] = -2.7 + flap * 0.1
	tgt["elb1"] = -2.7 + flap * 0.1
