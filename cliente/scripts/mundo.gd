# Mundo 3D: desenha o mapa e os jogadores, lê o teclado e manda as intenções
# de movimento ao servidor.
#
# "Previsão": para o jogo não parecer travado, o seu personagem anda na hora
# em que você aperta a tecla, usando a MESMA regra do servidor. Quando chega a
# posição oficial do servidor, o cliente corrige suavemente. Se alguém
# adulterar o cliente para andar mais rápido, o servidor simplesmente puxa o
# personagem de volta.
extends Node3D

signal sair

const VELOCIDADE := 5.0  # igual ao servidor
const RAIO := 0.4        # igual ao servidor
const CORES := {
	"guerreiro": Color(0.72, 0.2, 0.17),
	"mago": Color(0.24, 0.38, 0.85),
	"sacerdote": Color(0.95, 0.9, 0.72),
}
const NOMES_CLASSE := {"guerreiro": "Guerreiro", "mago": "Mago", "sacerdote": "Sacerdote"}

var mapa: Dictionary
var limite := 40.0
var obstaculos: Array = []
var meu_id := 0
var meus_dados: Dictionary
var meu_no: Node3D
var pos_servidor := Vector3.ZERO
var outros := {}  # id -> {"no": Node3D, "alvo": Vector3, "rot": float}
var total_online := 1

var camera: Camera3D
var yaw := 0.5
var pitch := 0.8
var distancia := 13.0
var girando := false

var ultima_dir := Vector2.ZERO
var tempo_envio := 0.0
var tempo_ping := 0.0
var dir_auto := Vector2.ZERO  # usado só no teste automático
var info: Label

var _materiais := {}


func iniciar(m: Dictionary, id: int, pos: Vector3, dados: Dictionary) -> void:
	mapa = m
	limite = float(m.get("limite", 40))
	obstaculos = m.get("obstaculos", [])
	meu_id = id
	meus_dados = dados
	pos_servidor = pos
	_cenario()
	meu_no = _criar_boneco(dados["nome"], dados["classe"], true)
	meu_no.position = pos
	camera = Camera3D.new()
	camera.fov = 60
	camera.far = 300
	add_child(camera)
	camera.current = true
	_hud()


# ---------- desenho ----------

func _material(cor: Color) -> StandardMaterial3D:
	if _materiais.has(cor):
		return _materiais[cor]
	var m := StandardMaterial3D.new()
	m.albedo_color = cor
	m.roughness = 0.9
	_materiais[cor] = m
	return m


func _peca(mesh: Mesh, pos: Vector3, cor: Color, pai: Node3D = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = _material(cor)
	pai.add_child(mi)
	return mi


func _caixa(tam: Vector3, pos: Vector3, cor: Color, pai: Node3D = self) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = tam
	return _peca(b, pos, cor, pai)


func _cilindro(r_topo: float, r_base: float, altura: float, pos: Vector3, cor: Color, pai: Node3D = self) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r_topo
	c.bottom_radius = r_base
	c.height = altura
	c.radial_segments = 8  # poucos lados = visual low-poly e leve
	c.rings = 1
	return _peca(c, pos, cor, pai)


func _esfera(raio: float, pos: Vector3, cor: Color, pai: Node3D = self) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = raio
	s.height = raio * 2
	s.radial_segments = 10
	s.rings = 5
	return _peca(s, pos, cor, pai)


func _cenario() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.56, 0.76, 0.95)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.85, 0.95)
	env.ambient_light_energy = 0.55
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sol := DirectionalLight3D.new()
	sol.rotation_degrees = Vector3(-55, 35, 0)
	sol.light_energy = 1.1
	sol.shadow_enabled = true
	sol.directional_shadow_max_distance = 60
	add_child(sol)

	var chao := PlaneMesh.new()
	chao.size = Vector2(limite * 2 + 40, limite * 2 + 40)
	_peca(chao, Vector3.ZERO, Color(0.42, 0.63, 0.3))
	# Caminhos de terra em cruz
	var terra := Color(0.74, 0.63, 0.45)
	_caixa(Vector3(4, 0.02, limite * 2), Vector3(0, 0.01, 0), terra)
	_caixa(Vector3(limite * 2, 0.02, 4), Vector3(0, 0.011, 0), terra)
	# Cerca nas bordas
	var madeira := Color(0.45, 0.3, 0.18)
	for s in [-1, 1]:
		_caixa(Vector3(limite * 2, 1.0, 0.3), Vector3(0, 0.5, s * limite), madeira)
		_caixa(Vector3(0.3, 1.0, limite * 2), Vector3(s * limite, 0.5, 0), madeira)

	for o in obstaculos:
		var x := float(o["x"])
		var z := float(o["z"])
		var l := float(o["l"])
		var p := float(o["p"])
		match o["tipo"]:
			"casa":
				_caixa(Vector3(l, 2.6, p), Vector3(x, 1.3, z), Color(0.93, 0.86, 0.7))
				var telhado := PrismMesh.new()
				telhado.size = Vector3(l + 0.6, 1.6, p + 0.6)
				_peca(telhado, Vector3(x, 3.4, z), Color(0.65, 0.25, 0.2))
				_caixa(Vector3(1.0, 1.7, 0.1), Vector3(x, 0.85, z + p / 2 + 0.05), madeira)
			"poco":
				_cilindro(l / 2, l / 2, 0.9, Vector3(x, 0.45, z), Color(0.55, 0.55, 0.58))
				_cilindro(l / 2 - 0.2, l / 2 - 0.2, 0.05, Vector3(x, 0.91, z), Color(0.15, 0.3, 0.5))
			"pedra":
				var pedra := _esfera(0.5, Vector3(x, 0.6, z), Color(0.5, 0.5, 0.52))
				pedra.scale = Vector3(l, 1.4, p)
			"arvore":
				_cilindro(0.2, 0.28, 2.0, Vector3(x, 1.0, z), Color(0.4, 0.27, 0.15))
				_cilindro(0.0, 1.6, 2.6, Vector3(x, 3.0, z), Color(0.2, 0.45, 0.22))
				_cilindro(0.0, 1.2, 2.0, Vector3(x, 4.2, z), Color(0.24, 0.52, 0.26))
			_:
				_caixa(Vector3(l, 1.5, p), Vector3(x, 0.75, z), Color.GRAY)


func _criar_boneco(nome: String, classe: String, eu: bool) -> Node3D:
	var raiz := Node3D.new()
	add_child(raiz)
	var cor: Color = CORES.get(classe, Color.GRAY)
	var corpo := CapsuleMesh.new()
	corpo.radius = 0.35
	corpo.height = 1.3
	corpo.radial_segments = 10
	corpo.rings = 3
	_peca(corpo, Vector3(0, 0.65, 0), cor, raiz)
	_esfera(0.26, Vector3(0, 1.55, 0), Color(0.96, 0.8, 0.66), raiz)
	# Olhos virados para a frente (+Z), para ver para onde ele olha
	_caixa(Vector3(0.06, 0.06, 0.04), Vector3(-0.09, 1.6, 0.24), Color(0.1, 0.1, 0.1), raiz)
	_caixa(Vector3(0.06, 0.06, 0.04), Vector3(0.09, 1.6, 0.24), Color(0.1, 0.1, 0.1), raiz)
	match classe:
		"guerreiro":
			_caixa(Vector3(0.08, 1.0, 0.08), Vector3(0.48, 0.95, 0.2), Color(0.8, 0.82, 0.86), raiz)
			_caixa(Vector3(0.3, 0.06, 0.1), Vector3(0.48, 0.5, 0.2), Color(0.5, 0.4, 0.2), raiz)
			_caixa(Vector3(0.08, 0.7, 0.55), Vector3(-0.42, 0.8, 0.1), Color(0.55, 0.38, 0.2), raiz)
		"mago":
			_cilindro(0.04, 0.04, 1.8, Vector3(0.45, 0.9, 0.15), Color(0.4, 0.27, 0.15), raiz)
			_esfera(0.13, Vector3(0.45, 1.85, 0.15), Color(0.3, 0.9, 1.0), raiz)
			_cilindro(0.0, 0.32, 0.55, Vector3(0, 1.95, 0), Color(0.2, 0.25, 0.6), raiz)
		"sacerdote":
			_cilindro(0.035, 0.035, 1.6, Vector3(0.45, 0.8, 0.15), Color(0.85, 0.75, 0.35), raiz)
			_caixa(Vector3(0.3, 0.07, 0.07), Vector3(0.45, 1.5, 0.15), Color(0.95, 0.8, 0.3), raiz)
			_caixa(Vector3(0.07, 0.3, 0.07), Vector3(0.45, 1.55, 0.15), Color(0.95, 0.8, 0.3), raiz)
	var rotulo := Label3D.new()
	rotulo.text = nome
	rotulo.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	rotulo.no_depth_test = true
	rotulo.position = Vector3(0, 2.35, 0)
	rotulo.font_size = 40
	rotulo.pixel_size = 0.006
	rotulo.outline_size = 10
	rotulo.modulate = Color(1, 0.88, 0.3) if eu else Color.WHITE
	raiz.add_child(rotulo)
	return raiz


func _hud() -> void:
	var c := CanvasLayer.new()
	add_child(c)
	info = Label.new()
	info.position = Vector2(16, 12)
	info.add_theme_font_size_override("font_size", 18)
	info.add_theme_color_override("font_outline_color", Color.BLACK)
	info.add_theme_constant_override("outline_size", 6)
	c.add_child(info)
	var ajuda := Label.new()
	ajuda.text = "WASD ou setas: andar   ·   Botão direito + arrastar ou Q/E: girar câmera   ·   Roda do mouse: zoom   ·   Esc: sair"
	ajuda.anchor_top = 1.0
	ajuda.anchor_bottom = 1.0
	ajuda.offset_left = 16
	ajuda.offset_top = -38
	ajuda.offset_bottom = -10
	ajuda.add_theme_color_override("font_outline_color", Color.BLACK)
	ajuda.add_theme_constant_override("outline_size", 6)
	c.add_child(ajuda)


# ---------- regras de movimento (iguais às do servidor) ----------

func _livre(x: float, z: float) -> bool:
	var lim := limite - RAIO
	if x < -lim or x > lim or z < -lim or z > lim:
		return false
	for o in obstaculos:
		var ox := float(o["x"])
		var oz := float(o["z"])
		var ml := float(o["l"]) / 2 + RAIO
		var mp := float(o["p"]) / 2 + RAIO
		if x > ox - ml and x < ox + ml and z > oz - mp and z < oz + mp:
			return false
	return true


func _mover_local(dir: Vector2, delta: float) -> void:
	var p := meu_no.position
	var nx := p.x + dir.x * VELOCIDADE * delta
	var nz := p.z + dir.y * VELOCIDADE * delta
	if _livre(nx, nz):
		p.x = nx
		p.z = nz
	elif _livre(nx, p.z):
		p.x = nx
	elif _livre(p.x, nz):
		p.z = nz
	meu_no.position = p


func _ler_direcao() -> Vector2:
	if dir_auto != Vector2.ZERO:
		return dir_auto
	var frente := 0.0
	var lado := 0.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		frente += 1
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		frente -= 1
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		lado += 1
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		lado -= 1
	# Direção relativa à câmera
	var v := Vector2(-sin(yaw), -cos(yaw)) * frente + Vector2(cos(yaw), -sin(yaw)) * lado
	if v.length() > 1.0:
		v = v.normalized()
	return v


# ---------- a cada quadro ----------

func _process(delta: float) -> void:
	if meu_no == null:
		return
	if Input.is_physical_key_pressed(KEY_Q):
		yaw += 2.0 * delta
	if Input.is_physical_key_pressed(KEY_E):
		yaw -= 2.0 * delta

	var dir := _ler_direcao()
	if dir != Vector2.ZERO:
		_mover_local(dir, delta)
		meu_no.rotation.y = lerp_angle(meu_no.rotation.y, atan2(dir.x, dir.y), 1.0 - exp(-15.0 * delta))

	# Correção pela posição oficial do servidor
	var dif := (pos_servidor - meu_no.position).length()
	if dif > 3.0:
		meu_no.position = pos_servidor
	elif dir == Vector2.ZERO:
		meu_no.position = meu_no.position.lerp(pos_servidor, 1.0 - exp(-8.0 * delta))
	elif dif > 1.0:
		meu_no.position = meu_no.position.lerp(pos_servidor, 1.0 - exp(-4.0 * delta))

	# Envia a intenção (no máximo 10x por segundo)
	tempo_envio += delta
	tempo_ping += delta
	var d := Vector2(snappedf(dir.x, 0.01), snappedf(dir.y, 0.01))
	if tempo_envio >= 0.1 and (d != ultima_dir or (d != Vector2.ZERO and tempo_envio >= 0.5)):
		Rede.enviar({"tipo": "mover", "dx": d.x, "dz": d.y})
		ultima_dir = d
		tempo_envio = 0.0
		tempo_ping = 0.0
	elif tempo_ping > 20.0:
		Rede.enviar({"tipo": "ping"})
		tempo_ping = 0.0

	# Outros jogadores deslizam suavemente até a posição recebida
	var k := 1.0 - exp(-12.0 * delta)
	for id in outros:
		var o: Dictionary = outros[id]
		var no: Node3D = o["no"]
		no.position = no.position.lerp(o["alvo"], k)
		no.rotation.y = lerp_angle(no.rotation.y, o["rot"], k)

	var alvo := meu_no.position + Vector3(0, 1.2, 0)
	camera.position = alvo + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distancia
	camera.look_at(alvo, Vector3.UP)

	info.text = "%s  ·  %s  ·  Nível %d\nVida %d/%d   Mana %d/%d\n%s  ·  Jogadores no mapa: %d  ·  %d FPS" % [
		meus_dados["nome"], NOMES_CLASSE.get(meus_dados["classe"], ""), int(meus_dados["nivel"]),
		int(meus_dados["hp"]), int(meus_dados["hp_max"]), int(meus_dados["mp"]), int(meus_dados["mp_max"]),
		mapa.get("nome", ""), total_online, Engine.get_frames_per_second()]


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_RIGHT:
			girando = e.pressed
		elif e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			distancia = maxf(5.0, distancia - 1.0)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			distancia = minf(25.0, distancia + 1.0)
	elif e is InputEventMouseMotion and girando:
		yaw -= e.relative.x * 0.008
		pitch = clampf(pitch + e.relative.y * 0.006, 0.25, 1.35)
	elif e is InputEventKey and e.pressed and e.physical_keycode == KEY_ESCAPE:
		sair.emit()


# ---------- mensagens do servidor ----------

func aplicar_estado(lista: Array) -> void:
	var vistos := {}
	for j in lista:
		var id := int(j["id"])
		vistos[id] = true
		var pos := Vector3(float(j["x"]), 0, float(j["z"]))
		if id == meu_id:
			pos_servidor = pos
			continue
		if not outros.has(id):
			var no := _criar_boneco(j["nome"], j["classe"], false)
			no.position = pos
			no.rotation.y = float(j["r"])
			outros[id] = {"no": no, "alvo": pos, "rot": float(j["r"])}
		else:
			outros[id]["alvo"] = pos
			outros[id]["rot"] = float(j["r"])
	for id in outros.keys():
		if not vistos.has(id):
			outros[id]["no"].queue_free()
			outros.erase(id)
	total_online = lista.size()
