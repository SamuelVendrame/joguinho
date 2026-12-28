extends Node3D
# Duelo (treino, sem rede): campeonato mata-mata numa ilha, um duelo por vez.
# Voce contra robos. Quem e eliminado vira plateia e joga objeto na ilha.
# Soco, parry e rasteira estao em lutador.gd; o boneco em voluntario.gd.

const LutScript = preload("res://lutador.gd")
const VolScript = preload("res://voluntario.gd")
const Estilo = preload("res://estilo.gd")
const HudScript = preload("res://hud.gd")
const UI = preload("res://ui.gd")

const ISLAND_R := 7.0
const MIN_R := 2.2
const SHRINK_START := 40.0     # a ilha comeca a encolher (s)
const DUEL_TIME := 60.0        # teto do duelo: aqui a ilha ja esta no minimo
const FALL_Y := -3.0
const THROW_CD := 2.0
const SIZES := [2, 4, 8, 16]
const NAMES := ["Jorge", "Marta", "Cleber", "Sueli", "Edson", "Rita", "Valdir", "Neide", "Odair", "Ivone",
	"Gilson", "Dirce", "Nelson", "Zuleica", "Ademir", "Solange", "Lourival", "Marlene"]
const WINGS := [Color(0.24, 0.55, 0.95), Color(0.84, 0.2, 0.42), Color(0.18, 0.66, 0.43), Color(0.56, 0.36, 0.88),
	Color(0.95, 0.76, 0.11), Color(0.1, 0.72, 0.75), Color(0.93, 0.93, 0.9), Color(0.35, 0.38, 0.45)]
const SKINS := [Color(0.94, 0.82, 0.72), Color(0.89, 0.79, 0.68), Color(0.84, 0.67, 0.53), Color(0.79, 0.6, 0.45),
	Color(0.54, 0.35, 0.24), Color(0.36, 0.23, 0.15)]
const HAIRS := [Color(0.11, 0.11, 0.12), Color(0.29, 0.17, 0.09), Color(0.42, 0.29, 0.17), Color(0.7, 0.26, 0.12),
	Color(0.85, 0.7, 0.29), Color(0.73, 0.73, 0.71)]
const STYLES := ["curto", "curto", "comprido", "coque", "careca"]

enum { SETUP, INTRO, FIGHT, RESULT, CHAMP }

var state := SETUP
var state_t := 0.0
var size_i := 2
var entrants: Array = []       # {name, cfg, human, alive, crowd, slot}
var round_list: Array = []
var winners: Array = []
var duel_i := 0
var duel_n := 0
var fa = null
var fb = null
var ia := -1
var ib := -1
var human_i := 0
var fight_t := 0.0
var end_wait := 0.0
var death := {}
var ai := {}
var prev := {"punch": false, "parry": false, "sweep": false}
var thrown: Array = []
var throw_cd := 0.0
var bot_throw := 2.0
var radius := ISLAND_R

var cam: Camera3D
var island_shape: CylinderShape3D
var island_vis: Node3D
var reticle: MeshInstance3D
var crowd_root: Node3D
var l_round: Label
var l_timer: Label
var timer_root: Control
var cards: Array = []          # crachas dos dois lutadores (UI.card)
var banner: Dictionary
var stamp: Dictionary
var sheet: Dictionary
var keys_bar: Control
var keys_mode := ""
var setup_root: Control
var size_boxes: Array = []


func _ready() -> void:
	randomize()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_world()
	_build_hud()
	_show_setup()


func _exit_tree() -> void:
	Engine.time_scale = 1.0


# ---------------------------------------------------------------- mundo

func _build_world() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, -28.0, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	cam = Camera3D.new()
	cam.fov = 46.0
	cam.position = Vector3(0.0, 6.4, 9.6)
	add_child(cam)
	cam.look_at(Vector3(0.0, 0.8, 0.0), Vector3.UP)
	cam.current = true

	# ilha: o chao de verdade e um cilindro que encolhe; o visual acompanha por escala
	var body := StaticBody3D.new()
	add_child(body)
	island_shape = CylinderShape3D.new()
	island_shape.radius = ISLAND_R
	island_shape.height = 1.0
	var cs := CollisionShape3D.new()
	cs.shape = island_shape
	cs.position.y = -0.5
	body.add_child(cs)
	island_vis = Node3D.new()
	add_child(island_vis)
	_cyl(island_vis, ISLAND_R, ISLAND_R, 1.0, Color(0.56, 0.59, 0.64), Vector3(0.0, -0.5, 0.0), Estilo.W_BIG, true)
	_cyl(island_vis, ISLAND_R * 0.86, ISLAND_R * 0.6, 14.0, Color(0.33, 0.35, 0.4), Vector3(0.0, -8.0, 0.0), 0.0, true)
	var ring := TorusMesh.new()
	ring.inner_radius = ISLAND_R - 0.35
	ring.outer_radius = ISLAND_R - 0.05
	var rm := MeshInstance3D.new()
	rm.mesh = ring
	rm.material_override = Estilo.toon(Color(0.95, 0.76, 0.11))
	rm.scale.y = 0.06
	rm.position.y = 0.01
	island_vis.add_child(rm)
	var dot := _cyl(island_vis, 0.5, 0.5, 0.02, Color(0.95, 0.4, 0.11), Vector3(0.0, 0.005, 0.0), 0.0, true)
	dot.name = "Centro"
	# fundo do poco
	_cyl(self, 70.0, 70.0, 1.0, Color(0.12, 0.13, 0.16), Vector3(0.0, -15.0, 0.0), 0.0, true)

	crowd_root = Node3D.new()
	add_child(crowd_root)
	var rt := TorusMesh.new()
	rt.inner_radius = 0.55
	rt.outer_radius = 0.7
	reticle = MeshInstance3D.new()
	reticle.mesh = rt
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.9, 0.15, 0.1)
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	reticle.material_override = rmat
	reticle.scale.y = 0.1
	reticle.visible = false
	add_child(reticle)


func _cyl(parent: Node3D, r_top: float, r_bottom: float, h: float, col: Color, pos: Vector3, outline_w: float, shadows: bool) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r_top
	mesh.bottom_radius = r_bottom
	mesh.height = h
	mesh.radial_segments = 14 if maxf(r_top, r_bottom) < 1.0 else 40
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Estilo.toon(col, shadows)
	mi.position = pos
	parent.add_child(mi)
	if outline_w > 0.0:
		Estilo.outline(mi, outline_w)
	return mi


# ---------------------------------------------------------------- tela

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	UI.hazard(layer, Vector2(0.0, 0.0), Vector2(1280.0, 8.0))
	cards.append(UI.card(layer, Vector2(28.0, 26.0), Vector2(390.0, 70.0), "", UI.ORANGE, true, false))
	cards.append(UI.card(layer, Vector2(862.0, 26.0), Vector2(390.0, 70.0), "", UI.ORANGE, true, true))
	l_round = UI.chip(layer, "", Vector2(440.0, 22.0), Vector2(400.0, 30.0), 18, UI.WARN)
	timer_root = Control.new()
	timer_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(timer_root)
	l_timer = UI.chip(timer_root, "", Vector2(590.0, 58.0), Vector2(100.0, 50.0), 36, UI.PAPER)
	sheet = UI.sheet(layer, Vector2(1066.0, 116.0), Vector2(186.0, 420.0), "CHAVE")
	banner = UI.banner(layer, 250.0)
	stamp = UI.stamp(layer, Vector2(640.0, 170.0))
	keys_bar = UI.keys(layer, [])
	# formulario da tela inicial
	setup_root = Control.new()
	setup_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(setup_root)
	UI.panel(setup_root, Vector2(260.0, 150.0), Vector2(760.0, 380.0), "paper")
	UI.hazard(setup_root, Vector2(262.0, 152.0), Vector2(756.0, 10.0))
	UI.text(setup_root, "PROPOSTA 0519  -  EM HOMOLOGACAO", Vector2(290.0, 178.0), Vector2(700.0, 26.0), 17, UI.MUTED)
	UI.text(setup_root, "RESOLUCAO DE CONFLITOS", Vector2(290.0, 196.0), Vector2(700.0, 64.0), 54, UI.INK)
	var d := UI.text(setup_root, "Combate individual em plataforma elevada, um duelo por vez. Quem cair ou zerar a vida e eliminado e passa a jogar objetos da plateia.",
		Vector2(290.0, 262.0), Vector2(700.0, 60.0), 19, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, false)
	UI.wrap_text(d, Vector2(700.0, 60.0))
	UI.text(setup_root, "VOLUNTARIOS", Vector2(290.0, 336.0), Vector2(300.0, 24.0), 16, UI.MUTED)
	for i in SIZES.size():
		var pos := Vector2(290.0 + i * 112.0, 364.0)
		var p := UI.panel(setup_root, pos, Vector2(100.0, 64.0), "line")
		UI.text(setup_root, str(SIZES[i]), pos, Vector2(100.0, 64.0), 38, UI.INK, HORIZONTAL_ALIGNMENT_CENTER)
		UI.text(setup_root, "tecla %d" % (i + 1), pos + Vector2(0.0, 66.0), Vector2(100.0, 20.0), 14, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, false)
		size_boxes.append(p)
	UI.text(setup_root, "Soco ganha da rasteira.  Parry ganha do soco.  Rasteira ganha do parry.", Vector2(290.0, 472.0), Vector2(700.0, 26.0), 17, UI.INK, HORIZONTAL_ALIGNMENT_LEFT, false)


func _say(big: String, sub: String = "", col: Color = UI.INK) -> void:
	UI.set_banner(banner, big, sub, col)


func _keys(mode: String) -> void:
	if mode == keys_mode:
		return
	keys_mode = mode
	var items: Array = []
	match mode:
		"setup":
			items = [["1 2 3 4", "quantos voluntarios"], ["ENTER", "comeca"], ["ESC", "volta pro menu"]]
		"luta":
			items = [["WASD", "anda"], ["CLIQUE ESQ / J", "soco"], ["CLIQUE DIR / K", "parry"], ["SHIFT / L", "rasteira"], ["ESPACO", "pulo"]]
		"fora":
			items = [["CLIQUE", "joga um objeto na ilha"], ["F", "acelera"], ["ESC", "sai"]]
		"espera":
			items = [["", "Aguardando sua vez."], ["F", "acelera os duelos dos outros"], ["ESC", "sai"]]
		"fim":
			items = [["R", "joga de novo"], ["ESC", "volta pro menu"]]
	UI.set_keys(keys_bar, items)


func _hud_fight(on: bool) -> void:
	for c in cards:
		c["root"].visible = on
	timer_root.visible = on


func _show_setup() -> void:
	state = SETUP
	_hud_fight(false)
	UI.set_stamp(stamp, "")
	_say("", "")
	l_round.text = "DUELO  -  TREINO CONTRA ROBOS"
	sheet["root"].visible = false
	setup_root.visible = true
	for i in size_boxes.size():
		var on: bool = i == size_i
		size_boxes[i].add_theme_stylebox_override("panel", UI.box(UI.WARN if on else Color(0, 0, 0, 0), UI.INK, 4 if on else 2, 3))
	_keys("setup")


# ---------------------------------------------------------------- campeonato

func _random_cfg(i: int, detail: bool) -> Dictionary:
	return {
		"skin": SKINS[randi() % SKINS.size()], "hair": HAIRS[randi() % HAIRS.size()], "wing": WINGS[i % WINGS.size()],
		"hair_style": STYLES[randi() % STYLES.size()], "number": "%04d" % (randi() % 10000),
		"mustache": randf() < 0.2, "glasses": randf() < 0.2, "detail": detail,
	}


func _start_tournament() -> void:
	for c in crowd_root.get_children():
		c.queue_free()
	entrants.clear()
	var n: int = SIZES[size_i]
	var names := NAMES.duplicate()
	names.shuffle()
	human_i = randi() % n
	for i in n:
		var cfg := _random_cfg(i, false)
		var nm: String = names[i % names.size()]
		if i == human_i:
			nm = str(HudScript.saved_name())
		cfg["name"] = nm
		# lugar na plateia: arco do lado de la da ilha, em duas fileiras
		var a := deg_to_rad(lerpf(205.0, 335.0, (i + 0.5) / float(n)))
		var rr := 9.6 + (i % 2) * 1.7
		var slot := Vector3(cos(a) * rr, -0.3 + (i % 2) * 0.9, sin(a) * rr)
		_cyl(crowd_root, 0.6, 0.6, 6.0, Color(0.4, 0.42, 0.48), slot + Vector3(0.0, -3.0, 0.0), 0.0, true)
		var m = VolScript.new()
		crowd_root.add_child(m)
		m.build(cfg)
		m.position = slot
		m.rotation.y = atan2(-slot.x, -slot.z)
		entrants.append({"name": nm, "cfg": cfg, "human": i == human_i, "alive": true, "crowd": m, "slot": slot})
	round_list = []
	for i in n:
		round_list.append(i)
	winners = []
	duel_i = 0
	duel_n = 0
	_say("", "")
	UI.set_stamp(stamp, "")
	setup_root.visible = false
	sheet["root"].visible = true
	_next_duel()


func _round_name(count: int) -> String:
	if count <= 2:
		return "FINAL"
	if count <= 4:
		return "SEMIFINAL"
	if count <= 8:
		return "QUARTAS DE FINAL"
	return "OITAVAS DE FINAL"


func _next_duel() -> void:
	if duel_i * 2 >= round_list.size():
		round_list = winners
		winners = []
		duel_i = 0
		if round_list.size() <= 1:
			_champion(round_list[0])
			return
	var a: int = round_list[duel_i * 2]
	if duel_i * 2 + 1 >= round_list.size():
		winners.append(a)      # numero impar: passa direto
		duel_i += 1
		_next_duel()
		return
	var b: int = round_list[duel_i * 2 + 1]
	duel_i += 1
	duel_n += 1
	_start_duel(a, b)


func _start_duel(a: int, b: int) -> void:
	ia = a
	ib = b
	fa = _make_fighter(a, Vector3(-3.0, 0.05, 0.0))
	fb = _make_fighter(b, Vector3(3.0, 0.05, 0.0))
	fa.foe = fb
	fb.foe = fa
	fa.facing = Vector3(1.0, 0.0, 0.0)
	fb.facing = Vector3(-1.0, 0.0, 0.0)
	fa.rotation.y = PI / 2.0
	fb.rotation.y = -PI / 2.0
	ai = {fa: {"cool": 0.6, "parry_in": -1.0, "jump_in": -1.0, "saw": ""}, fb: {"cool": 0.8, "parry_in": -1.0, "jump_in": -1.0, "saw": ""}}
	death = {}
	fight_t = 0.0
	end_wait = 0.0
	radius = ISLAND_R
	_set_radius(radius)
	for t in thrown:
		if is_instance_valid(t["node"]):
			t["node"].queue_free()
	thrown.clear()
	state = INTRO
	state_t = 0.0
	_hud_fight(true)
	var pair := [a, b]
	for k in 2:
		var e = entrants[pair[k]]
		cards[k]["name"].text = str(e["name"]) + ("  (voce)" if e["human"] else "")
		cards[k]["strip"].color = e["cfg"]["wing"]
	l_round.text = "%s  -  DUELO %d" % [_round_name(round_list.size()), duel_n]
	_say("%s  x  %s" % [entrants[a]["name"], entrants[b]["name"]], "Matricula %s contra matricula %s" % [entrants[a]["cfg"]["number"], entrants[b]["cfg"]["number"]])
	var playing: bool = entrants[a]["human"] or entrants[b]["human"]
	if playing:
		Engine.time_scale = 1.0
	_update_list()


func _make_fighter(i: int, pos: Vector3):
	var e = entrants[i]
	e["crowd"].visible = false
	var cfg: Dictionary = e["cfg"].duplicate()
	cfg["detail"] = true
	var f = LutScript.new()
	add_child(f)
	f.setup(cfg)
	f.position = pos
	return f


func _set_radius(r: float) -> void:
	island_shape.radius = r
	island_vis.scale = Vector3(r / ISLAND_R, 1.0, r / ISLAND_R)


func _update_list() -> void:
	var s := ""
	for i in entrants.size():
		var e = entrants[i]
		var mark := "   "
		if i == ia or i == ib:
			mark = ">> "
		elif not e["alive"]:
			mark = "x  "
		s += "%s%s%s\n" % [mark, e["name"], " (voce)" if e["human"] else ""]
	UI.set_sheet(sheet, s)


func _finish(win: int, lose: int) -> void:
	entrants[lose]["alive"] = false
	winners.append(win)
	state = RESULT
	state_t = 0.0
	_say("%s ELIMINADO" % str(entrants[lose]["name"]).to_upper(), "Pena acrescida em 30 dias. %s segue no teste." % entrants[win]["name"], UI.RED)
	_update_list()


func _champion(i: int) -> void:
	state = CHAMP
	state_t = 0.0
	Engine.time_scale = 1.0
	_hud_fight(false)
	reticle.visible = false
	l_round.text = "PROPOSTA 0519  -  RESULTADO"
	UI.set_stamp(stamp, "APROVADO PARA USO NA POPULACAO")
	_say("", "%s venceu a avaliacao.\nPena reduzida em 1 dia. Restam 411 anos." % entrants[i]["name"])
	_keys("fim")
	for e in entrants:
		e["crowd"].visible = true


# ---------------------------------------------------------------- comandos

func _human_cmd() -> Dictionary:
	var mv := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		mv.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		mv.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		mv.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		mv.y += 1.0
	var punch: bool = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_physical_key_pressed(KEY_J)
	var parry: bool = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or Input.is_physical_key_pressed(KEY_K)
	var sweep: bool = Input.is_physical_key_pressed(KEY_SHIFT) or Input.is_physical_key_pressed(KEY_L)
	var out := {"move": mv, "punch": punch and not prev["punch"], "parry": parry and not prev["parry"],
		"sweep": sweep and not prev["sweep"], "jump": Input.is_physical_key_pressed(KEY_SPACE)}
	prev["punch"] = punch
	prev["parry"] = parry
	prev["sweep"] = sweep
	return out


func _bot_cmd(f, delta: float) -> Dictionary:
	var out := {"move": Vector2.ZERO, "punch": false, "parry": false, "sweep": false, "jump": false}
	var foe = f.foe
	var a: Dictionary = ai[f]
	a["cool"] = float(a["cool"]) - delta
	if foe == null or foe.dead:
		return out
	var to: Vector3 = foe.global_position - f.global_position
	to.y = 0.0
	var dist := to.length()
	var dir := Vector2(to.x, to.z)
	if dist > 0.01:
		dir = dir / dist
	# reage ao que o outro comecou a fazer, com um atraso de reflexo
	if foe.state != a["saw"]:
		a["saw"] = foe.state
		if foe.state == "soco" and dist < 2.0 and randf() < 0.4:
			a["parry_in"] = 0.1
		if foe.state == "rasteira" and dist < 3.5 and randf() < 0.4:
			a["jump_in"] = 0.08
	if float(a["parry_in"]) >= 0.0:
		a["parry_in"] = float(a["parry_in"]) - delta
		if float(a["parry_in"]) < 0.0:
			out["parry"] = true
	if float(a["jump_in"]) >= 0.0:
		a["jump_in"] = float(a["jump_in"]) - delta
		if float(a["jump_in"]) < 0.0:
			out["jump"] = true
	# anda ate o outro, sem sair da ilha
	var me := Vector2(f.global_position.x, f.global_position.z)
	var mv := dir if dist > 1.25 else Vector2(-dir.y, dir.x) * 0.5
	var near_edge := me.length() > radius - 1.8
	if near_edge:
		mv = (mv * 0.25 - me.normalized()).normalized()
	out["move"] = mv
	if float(a["cool"]) <= 0.0:
		a["cool"] = randf_range(0.45, 1.1)
		var roll := randf()
		if dist < 1.35 and roll < 0.65:
			out["punch"] = true
		elif dist < 3.0 and roll > 0.7 and not near_edge and (me + dir * 3.0).length() < radius - 0.8:
			out["sweep"] = true
	return out


# ---------------------------------------------------------------- objetos da plateia

func _throw(from: Vector3, to: Vector3) -> void:
	var kind := randi() % 4
	var mesh: Mesh
	var col := Color(0.95, 0.95, 0.93)
	if kind == 0:      # caneca
		var c := CylinderMesh.new()
		c.top_radius = 0.16
		c.bottom_radius = 0.13
		c.height = 0.3
		mesh = c
	elif kind == 1:    # grampeador
		var b := BoxMesh.new()
		b.size = Vector3(0.45, 0.16, 0.14)
		mesh = b
		col = Color(0.2, 0.22, 0.27)
	elif kind == 2:    # cone
		var c2 := CylinderMesh.new()
		c2.top_radius = 0.03
		c2.bottom_radius = 0.22
		c2.height = 0.5
		mesh = c2
		col = Color(0.95, 0.4, 0.11)
	else:              # teclado
		var b2 := BoxMesh.new()
		b2.size = Vector3(0.7, 0.06, 0.26)
		mesh = b2
		col = Color(0.55, 0.57, 0.62)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Estilo.toon(col, false)
	Estilo.outline(mi, Estilo.W_ITEM)
	mi.position = from
	add_child(mi)
	thrown.append({"node": mi, "from": from, "to": to, "t": 0.0, "dur": 0.9, "landed": false})


func _update_thrown(delta: float) -> void:
	var keep: Array = []
	for t in thrown:
		var node: MeshInstance3D = t["node"]
		t["t"] = float(t["t"]) + delta
		var k := float(t["t"]) / float(t["dur"])
		if k < 1.0:
			var from: Vector3 = t["from"]
			var to: Vector3 = t["to"]
			node.position = from.lerp(to, k) + Vector3.UP * sin(k * PI) * 4.0
			node.rotation += Vector3(7.0, 3.0, 5.0) * delta
			keep.append(t)
			continue
		if not t["landed"]:
			t["landed"] = true
			var at: Vector3 = t["to"]
			node.position = at + Vector3.UP * 0.1
			if state == FIGHT:
				for f in [fa, fb]:
					if f == null or f.dead or f.immune > 0.0:
						continue
					var d: Vector3 = f.global_position - at
					d.y = 0.0
					if d.length() < 1.2:
						var away := d.normalized() if d.length() > 0.05 else Vector3(1.0, 0.0, 0.0)
						f.take_hit(4.0, away * 3.5 + Vector3.UP * 2.0, 0.2)
		if float(t["t"]) > float(t["dur"]) + 3.0:
			node.queue_free()
		else:
			keep.append(t)
	thrown = keep


func _mouse_on_island() -> Vector3:
	var mp := get_viewport().get_mouse_position()
	var o := cam.project_ray_origin(mp)
	var d := cam.project_ray_normal(mp)
	if absf(d.y) < 0.001:
		return Vector3.ZERO
	var p := o + d * (-o.y / d.y)
	var flat := Vector2(p.x, p.z)
	if flat.length() > ISLAND_R:
		flat = flat.normalized() * ISLAND_R
	return Vector3(flat.x, 0.0, flat.y)


func _human_out() -> bool:
	return entrants.size() > 0 and not entrants[human_i]["alive"]


# ---------------------------------------------------------------- laco

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.physical_keycode
		if key == KEY_ESCAPE:
			Engine.time_scale = 1.0
			get_tree().change_scene_to_file("res://main.tscn")
			return
		if state == SETUP:
			if key >= KEY_1 and key <= KEY_4:
				size_i = key - KEY_1
				_show_setup()
			elif key == KEY_ENTER or key == KEY_KP_ENTER:
				_start_tournament()
		elif state == CHAMP and key == KEY_R:
			_show_setup()
		elif key == KEY_F and (state == FIGHT or state == INTRO or state == RESULT):
			var playing: bool = ia >= 0 and (entrants[ia]["human"] or entrants[ib]["human"])
			if not playing:
				Engine.time_scale = 1.0 if Engine.time_scale > 1.0 else 3.0
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if state == FIGHT and _human_out() and throw_cd <= 0.0:
			throw_cd = THROW_CD
			var from: Vector3 = entrants[human_i]["slot"] + Vector3.UP * 1.9
			_throw(from, _mouse_on_island())


func _physics_process(delta: float) -> void:
	state_t += delta
	throw_cd = maxf(0.0, throw_cd - delta)
	_update_thrown(delta)
	_animate_crowd(delta)
	match state:
		INTRO:
			fa.model.animate(delta, "parado")
			fb.model.animate(delta, "parado")
			if state_t > 2.0:
				state = FIGHT
				_say("", "")
		FIGHT:
			_fight(delta)
		RESULT:
			for f in [fa, fb]:
				if f != null:
					f.cmd = {"move": Vector2.ZERO, "punch": false, "parry": false, "sweep": false, "jump": false}
					f.step(delta)
			if state_t > 2.6:
				fa.queue_free()
				fb.queue_free()
				fa = null
				fb = null
				entrants[ia]["crowd"].visible = true
				entrants[ib]["crowd"].visible = true
				ia = -1
				ib = -1
				_say("", "")
				_next_duel()
	_update_hud()


func _fight(delta: float) -> void:
	fight_t += delta
	# a ilha encolhe: de SHRINK_START ate DUEL_TIME vai ao minimo; depois continua ate quase sumir
	var r := ISLAND_R
	if fight_t > DUEL_TIME:
		r = maxf(0.6, MIN_R - (fight_t - DUEL_TIME) * 0.12)
	elif fight_t > SHRINK_START:
		r = lerpf(ISLAND_R, MIN_R, (fight_t - SHRINK_START) / (DUEL_TIME - SHRINK_START))
	radius = r
	_set_radius(r)
	fa.cmd = _human_cmd() if entrants[ia]["human"] else _bot_cmd(fa, delta)
	fb.cmd = _human_cmd() if entrants[ib]["human"] else _bot_cmd(fb, delta)
	fa.step(delta)
	fb.step(delta)
	for f in [fa, fb]:
		f.events.clear()
		if f.global_position.y < FALL_Y and not f.dead:
			f.dead = true
			f.state = "ko"
		if f.dead and not death.has(f):
			death[f] = fight_t
	# plateia eliminada joga objeto de vez em quando
	bot_throw -= delta
	if bot_throw <= 0.0:
		bot_throw = randf_range(1.4, 2.8)
		var outs: Array = []
		for i in entrants.size():
			if not entrants[i]["alive"] and not entrants[i]["human"]:
				outs.append(i)
		if outs.size() > 0:
			var who: int = outs[randi() % outs.size()]
			var target = fa if randf() < 0.5 else fb
			var jit := Vector3(randf_range(-1.6, 1.6), 0.0, randf_range(-1.6, 1.6))
			var from: Vector3 = entrants[who]["slot"] + Vector3.UP * 1.9
			var to: Vector3 = target.global_position + jit
			to.y = 0.0
			_throw(from, to)
	if fa.dead or fb.dead:
		end_wait += delta
		if end_wait > 1.3:
			var a_lost: bool = fa.dead
			if fa.dead and fb.dead:
				a_lost = float(death[fa]) <= float(death[fb])
			if a_lost:
				_finish(ib, ia)
			else:
				_finish(ia, ib)


func _animate_crowd(delta: float) -> void:
	for i in entrants.size():
		var e = entrants[i]
		var m = e["crowd"]
		if not m.visible:
			continue
		if state == CHAMP:
			m.animate(delta, "torcida" if e["alive"] else "triste")
		elif not e["alive"]:
			m.animate(delta, "triste")
		elif state == FIGHT:
			m.animate(delta, "torcida")
		else:
			m.animate(delta, "parado")


func _update_hud() -> void:
	if fa != null and fb != null:
		var fs := [fa, fb]
		for i in 2:
			var hp: float = fs[i].hp
			UI.set_bar(cards[i]["bar"], hp / 100.0, UI.GREEN if hp > 35.0 else UI.RED)
		if state == FIGHT:
			var left := maxf(0.0, DUEL_TIME - fight_t)
			l_timer.text = "%d" % int(ceil(left))
			l_timer.add_theme_color_override("font_color", UI.PAPER if fight_t < SHRINK_START else UI.RED)
	if state == SETUP or state == CHAMP:
		return
	var out := _human_out()
	reticle.visible = out and state == FIGHT
	if reticle.visible:
		reticle.position = _mouse_on_island() + Vector3.UP * 0.03
	var playing: bool = ia >= 0 and (entrants[ia]["human"] or entrants[ib]["human"])
	if playing:
		_keys("luta")
	elif out:
		_keys("fora")
	else:
		_keys("espera")


func _process(_delta: float) -> void:
	var mid := Vector3.ZERO
	if fa != null and fb != null:
		mid = (fa.global_position + fb.global_position) * 0.5
		mid.y = clampf(mid.y, 0.0, 2.0)
	var want := mid * 0.6 + Vector3(0.0, 6.4, 9.6)
	cam.position = cam.position.lerp(want, 0.06)
	cam.look_at(mid * 0.75 + Vector3(0.0, 0.9, 0.0), Vector3.UP)
