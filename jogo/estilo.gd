extends RefCounted
# Estilo visual do jogo num lugar so: desenho animado = cor chapada (toon) + contorno preto.
#
# Como usar (em qualquer script):
#   const Estilo = preload("res://estilo.gd")
#   mesh.material_override = Estilo.toon(cor)        # material de desenho, proprio da malha
#   Estilo.outline(mesh, Estilo.W_CHAR)              # contorno numa malha (nao mexe na cor)
#   Estilo.outline_tree(no, Estilo.W_ITEM, 0.07)     # contorno em tudo que esta dentro do no
#   Estilo.prop(mesh, Estilo.W_PROP)                 # contorno + sem sombra em cima dela (formas redondas)
#   Estilo.no_outline(mesh)                          # tira o contorno
#
# O contorno e a tecnica do "casco invertido": a mesma malha desenhada de novo, um
# pouco maior, toda preta e so com as faces de tras. Ele entra como material_overlay,
# entao o material_override (a cor) da malha continua intocado.
# Os materiais de contorno sao compartilhados (um por espessura e por tipo de forma).
# Custo: cada malha com contorno e desenhada uma vez a mais (so na tela, nao na sombra).

# ---- Numeros para brincar ----
const INK := Color(0.03, 0.03, 0.05)   # cor do contorno
const BAND := 0.12            # largura da passagem luz/sombra (0 = corte seco, 1 = degrade)
const NEAR_REF := 2.0         # mais perto da camera que isso (m) o contorno afina, pra nao virar tarja na 1a pessoa
const FAR_REF := 6.0          # ate essa distancia (m) o contorno tem a espessura pedida...
const FAR_MAX := 3.5          # ...depois engrossa junto com a distancia (pra linha nao sumir), ate esse tanto de vezes
# Espessuras (metros no mundo, nao dependem da escala do no)
const W_FINE := 0.008         # detalhes pequenos (orelha, nariz)
const W_ITEM := 0.014         # acessorios do boneco
const W_CHAR := 0.018         # boneco, cadeira, extintor, escopeta, pedacos do ragdoll
const W_ICON := 0.035         # icones dos perks e da escopeta na pista
const W_PROP := 0.03          # cones, pinos, caixas soltas
const W_BIG := 0.045          # bolas gigantes, pilares, barreiras, arcos

# Tipo de forma: decide pra que lado cada vertice e empurrado.
const SMOOTH := 0             # pela normal (esfera, capsula, rosca, malha suave)
const BOX := 1                # pelos cantos (caixa): a normal abriria frestas nas quinas
const CYL := 2                # pro lado + pra cima/baixo (cilindro, cone): idem na borda da tampa

const OUTLINE_CODE := "
shader_type spatial;
render_mode unshaded, cull_front, skip_vertex_transform, shadows_disabled;

uniform float width = 0.02;
uniform int mode = 0;
uniform vec3 ink : source_color = vec3(0.0);
uniform float near_ref = 2.0;
uniform float far_ref = 6.0;
uniform float far_max = 3.5;

void vertex() {
	vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	sc = max(sc, vec3(0.0001));
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = distance(wp, CAMERA_POSITION_WORLD);
	float w = width * clamp(d / far_ref, 1.0, far_max) * clamp(d / near_ref, 0.15, 1.0);
	vec3 wn = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	vec3 off = wn * w;
	if (mode == 1) {
		off = mat3(MODEL_MATRIX) * (sign(VERTEX) * w / sc);
	} else if (mode == 2) {
		vec3 dir = vec3(0.0, sign(VERTEX.y), 0.0);
		float l = length(VERTEX.xz);
		if (l > 0.00001) {
			dir.xz = VERTEX.xz / l;
		}
		off = mat3(MODEL_MATRIX) * (dir * w / sc);
	}
	VERTEX = (VIEW_MATRIX * vec4(wp + off, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}

void fragment() {
	ALBEDO = ink;
	// ALPHA escrito de proposito: o contorno entra na fila dos transparentes, que nao
	// faz sombra nem entra nos passes de sombra (senao cada contorno custaria varios
	// desenhos a mais e ainda riscaria sombra serrilhada no vizinho).
	ALPHA = 1.0;
}
"

static var _shader: Shader
static var _cache := {}


# Material de desenho animado: luz em duas faixas (claro/sombra), sem brilho.
# Cada chamada devolve um material NOVO (da pra trocar albedo_color sem afetar os outros).
# receive_shadows = false: a peca continua fazendo sombra no chao, mas nao recebe sombra
# em cima dela. Use em formas redondas (boneco, cone, bola): no toon a sombra projetada
# fica serrilhada bem na virada luz/sombra. Em chao e parede (faces retas) deixe true.
static func toon(col: Color, receive_shadows: bool = true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.disable_receive_shadows = not receive_shadows
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.roughness = BAND     # no modo toon a rugosidade e a largura da faixa de passagem
	m.metallic = 0.0
	m.metallic_specular = 0.0
	return m


# Igual ao toon, mas com brilho proprio (pra coisas que precisam chamar atencao).
static func toon_glow(col: Color, energy: float = 0.4, receive_shadows: bool = false) -> StandardMaterial3D:
	var m := toon(col, receive_shadows)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	return m


# Material do contorno (compartilhado). width em metros; kind = SMOOTH, BOX ou CYL.
static func outline_material(width: float = W_CHAR, kind: int = SMOOTH) -> ShaderMaterial:
	var key := "%d/%.4f" % [kind, width]
	if _cache.has(key):
		return _cache[key]
	if _shader == null:
		_shader = Shader.new()
		_shader.code = OUTLINE_CODE
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("width", width)
	m.set_shader_parameter("mode", kind)
	m.set_shader_parameter("ink", INK)
	m.set_shader_parameter("near_ref", NEAR_REF)
	m.set_shader_parameter("far_ref", FAR_REF)
	m.set_shader_parameter("far_max", FAR_MAX)
	_cache[key] = m
	return m


# Tipo de forma de uma malha (pra escolher como o contorno cresce).
static func kind_of(mesh: Mesh) -> int:
	if mesh is BoxMesh:
		return BOX
	if mesh is CylinderMesh:
		return CYL
	return SMOOTH


# Poe contorno numa malha que ja existe. Nao mexe na cor nem no material dela.
# Devolve a propria malha, pra dar pra encaixar na mesma linha em que ela e criada.
static func outline(mi: MeshInstance3D, width: float = W_CHAR) -> MeshInstance3D:
	if mi == null or mi.mesh == null or width <= 0.0:
		return mi
	mi.material_overlay = outline_material(width, kind_of(mi.mesh))
	return mi


static func no_outline(mi: MeshInstance3D) -> MeshInstance3D:
	if mi != null:
		mi.material_overlay = null
	return mi


# A malha para de receber sombra em cima dela (continua fazendo sombra nos outros).
static func no_self_shadow(mi: MeshInstance3D) -> MeshInstance3D:
	if mi != null and mi.material_override is BaseMaterial3D:
		mi.material_override.disable_receive_shadows = true
	return mi


# Contorno + sem sombra em cima: o pacote pra objetos redondos soltos (cone, pino, bola).
static func prop(mi: MeshInstance3D, width: float = W_PROP) -> MeshInstance3D:
	return outline(no_self_shadow(mi), width)


# Contorno em todas as malhas dentro de "root" (ele incluso).
# Atencao: placa fina COLADA em outra peca (estampa, etiqueta) fica feia com contorno:
# a parte de tras do casco some dentro da peca e sobram riscos soltos. Deixe sem.
# Pula: malhas transparentes ou sem sombreamento (efeitos), malhas cujo maior lado
# e menor que min_size (miudezas nao valem o custo) e nos com meta "sem_contorno".
# clean = true: alem do contorno, nenhuma malha la dentro recebe sombra em cima (ver toon).
static func outline_tree(root: Node, width: float = W_CHAR, min_size: float = 0.0, clean: bool = false) -> void:
	if root is MeshInstance3D:
		if clean:
			no_self_shadow(root)
		if _wants_outline(root, min_size):
			outline(root, width)
	for c in root.get_children():
		outline_tree(c, width, min_size, clean)


static func _wants_outline(mi: MeshInstance3D, min_size: float) -> bool:
	if mi.mesh == null or mi.has_meta("sem_contorno"):
		return false
	var mat := mi.material_override as BaseMaterial3D
	if mat != null:
		if mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			return false
		if mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
			return false
	if min_size > 0.0:
		var s := mi.mesh.get_aabb().size * mi.scale.abs()
		if maxf(s.x, maxf(s.y, s.z)) < min_size:
			return false
	return true
