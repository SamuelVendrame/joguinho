extends Control
# Atualizador: antes de abrir o jogo, baixa do GitHub os arquivos que mudaram
# e grava na propria pasta do jogo. Sem internet, abre a versao que ja esta no PC.
#
# Pular a atualizacao: rodar com "-- noupdate" ou criar um arquivo "dev.txt" na pasta do jogo.

const OWNER := "SamuelVendrame"
const REPO := "joguinho"
const BRANCH := "main"
const DIR := "jogo"            # pasta dentro do repositorio
const TIMEOUT := 8.0           # segundos por download
const GAME_SCENE := "res://main.tscn"

var label: Label
var name_ok := RegEx.new()


func _ready() -> void:
	name_ok.compile("^[a-z0-9_]+\\.(gd|tscn|json)$")
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.09, 0.12)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	label = Label.new()
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 28)
	add_child(label)

	if OS.get_cmdline_user_args().has("noupdate") or FileAccess.file_exists("res://dev.txt"):
		_start()
		return
	_say("CADEIRA GRAND PRIX\nProcurando atualizacao...")
	_update()


func _say(text: String) -> void:
	label.text = text


func _start() -> void:
	get_tree().change_scene_to_file.call_deferred(GAME_SCENE)


func _fail(why: String) -> void:
	_say("CADEIRA GRAND PRIX\n%s\nAbrindo a versao que ja esta no PC..." % why)
	await get_tree().create_timer(1.2).timeout
	_start()


# Faz um GET e devolve [ok, corpo].
func _http_get(url: String, headers: PackedStringArray) -> Array:
	var req := HTTPRequest.new()
	req.timeout = TIMEOUT
	add_child(req)
	var err := req.request(url, headers)
	if err != OK:
		req.queue_free()
		return [false, PackedByteArray()]
	var res: Array = await req.request_completed
	req.queue_free()
	var ok: bool = res[0] == HTTPRequest.RESULT_SUCCESS and res[1] == 200
	return [ok, res[3]]


func _sha256(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


func _update() -> void:
	var ua := PackedStringArray(["User-Agent: CadeiraGrandPrix"])
	# 1) qual e o commit mais novo? (baixar por commit evita pegar arquivo velho do cache)
	var head_h := PackedStringArray(["User-Agent: CadeiraGrandPrix", "Accept: application/vnd.github.sha"])
	var r: Array = await _http_get("https://api.github.com/repos/%s/%s/commits/%s" % [OWNER, REPO, BRANCH], head_h)
	var ref := BRANCH
	if r[0]:
		var body: PackedByteArray = r[1]
		var sha := body.get_string_from_utf8().strip_edges()
		if sha.length() == 40 and sha.is_valid_hex_number():
			ref = sha
	var base := "https://raw.githubusercontent.com/%s/%s/%s/%s/" % [OWNER, REPO, ref, DIR]
	# Para testes: CGP_UPDATE_URL aponta pra outra pasta com manifest.json e os arquivos.
	var override := OS.get_environment("CGP_UPDATE_URL")
	if override != "":
		base = override if override.ends_with("/") else override + "/"

	# 2) lista de arquivos da versao nova
	r = await _http_get(base + "manifest.json", ua)
	if not r[0]:
		_fail("Nao deu pra checar atualizacao (sem internet?).")
		return
	var mbytes: PackedByteArray = r[1]
	var parsed = JSON.parse_string(mbytes.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY or typeof(parsed.get("files")) != TYPE_DICTIONARY:
		_fail("Lista de atualizacao invalida.")
		return
	var files: Dictionary = parsed["files"]
	var version := int(parsed.get("version", 0))

	# 3) o que mudou em relacao ao que esta no PC?
	var todo: Array[String] = []
	for fname in files:
		var f: String = fname
		if name_ok.search(f) == null:
			continue
		var want: String = files[f]
		var have := ""
		if FileAccess.file_exists("res://" + f):
			have = FileAccess.get_sha256("res://" + f)
		if have != want:
			todo.append(f)
	if todo.is_empty():
		_say("CADEIRA GRAND PRIX\nVersao %d, tudo atualizado." % version)
		_save_manifest(mbytes)
		_start()
		return

	# 4) baixa tudo pra memoria, confere, e so entao grava (ou tudo ou nada)
	var fresh := {}
	for i in todo.size():
		var f: String = todo[i]
		_say("CADEIRA GRAND PRIX\nBaixando atualizacao %d (%d de %d)..." % [version, i + 1, todo.size()])
		r = await _http_get(base + f, ua)
		if not r[0]:
			_fail("Falhou ao baixar %s." % f)
			return
		var data: PackedByteArray = r[1]
		if _sha256(data) != files[f]:
			_fail("Arquivo %s veio corrompido." % f)
			return
		fresh[f] = data
	for f in fresh:
		var out := FileAccess.open("res://" + f, FileAccess.WRITE)
		if out == null:
			_fail("Nao consegui gravar %s (pasta protegida?)." % f)
			return
		out.store_buffer(fresh[f])
		out.close()
	_save_manifest(mbytes)
	_say("CADEIRA GRAND PRIX\nAtualizado pra versao %d!" % version)
	await get_tree().create_timer(0.6).timeout
	_start()


func _save_manifest(bytes: PackedByteArray) -> void:
	var out := FileAccess.open("res://manifest.json", FileAccess.WRITE)
	if out != null:
		out.store_buffer(bytes)
		out.close()
