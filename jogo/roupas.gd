extends RefCounted
# Guarda-roupa do voluntario (o boneco a pe dos minigames): catalogo, codigo compacto,
# sorteio dos robos, arquivo do jogador e a montagem das pecas em cima do boneco pronto.
#
# Uso (const Roupas = preload("res://roupas.gd")):
#   Roupas.apply(vol, cfg)             # no fim do build do voluntario: pendura as pecas de cfg["roupa"]
#   Roupas.veste(cfg, peer, papel)     # HOST, ao montar a lista: poe em cfg a roupa do participante
#   Roupas.recebe(peer, texto)         # HOST: roupa que um cliente mandou (limpa antes de guardar)
#   Roupas.carrega() / Roupas.salva(c) # roupa desta maquina (user://preso.json)
#
# A roupa viaja como um texto de 11 letras minusculas, uma por categoria ('a' = nada / sorteado,
# 'b' = primeiro item...). Vai dentro do cfg que o host ja manda pra todo mundo no net_start,
# entao host e clientes montam bonecos identicos. Nada aqui confia no texto recebido: limpa()
# corta o tamanho e troca qualquer letra fora do catalogo por 'a'.
#
# As pecas sao filhas dos nos do boneco (cabeca, tronco, braco, canela), entao acompanham a
# animacao sozinhas. Nada de Label3D/Sprite: so MeshInstance3D, que o _ghost da primeira pessoa
# ja sabe tratar (viram "so sombra" junto com o corpo).

const Estilo = preload("res://estilo.gd")

const ARQ_PADRAO := "user://preso.json"
static var arq := ARQ_PADRAO        # os testes trocam pra nao pisar no arquivo de verdade

# [id, NOME NA TELA]. A ordem e o formato da rede: so acrescente no FIM de cada lista.
const CATS := [
	{"id": "cabeca", "nome": "CABECA", "itens": [["", "NADA"], ["capacete", "CAPACETE DE OBRA"], ["bone", "BONE DE POSTO"],
		["touca", "TOUCA DE LA"], ["palha", "CHAPEU DE PALHA"], ["cone", "CONE DE TRANSITO"]]},
	{"id": "rosto", "nome": "ROSTO", "itens": [["", "NADA"], ["juliet", "JULIET"], ["grau", "OCULOS DE GRAU"],
		["palhaco", "NARIZ DE PALHACO"], ["queixo", "MASCARA NO QUEIXO"]]},
	{"id": "tronco", "nome": "TRONCO", "itens": [["", "MACACAO"], ["colete", "COLETE DE FISCAL"], ["regata", "MACACAO AMARRADO"],
		["faixa", "FUNCIONARIO DO MES"]]},
	{"id": "pescoco", "nome": "PESCOCO", "itens": [["", "NADA"], ["gravata", "GRAVATA"], ["cracha", "CRACHA GIGANTE"],
		["cordao", "CORDAO DE OURO"]]},
	{"id": "cintura", "nome": "CINTURA", "itens": [["", "NADA"], ["pochete", "POCHETE"], ["sunga", "SUNGA POR CIMA"]]},
	{"id": "pes", "nome": "PES", "itens": [["", "TENIS"], ["chinelo", "CHINELO"], ["meia", "MEIA COM CHINELO"],
		["galocha", "GALOCHA"]]},
	{"id": "extra", "nome": "EXTRA", "itens": [["", "NADA"], ["capa", "CAPA DE LENCOL"], ["algema", "ALGEMA SOLTA"],
		["tornozeleira", "TORNOZELEIRA"]]},
	# daqui pra baixo e o corpo: so vale pra gente (robo continua sorteado pelo minigame)
	{"id": "pele", "nome": "PELE", "itens": [["", "SORTEADA"], ["p1", "TOM 1"], ["p2", "TOM 2"], ["p3", "TOM 3"],
		["p4", "TOM 4"], ["p5", "TOM 5"], ["p6", "TOM 6"]]},
	{"id": "cabelo", "nome": "CABELO", "itens": [["", "SORTEADO"], ["curto", "CURTO"], ["comprido", "COMPRIDO"],
		["coque", "COQUE"], ["careca", "CARECA"]]},
	{"id": "cor", "nome": "COR DO CABELO", "itens": [["", "SORTEADA"], ["preto", "PRETO"], ["castanho", "CASTANHO"],
		["claro", "CASTANHO CLARO"], ["ruivo", "RUIVO"], ["loiro", "LOIRO"], ["grisalho", "GRISALHO"], ["rosa", "ROSA"]]},
	{"id": "bigode", "nome": "BIGODE", "itens": [["", "SEM"], ["sim", "COM"]]},
]
const N_ROUPA := 7                  # as primeiras categorias sao roupa (robos sorteiam); o resto e corpo
const CHANCE := [0.42, 0.2, 0.32, 0.25, 0.16, 0.3, 0.22]      # chance de um robo usar algo em cada categoria
const PELES := [Color(0.94, 0.82, 0.72), Color(0.89, 0.79, 0.68), Color(0.84, 0.67, 0.53), Color(0.79, 0.6, 0.45),
	Color(0.6, 0.42, 0.3), Color(0.42, 0.29, 0.21)]
const CABELOS := [Color(0.11, 0.11, 0.12), Color(0.29, 0.17, 0.09), Color(0.42, 0.29, 0.17), Color(0.7, 0.26, 0.12),
	Color(0.87, 0.72, 0.36), Color(0.62, 0.63, 0.66), Color(0.93, 0.42, 0.66)]

const BRANCO := Color(0.96, 0.95, 0.93)
const PRATA := Color(0.74, 0.77, 0.82)
const OURO := Color(1.0, 0.8, 0.16)
const PRETO := Color(0.14, 0.15, 0.18)
const LIMAO := Color(0.78, 0.95, 0.12)
const PALHA := Color(0.9, 0.76, 0.42)
const VERMELHO := Color(0.85, 0.14, 0.12)

static var _mats := {}              # materiais das pecas, compartilhados entre todos os bonecos
static var _de := {}                # HOST: peer -> roupa que o cliente mandou (ja limpa)


# ================================================================ codigo

static func vazio() -> String:
	return "a".repeat(CATS.size())


# Qualquer coisa -> codigo valido. E o unico portao por onde entra texto de fora (rede, arquivo).
static func limpa(v) -> String:
	var out := ""
	var s: String = v if typeof(v) == TYPE_STRING else ""
	for i in CATS.size():
		var k := 0
		if i < s.length():
			k = s.unicode_at(i) - 97
		var itens: Array = CATS[i]["itens"]
		if k < 0 or k >= itens.size():
			k = 0
		out += char(97 + k)
	return out


static func indice(code: String, cat: int) -> int:
	return limpa(code).unicode_at(cat) - 97


static func com(code: String, cat: int, k: int) -> String:
	var c := limpa(code)
	var itens: Array = CATS[cat]["itens"]
	k = posmod(k, itens.size())
	return c.substr(0, cat) + char(97 + k) + c.substr(cat + 1)


static func item(code: String, cat: int) -> String:
	var itens: Array = CATS[cat]["itens"]
	return str(itens[indice(code, cat)][0])


static func nome_item(code: String, cat: int) -> String:
	var itens: Array = CATS[cat]["itens"]
	return str(itens[indice(code, cat)][1])


# Roupa de robo: so as categorias de roupa, e nem toda categoria (preso pelado de enfeite tambem
# tem que existir, senao ninguem se destaca). Usa o sorteio global, igual ao _random_cfg dos
# minigames: quem sorteia e o host e o resultado vai no cfg.
static func sorteio(rng: RandomNumberGenerator = null) -> String:
	var out := ""
	for i in CATS.size():
		var k := 0
		if i < N_ROUPA:
			var itens: Array = CATS[i]["itens"]
			var r: float = rng.randf() if rng != null else randf()
			var pick: int = rng.randi() if rng != null else randi()
			if r < float(CHANCE[i]):
				k = 1 + pick % (itens.size() - 1)
		out += char(97 + k)
	return out


# Tudo sorteado, inclusive o corpo (botao ALEATORIO da tela).
static func sorteio_completo() -> String:
	var out := ""
	for i in CATS.size():
		var itens: Array = CATS[i]["itens"]
		var k := randi() % itens.size()
		if i < N_ROUPA and randf() < 0.35:
			k = 0
		out += char(97 + k)
	return out


# Resumo curto pra ficha/depuracao: "CAPACETE DE OBRA, GRAVATA".
static func resumo(code: String) -> String:
	var parts: Array[String] = []
	for i in N_ROUPA:
		if indice(code, i) > 0:
			parts.append(nome_item(code, i))
	return ", ".join(parts) if parts.size() > 0 else "SO O MACACAO"


# ================================================================ arquivo e rede

static func carrega() -> String:
	if not FileAccess.file_exists(arq):
		return vazio()
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(arq))
	if typeof(parsed) == TYPE_DICTIONARY:
		return limpa(parsed.get("roupa", ""))
	return vazio()


static func salva(code: String) -> void:
	var f := FileAccess.open(arq, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"roupa": limpa(code)}))
		f.close()


# HOST: guarda a roupa que um cliente mandou. So entra depois de limpa().
static func recebe(peer: int, v) -> void:
	if peer > 1:
		if _de.size() > 64:
			_de.clear()         # sala nao passa de 16; isso so segura lixo acumulado
		_de[peer] = limpa(v)


# HOST (ou jogo sozinho), na hora de montar a lista: decide a roupa do participante e escreve no
# cfg (que e o que viaja pros clientes). peer 0 = robo (sorteio); 1 = esta maquina; outro = o que
# o cliente mandou. papel: no prop hunt o capacete e a marca do auditor, entao auditor nao usa
# nada na cabeca (o capacete dele vem do auditado.gd) e escondido nao pode usar capacete.
static func veste(cfg: Dictionary, peer: int, papel: String = "") -> void:
	var code := vazio()
	if peer == 0:
		code = sorteio()
	elif peer == 1:
		code = carrega()
	else:
		code = limpa(_de.get(peer, ""))
	if papel == "cacador" or (papel == "escondido" and item(code, 0) == "capacete"):
		code = com(code, 0, 0)
	cfg["roupa"] = code
	if peer != 0:
		corpo(cfg, code)


# Escreve no cfg a parte do corpo escolhida (pele, cabelo, bigode). 'a' deixa o que estava.
static func corpo(cfg: Dictionary, code: String) -> void:
	var p := indice(code, 7)
	if p > 0:
		cfg["skin"] = PELES[p - 1]
	if indice(code, 8) > 0:
		cfg["hair_style"] = item(code, 8)
	var c := indice(code, 9)
	if c > 0:
		cfg["hair"] = CABELOS[c - 1]
	cfg["mustache"] = indice(code, 10) == 1
	cfg["glasses"] = false          # oculos de gente e escolha (categoria ROSTO), nao sorteio


# ================================================================ montagem

static func _mat(col: Color) -> StandardMaterial3D:
	var key := col.to_html()
	if not _mats.has(key):
		_mats[key] = Estilo.toon(col, false)
	return _mats[key]


static func _mi(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, w: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	if w > 0.0:
		Estilo.outline(mi, w)
	return mi


static func _sph(parent: Node3D, r: float, mat: Material, pos: Vector3, scl: Vector3 = Vector3.ONE, w: float = Estilo.W_ITEM) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = r
	mesh.height = r * 2.0
	mesh.radial_segments = 10 if r < 0.07 else 14
	mesh.rings = 5 if r < 0.07 else 7
	var mi := _mi(parent, mesh, mat, pos, w)
	mi.scale = scl
	return mi


# meia esfera com a boca pra baixo (base em y = 0)
static func _dome(parent: Node3D, r: float, mat: Material, pos: Vector3, scl: Vector3 = Vector3.ONE, w: float = Estilo.W_ITEM) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = r
	mesh.height = r
	mesh.is_hemisphere = true
	mesh.radial_segments = 14
	mesh.rings = 5
	var mi := _mi(parent, mesh, mat, pos, w)
	mi.scale = scl
	return mi


static func _cyl(parent: Node3D, r_top: float, r_bottom: float, h: float, mat: Material, pos: Vector3, w: float = Estilo.W_ITEM, seg: int = 12) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r_top
	mesh.bottom_radius = r_bottom
	mesh.height = h
	mesh.radial_segments = seg
	mesh.rings = 1
	return _mi(parent, mesh, mat, pos, w)


static func _box(parent: Node3D, size: Vector3, mat: Material, pos: Vector3, w: float = 0.0) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mi(parent, mesh, mat, pos, w)


static func _tor(parent: Node3D, r_in: float, r_out: float, mat: Material, pos: Vector3, w: float = Estilo.W_FINE, seg: int = 14) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = r_in
	mesh.outer_radius = r_out
	mesh.rings = seg
	mesh.ring_segments = 6
	return _mi(parent, mesh, mat, pos, w)


static func _node(parent: Node3D, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	n.rotation = rot
	parent.add_child(n)
	return n


# Pendura no boneco ja montado as pecas de cfg["roupa"]. Chamado no fim do build do voluntario.
# detail = false (plateia): so o que muda a silhueta, com menos malhas.
static func apply(vol, cfg: Dictionary) -> void:
	var raw = cfg.get("roupa", "")
	if typeof(raw) != TYPE_STRING or raw == "":
		return
	var code := limpa(raw)
	if code == vazio():
		return
	var d: bool = vol.detail
	var tronco := item(code, 2)
	match tronco:
		"colete":
			_colete(vol, d)
		"regata":
			_regata(vol, d)
		"faixa":
			_faixa(vol, d)
	# o que fica no peito vai um pouco mais pra frente quando tem colete por baixo
	var peito := _node(vol.body, Vector3(0.0, 0.0, 0.022 if tronco == "colete" else 0.0))
	match item(code, 3):
		"gravata":
			_gravata(vol, peito, d)
		"cracha":
			_cracha(vol, peito, d)
		"cordao":
			_cordao(peito, d)
	match item(code, 4):
		"pochete":
			_pochete(vol, d)
		"sunga":
			_sunga(vol, d)
	var pes := item(code, 5)
	if pes != "":
		for i in 2:
			_pe(vol, i, pes, d)
	match item(code, 6):
		"capa":
			_capa(vol, d)
		"algema":
			if d:
				_algema(vol)
		"tornozeleira":
			if d:
				_tornozeleira(vol)
	var cab := item(code, 0)
	if cab != "":
		_chapeu(vol, cab, d)
	var rosto := item(code, 1)
	if rosto != "":
		_rosto(vol, rosto, d)


# ---------------------------------------------------------------- cabeca

static func _chapeu(vol, kind: String, d: bool) -> void:
	var hair_mat: Material = vol._m["hair"]
	for c in vol.head.get_children():
		var mi := c as MeshInstance3D
		# o coque atravessaria qualquer chapeu; o resto do cabelo fica (aparece por baixo da aba)
		if mi != null and mi.material_override == hair_mat and mi.position.y > 0.2:
			mi.visible = false
	# o chapeu senta acima dos olhos (que sao enormes) e tomba um pouco pra tras
	var n := _node(vol.head, Vector3(0.0, 0.085, -0.004), Vector3(-0.2, 0.0, 0.0))
	var wing: Material = vol._m["wing"]
	match kind:
		"capacete":
			_dome(n, 0.208, _mat(BRANCO), Vector3.ZERO, Vector3(1.0, 0.86, 1.06))
			var aba := _cyl(n, 0.218, 0.226, 0.02, _mat(BRANCO), Vector3(0.0, 0.006, 0.03))
			aba.scale.z = 1.16
			if d:
				_sph(n, 0.2, wing, Vector3(0.0, 0.1, 0.0), Vector3(0.2, 0.46, 1.02), 0.0)
		"bone":
			_dome(n, 0.206, _mat(BRANCO), Vector3.ZERO, Vector3(1.0, 0.8, 1.04))
			_sph(n, 0.13, wing, Vector3(0.0, 0.012, 0.22), Vector3(1.05, 0.13, 1.0))
			if d:
				_sph(n, 0.028, wing, Vector3(0.0, 0.166, 0.0), Vector3(1.0, 0.5, 1.0), 0.0)
				# frente do bone de posto: um retangulo da cor da ala
				var fr := _sph(n, 0.1, wing, Vector3(0.0, 0.075, 0.148), Vector3(1.0, 0.55, 0.42), 0.0)
				fr.rotation.x = -0.5
		"touca":
			_dome(n, 0.207, wing, Vector3.ZERO, Vector3(1.0, 0.98, 1.04))
			_cyl(n, 0.214, 0.214, 0.06, _mat(BRANCO), Vector3(0.0, 0.02, 0.0))
			_sph(n, 0.058, _mat(BRANCO), Vector3(0.0, 0.225, 0.0))
		"palha":
			_cyl(n, 0.3, 0.3, 0.016, _mat(PALHA), Vector3(0.0, 0.02, 0.0))
			_cyl(n, 0.15, 0.19, 0.15, _mat(PALHA), Vector3(0.0, 0.095, 0.0))
			if d:
				_cyl(n, 0.186, 0.194, 0.032, _mat(VERMELHO), Vector3(0.0, 0.048, 0.0), 0.0)
		"cone":
			# cone enfiado torto na cabeca
			n.rotation = Vector3(-0.16, 0.0, 0.12)
			var laranja := _mat(Color(0.96, 0.3, 0.1))
			_cyl(n, 0.028, 0.2, 0.42, laranja, Vector3(0.0, 0.2, 0.0))
			_box(n, Vector3(0.44, 0.02, 0.44), laranja, Vector3(0.0, 0.0, 0.0), Estilo.W_ITEM)
			_cyl(n, 0.098, 0.136, 0.09, _mat(BRANCO), Vector3(0.0, 0.2, 0.0), 0.0)


# ---------------------------------------------------------------- rosto

static func _rosto(vol, kind: String, d: bool) -> void:
	# oculos sorteados pelo minigame saem: so um par de oculos por cara
	for c in vol.head.get_children():
		var mi := c as MeshInstance3D
		if mi != null and mi.mesh is TorusMesh and (kind == "juliet" or kind == "grau"):
			mi.visible = false
	match kind:
		"juliet":
			var lente := _mat(Color(0.16, 0.74, 0.92))
			for s in [-1.0, 1.0]:
				_sph(vol.head, 0.064, lente, Vector3(s * 0.054, 0.045, 0.158), Vector3(1.0, 1.06, 0.46), Estilo.W_FINE)
			if d:
				# armacao: barra em cima das lentes e as hastes ate a orelha
				_box(vol.head, Vector3(0.23, 0.02, 0.022), _mat(PRATA), Vector3(0.0, 0.108, 0.15), Estilo.W_FINE)
				for s in [-1.0, 1.0]:
					_box(vol.head, Vector3(0.012, 0.018, 0.14), _mat(PRATA), Vector3(s * 0.152, 0.085, 0.075))
		"grau":
			for s in [-1.0, 1.0]:
				var g := _tor(vol.head, 0.046, 0.06, vol._m["ink"], Vector3(s * 0.053, 0.045, 0.176), 0.0, 16)
				g.rotation.x = PI / 2.0
		"palhaco":
			_sph(vol.head, 0.036, _mat(VERMELHO), Vector3(0.0, -0.04, 0.172), Vector3.ONE, Estilo.W_FINE)
		"queixo":
			var azul := _mat(Color(0.56, 0.8, 0.93))
			_sph(vol.head, 0.1, azul, Vector3(0.0, -0.168, 0.07), Vector3(1.0, 0.52, 0.95), Estilo.W_FINE)
			if d:
				for s in [-1.0, 1.0]:
					var e := _box(vol.head, Vector3(0.008, 0.19, 0.008), _mat(BRANCO), Vector3(s * 0.13, -0.085, 0.04))
					e.rotation = Vector3(0.42, 0.0, s * 0.32)


# ---------------------------------------------------------------- tronco

# Placa do numero nas costas: sai de baixo do que cobre o tronco.
static func _numero_pra_fora(vol, z: float) -> void:
	for c in vol.body.get_children():
		var mi := c as MeshInstance3D
		if mi != null and mi.mesh is QuadMesh:
			if mi.position.z < 0.0:
				mi.position.z = z
			else:
				mi.visible = false


static func _colete(vol, d: bool) -> void:
	var b: Node3D = vol.body
	var lim := _mat(LIMAO)
	var cap := CapsuleMesh.new()
	cap.radius = 0.204
	cap.height = 0.56
	cap.radial_segments = 14
	cap.rings = 4
	var t := _mi(b, cap, lim, Vector3(0.0, 0.345, 0.0), Estilo.W_ITEM)
	t.scale = Vector3(1.0, 1.0, 0.75)
	_sph(b, 0.236, lim, Vector3(0.0, 0.43, 0.0), Vector3(1.0, 0.72, 0.73))
	_sph(b, 0.213, lim, Vector3(0.0, 0.498, 0.0), Vector3(1.5, 0.45, 0.76))
	# faixas refletivas
	var f1 := _cyl(b, 0.213, 0.21, 0.04, _mat(PRATA), Vector3(0.0, 0.2, 0.0), 0.0)
	f1.scale.z = 0.75
	if d:
		var f2 := _cyl(b, 0.228, 0.222, 0.04, _mat(PRATA), Vector3(0.0, 0.33, 0.0), 0.0)
		f2.scale.z = 0.75
	_numero_pra_fora(vol, -0.181)
	# o que e do macacao e ficaria furando o colete na frente (ziper, golas, adesivo)
	for c in b.get_children():
		var n3 := c as Node3D
		if n3 == null or n3 is MeshInstance3D and (n3 as MeshInstance3D).mesh is QuadMesh:
			continue
		if n3.position.z > 0.12 and n3.position.y > 0.2 and n3.position.y < 0.56 and absf(n3.position.x) < 0.15:
			if not (n3 is MeshInstance3D and (n3 as MeshInstance3D).material_override == lim):
				n3.visible = false


# Macacao amarrado na cintura: a parte de cima vira regata branca, os bracos ficam de fora e as
# mangas viram um no na frente. Troca o material das malhas que o build ja criou.
static func _regata(vol, d: bool) -> void:
	var suit: Material = vol._m["suit"]
	var seam: Material = vol._m["seam"]
	var wing: Material = vol._m["wing"]
	var skin: Material = vol._m["skin"]
	var b: Node3D = vol.body
	for c in b.get_children():
		var mi := c as MeshInstance3D
		if mi == null:
			continue
		if mi.material_override == suit and mi.position.y > 0.1:
			mi.material_override = _mat(BRANCO)
		elif mi.mesh is BoxMesh and mi.position.z > 0.1:
			mi.visible = false      # ziper e golas
	for i in 2:
		for part in [vol.arms[i], vol.elbows[i]]:
			for c in part.get_children():
				var mi := c as MeshInstance3D
				if mi == null:
					continue
				if mi.material_override == suit:
					mi.material_override = skin
				elif mi.material_override == seam or mi.material_override == wing:
					mi.visible = false
	var ring := _cyl(b, 0.214, 0.21, 0.075, suit, Vector3(0.0, 0.125, 0.0))
	ring.scale.z = 0.76
	_sph(b, 0.056, suit, Vector3(0.0, 0.125, 0.168), Vector3(1.1, 0.9, 0.8))
	if d:
		for s in [-1.0, 1.0]:
			var m := _cyl(b, 0.034, 0.044, 0.17, suit, Vector3(s * 0.062, 0.035, 0.172))
			m.rotation = Vector3(-0.12, 0.0, s * 0.42)


static func _faixa(vol, d: bool) -> void:
	# anel deitado na diagonal: do ombro direito ao quadril esquerdo
	var n := _node(vol.body, Vector3(0.0, 0.33, 0.0), Vector3(0.0, 0.0, 0.78))
	var t := _tor(n, 0.262, 0.3, _mat(OURO), Vector3.ZERO, Estilo.W_ITEM, 18)
	t.scale = Vector3(1.0, 3.6, 0.585)
	if d:
		# roseta no quadril, onde a faixa fecha
		var r := _node(vol.body, Vector3(-0.17, 0.15, 0.125), Vector3(PI / 2.0, 0.0, 0.5))
		_cyl(r, 0.06, 0.06, 0.02, _mat(VERMELHO), Vector3.ZERO, Estilo.W_FINE, 10)
		_cyl(r, 0.03, 0.03, 0.026, _mat(OURO), Vector3.ZERO, 0.0, 8)


# ---------------------------------------------------------------- pescoco

static func _gravata(vol, peito: Node3D, d: bool) -> void:
	var red := _mat(VERMELHO)
	var n := _node(peito, Vector3(0.0, 0.565, 0.138))
	_box(n, Vector3(0.075, 0.27, 0.014), red, Vector3(0.0, -0.15, 0.026), Estilo.W_FINE)
	if d:
		_box(n, Vector3(0.06, 0.05, 0.03), red, Vector3(0.0, 0.0, 0.012), Estilo.W_FINE)
		var tip := _box(n, Vector3(0.053, 0.053, 0.014), red, Vector3(0.0, -0.285, 0.026), Estilo.W_FINE)
		tip.rotation.z = PI / 4.0


static func _cracha(vol, peito: Node3D, d: bool) -> void:
	var n := _node(peito, Vector3(0.0, 0.31, 0.168), Vector3(0.07, 0.0, 0.05))
	_box(n, Vector3(0.21, 0.27, 0.016), _mat(BRANCO), Vector3.ZERO, Estilo.W_FINE)
	_box(n, Vector3(0.21, 0.05, 0.02), _mat(Color(0.95, 0.4, 0.11)), Vector3(0.0, 0.11, 0.0))
	if d:
		_box(n, Vector3(0.08, 0.095, 0.006), vol._m["skin"], Vector3(-0.05, 0.015, 0.009))
		for y in [0.04, -0.005]:
			_box(n, Vector3(0.075, 0.012, 0.006), vol._m["ink"], Vector3(0.05, y, 0.009))
		_box(n, Vector3(0.17, 0.03, 0.006), vol._m["ink"], Vector3(0.0, -0.085, 0.009))
		# cordao: duas tiras do pescoco ate o cracha
		for s in [-1.0, 1.0]:
			var c := _box(peito, Vector3(0.016, 0.2, 0.01), vol._m["wing"], Vector3(s * 0.045, 0.5, 0.158))
			c.rotation = Vector3(-0.12, 0.0, s * 0.38)


static func _cordao(peito: Node3D, d: bool) -> void:
	var gold := _mat(OURO)
	# corrente grossa em V (duas barras, como o cordao do cracha: argola fina sumia de longe)
	for s in [-1.0, 1.0]:
		var c := _box(peito, Vector3(0.026, 0.2, 0.018), gold, Vector3(s * 0.05, 0.49, 0.158), Estilo.W_FINE)
		c.rotation = Vector3(-0.1, 0.0, s * 0.45)
	var p := _cyl(peito, 0.062, 0.062, 0.02, gold, Vector3(0.0, 0.37, 0.168), Estilo.W_FINE, 10)
	p.rotation.x = PI / 2.0
	if d:
		# cifrao simplificado: barra em pe e duas deitadas
		var k := _mat(Color(0.5, 0.33, 0.04))
		_box(peito, Vector3(0.014, 0.085, 0.006), k, Vector3(0.0, 0.37, 0.181))
		_box(peito, Vector3(0.052, 0.014, 0.006), k, Vector3(0.0, 0.388, 0.181))
		_box(peito, Vector3(0.052, 0.014, 0.006), k, Vector3(0.0, 0.352, 0.181))


# ---------------------------------------------------------------- cintura

static func _pochete(vol, d: bool) -> void:
	var b: Node3D = vol.body
	var strap := _cyl(b, 0.205, 0.207, 0.036, _mat(PRETO), Vector3(0.0, 0.16, 0.0), 0.0)
	strap.scale.z = 0.74
	var roxo := _mat(Color(0.62, 0.22, 0.8))
	_sph(b, 0.085, roxo, Vector3(0.035, 0.158, 0.168), Vector3(1.35, 0.78, 0.62))
	if d:
		_box(b, Vector3(0.14, 0.012, 0.01), _mat(Color(0.2, 0.95, 0.6)), Vector3(0.035, 0.178, 0.218))


static func _sunga(vol, d: bool) -> void:
	var b: Node3D = vol.body
	_sph(b, 0.2, _mat(Color(0.1, 0.62, 0.32)), Vector3(0.0, 0.0, 0.0), Vector3(1.06, 0.56, 0.8))
	if d:
		var w := _cyl(b, 0.206, 0.212, 0.03, _mat(OURO), Vector3(0.0, 0.092, 0.0), 0.0)
		w.scale.z = 0.76


# ---------------------------------------------------------------- pes

# Troca o tenis (o no criado no build fica escondido) por outro calcado.
static func _pe(vol, i: int, kind: String, d: bool) -> void:
	var j: Node3D = vol.knees[i]
	var s := -1.0 if i == 0 else 1.0
	for c in j.get_children():
		if not (c is MeshInstance3D) and (c as Node3D).position.y < -0.4:
			(c as Node3D).visible = false
	var sh := _node(j, Vector3(0.0, -0.44, 0.05), Vector3(0.0, s * 0.1, 0.0))
	var wing: Material = vol._m["wing"]
	if kind == "galocha":
		var am := _mat(Color(0.98, 0.84, 0.12))
		_cyl(j, 0.082, 0.07, 0.24, am, Vector3(0.0, -0.29, 0.0))
		_sph(sh, 0.078, am, Vector3(0.0, 0.004, 0.012), Vector3(0.88, 0.62, 1.75))
		_sph(sh, 0.07, _mat(PRETO), Vector3(0.0, -0.028, 0.012), Vector3(0.95, 0.15, 1.95), Estilo.W_FINE if d else 0.0)
		return
	var pe_mat: Material = vol._m["skin"]
	if kind == "meia":
		pe_mat = _mat(BRANCO)
		# meiao ate o joelho, com as duas listras de sempre
		_cyl(j, 0.078, 0.064, 0.3, pe_mat, Vector3(0.0, -0.24, 0.0))
		if d:
			_cyl(j, 0.08, 0.078, 0.022, _mat(VERMELHO), Vector3(0.0, -0.125, 0.0), 0.0)
			_cyl(j, 0.078, 0.076, 0.022, _mat(Color(0.16, 0.3, 0.75)), Vector3(0.0, -0.16, 0.0), 0.0)
	else:
		_cyl(j, 0.04, 0.036, 0.06, pe_mat, Vector3(0.0, -0.41, 0.0), Estilo.W_FINE)
	_sph(sh, 0.06, pe_mat, Vector3(0.0, 0.004, 0.005), Vector3(0.84, 0.5, 1.85), Estilo.W_FINE)
	# sola arredondada (esfera achatada): caixa virava um retangulo estranho visto por baixo no chute
	_sph(sh, 0.07, wing, Vector3(0.0, -0.027, 0.008), Vector3(0.9, 0.17, 1.95), Estilo.W_FINE)
	if d:
		# tira em V
		for t in [-1.0, 1.0]:
			var st := _box(sh, Vector3(0.014, 0.012, 0.11), _mat(BRANCO), Vector3(t * 0.026, 0.03, 0.04))
			st.rotation = Vector3(0.0, t * 0.5, 0.0)


# ---------------------------------------------------------------- extra

static func _capa(vol, d: bool) -> void:
	var b: Node3D = vol.body
	var br := _mat(BRANCO)
	var n := _node(b, Vector3(0.0, 0.585, -0.115), Vector3(0.24, 0.0, 0.0))
	# trapezio de pano: um cilindro de poucos lados achatado
	var pano := _cyl(n, 0.18, 0.25, 0.66, br, Vector3(0.0, -0.33, 0.0), Estilo.W_ITEM, 8)
	pano.scale.z = 0.07
	# gola: o lencol dobrado em volta do pescoco, com o no na frente
	var gola := _cyl(b, 0.105, 0.125, 0.05, br, Vector3(0.0, 0.6, 0.0))
	gola.scale.z = 0.9
	_sph(b, 0.04, br, Vector3(0.0, 0.59, 0.118), Vector3(1.3, 0.9, 0.8), Estilo.W_FINE)
	if d:
		var az := _mat(Color(0.45, 0.66, 0.9))
		for y in [-0.2, -0.4]:
			_box(n, Vector3(0.3 + absf(y) * 0.2, 0.03, 0.006), az, Vector3(0.0, y, -0.017))


static func _algema(vol) -> void:
	# no pulso do braco que da o soco: aparece bem na cara do adversario
	var j: Node3D = vol.elbows[1]
	var pr := _mat(PRATA)
	var a := _tor(j, 0.04, 0.066, pr, Vector3(0.0, -0.275, 0.0), Estilo.W_FINE, 12)
	a.scale.y = 1.5
	# corrente dura (tres elos) e a outra argola aberta na ponta
	var x := 0.07
	for k in 3:
		var e := _tor(j, 0.01, 0.026, pr, Vector3(x, -0.3 - k * 0.04, 0.0), 0.0, 8)
		e.rotation = Vector3(PI / 2.0, 0.0 if k % 2 == 0 else PI / 2.0, 0.0)
	var b := _tor(j, 0.036, 0.062, pr, Vector3(x + 0.01, -0.47, 0.0), Estilo.W_FINE, 12)
	b.rotation = Vector3(PI / 2.0, 0.0, 0.3)


static func _tornozeleira(vol) -> void:
	var j: Node3D = vol.knees[0]
	var pt := _mat(PRETO)
	_cyl(j, 0.088, 0.086, 0.045, pt, Vector3(0.0, -0.3, 0.0), Estilo.W_FINE)
	_box(j, Vector3(0.05, 0.085, 0.075), pt, Vector3(-0.1, -0.3, 0.0), Estilo.W_FINE)
	var key := "led"
	if not _mats.has(key):
		_mats[key] = Estilo.toon_glow(Color(0.2, 1.0, 0.4), 1.2)
	_sph(j, 0.014, _mats[key], Vector3(-0.128, -0.28, 0.0), Vector3.ONE, 0.0)
