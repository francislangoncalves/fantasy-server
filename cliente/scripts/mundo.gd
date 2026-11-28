# Mundo 3D: desenha o mapa, jogadores, mobs e NPCs; lê teclado e mouse e
# manda PEDIDOS ao servidor (andar, atacar, usar skill, falar com NPC).
#
# "Previsão": o seu personagem anda na hora em que você aperta a tecla, com a
# MESMA regra do servidor, e é corrigido suavemente pela posição oficial.
# Vida, dano, XP, itens: tudo vem do servidor; aqui só desenhamos.
extends Node3D

signal sair

const Personagem := preload("res://scripts/personagem.gd")
const Mob := preload("res://scripts/mob.gd")
const Hud := preload("res://scripts/hud.gd")

const VELOCIDADE := 5.0  # igual ao servidor
const RAIO := 0.4        # igual ao servidor
const ALCANCE := {"guerreiro": 2.0, "mago": 18.0, "sacerdote": 15.0}
const RAIO_SKILL := {"explosao_solar": 4.0, "giro_lamina": 4.0, "brado_desafio": 8.0, "circulo_renovacao": 6.0}

var mapa: Dictionary
var limite := 40.0
var obstaculos: Array = []
var zonas: Array = []
var meu_id := 0
var meus_dados: Dictionary
var meu_no: Node3D
var pos_servidor := Vector3.ZERO
var total_online := 1
var morto := false

var jogadores := {}   # id -> Personagem
var info_jog := {}    # id -> último dicionário recebido
var mobs := {}        # id -> Mob
var info_mob := {}
var npcs := {}        # id (texto) -> Personagem
var info_npc := {}
var alvo := 0         # id selecionado (positivo jogador, negativo mob)
var alvo_npc := ""

var hud: CanvasLayer
var camera: Camera3D
var sol: DirectionalLight3D
var ambiente: Environment
var yaw := 0.5
var pitch := 0.8
var distancia := 13.0
var girando := false

var ultima_dir := Vector2.ZERO
var tempo_envio := 0.0
var tempo_ping := 0.0
var dir_auto := Vector2.ZERO  # usado só no teste automático
var _zona_atual := ""
var _mats := {}


func iniciar(m: Dictionary, id: int, pos: Vector3, dados: Dictionary) -> void:
	mapa = m
	limite = float(m.get("limite", 40))
	obstaculos = m.get("obstaculos", [])
	zonas = m.get("zonas", [])
	meu_id = id
	meus_dados = dados
	pos_servidor = pos
	_cenario()
	_criar_npcs()
	meu_no = Personagem.new()
	add_child(meu_no)
	meu_no.configurar(dados["nome"], dados["classe"], true)
	meu_no.position = pos
	camera = Camera3D.new()
	camera.fov = 60
	add_child(camera)
	camera.current = true
	hud = Hud.new()
	add_child(hud)
	hud.configurar(dados)
	hud.sair_do_jogo.connect(func(): sair.emit())
	hud.parar_para_conjurar.connect(_parar)
	hud.mensagem("Bem-vindo a %s! Fale com a Anciã Mirela (tecla T perto dela)." % m.get("nome", "Aurora"), "missao")
	Opcoes.mudou.connect(_aplicar_opcoes)
	_aplicar_opcoes()


# ------------------------------------------------------------------ cenário

func _material(cor: Color) -> StandardMaterial3D:
	if _mats.has(cor):
		return _mats[cor]
	var mt := StandardMaterial3D.new()
	mt.albedo_color = cor
	mt.roughness = 0.9
	_mats[cor] = mt
	return mt


func _peca(mesh: Mesh, pos: Vector3, cor: Color, rot_y := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation.y = rot_y
	mi.material_override = _material(cor)
	add_child(mi)
	return mi


func _caixa(tam: Vector3, pos: Vector3, cor: Color) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = tam
	return _peca(b, pos, cor)


func _cilindro_mesh(r_topo: float, r_base: float, altura: float, lados := 8) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r_topo
	c.bottom_radius = r_base
	c.height = altura
	c.radial_segments = lados
	c.rings = 1
	return c


func _cenario() -> void:
	ambiente = Environment.new()
	ambiente.background_mode = Environment.BG_COLOR
	ambiente.background_color = Color(0.58, 0.77, 0.95)
	ambiente.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	ambiente.ambient_light_color = Color(0.8, 0.85, 0.95)
	ambiente.ambient_light_energy = 0.6
	ambiente.fog_enabled = true
	ambiente.fog_light_color = Color(0.68, 0.8, 0.93)
	ambiente.fog_density = 0.006
	var we := WorldEnvironment.new()
	we.environment = ambiente
	add_child(we)

	sol = DirectionalLight3D.new()
	sol.rotation_degrees = Vector3(-55, 35, 0)
	sol.light_energy = 1.1
	sol.directional_shadow_max_distance = 30
	sol.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(sol)

	var chao := PlaneMesh.new()
	chao.size = Vector2(limite * 2 + 80, limite * 2 + 80)
	var mchao := _peca(chao, Vector3.ZERO, Color(0.42, 0.63, 0.3))
	mchao.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Zonas: um tom de chão diferente para cada região
	for z in zonas:
		var q := PlaneMesh.new()
		q.size = Vector2(float(z.get("l", 10)), float(z.get("p", 10)))
		var cor := Color.from_string(str(z.get("cor", "#6aa84f")), Color(0.42, 0.63, 0.3))
		var mz := _peca(q, Vector3(float(z.get("x", 0)), 0.004, float(z.get("z", 0))), cor)
		mz.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Caminhos de terra em cruz
	var terra := Color(0.74, 0.63, 0.45)
	var c1 := _caixa(Vector3(4, 0.02, limite * 2), Vector3(0, 0.012, 0), terra)
	var c2 := _caixa(Vector3(limite * 2, 0.02, 4), Vector3(0, 0.013, 0), terra)
	c1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Borda do mundo
	var madeira := Color(0.45, 0.3, 0.18)
	for s in [-1, 1]:
		_caixa(Vector3(limite * 2, 1.2, 0.4), Vector3(0, 0.6, s * limite), madeira)
		_caixa(Vector3(0.4, 1.2, limite * 2), Vector3(s * limite, 0.6, 0), madeira)

	var arvores: Array = []
	for o in obstaculos:
		var x := float(o["x"])
		var z := float(o["z"])
		var l := float(o["l"])
		var p := float(o["p"])
		match str(o["tipo"]):
			"casa":
				_caixa(Vector3(l, 2.6, p), Vector3(x, 1.3, z), Color(0.93, 0.86, 0.7))
				var telhado := PrismMesh.new()
				telhado.size = Vector3(l + 0.6, 1.6, p + 0.6)
				_peca(telhado, Vector3(x, 3.4, z), Color(0.65, 0.25, 0.2))
				_caixa(Vector3(1.0, 1.7, 0.1), Vector3(x, 0.85, z + p / 2 + 0.05), madeira)
			"poco":
				_peca(_cilindro_mesh(l / 2, l / 2, 0.9, 10), Vector3(x, 0.45, z), Color(0.55, 0.55, 0.58))
				_peca(_cilindro_mesh(l / 2 - 0.2, l / 2 - 0.2, 0.05, 10), Vector3(x, 0.91, z), Color(0.15, 0.3, 0.5))
			"pedra":
				var s := SphereMesh.new()
				s.radial_segments = 7
				s.rings = 3
				var pedra := _peca(s, Vector3(x, 0.55, z), Color(0.5, 0.5, 0.52))
				pedra.scale = Vector3(l, 1.3, p)
			"arvore":
				arvores.append(o)
			"cerca":
				_caixa(Vector3(l, 1.1, p), Vector3(x, 0.55, z), madeira)
				_caixa(Vector3(l + 0.1, 0.12, p + 0.1), Vector3(x, 1.12, z), madeira.darkened(0.25))
			"ruina":
				var pedra_r := Color(0.6, 0.58, 0.55)
				var semente := absi(int(x * 7.0 + z * 13.0))
				var n := maxi(2, int(l * p / 6.0))
				for i in mini(n, 6):
					var px := x + (fmod(float(semente * (i + 1) * 31), l) - l / 2) * 0.8
					var pz := z + (fmod(float(semente * (i + 3) * 17), p) - p / 2) * 0.8
					var h := 1.0 + fmod(float(semente * (i + 7)), 3.0)
					_caixa(Vector3(0.9, h, 0.9), Vector3(px, h / 2, pz), pedra_r)
				_caixa(Vector3(l, 0.3, p), Vector3(x, 0.15, z), pedra_r.darkened(0.15))
			"altar":
				_caixa(Vector3(l, 0.5, p), Vector3(x, 0.25, z), Color(0.75, 0.73, 0.7))
				_cristal(Vector3(x, 0.5, z))
			_:
				_caixa(Vector3(l, 1.5, p), Vector3(x, 0.75, z), Color.GRAY)
	var altar = mapa.get("altar", null)
	if altar is Dictionary:
		var tem := false
		for o in obstaculos:
			if str(o["tipo"]) == "altar":
				tem = true
		if not tem:
			_cristal(Vector3(float(altar.get("x", 0)), 0, float(altar.get("z", 0))))
	_floresta(arvores)
	_decoracao()


func _cristal(pos: Vector3) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.5, 0.95, 1.0)
	m.emission_enabled = true
	m.emission = Color(0.3, 0.8, 1.0)
	m.emission_energy_multiplier = 1.5
	var mi := MeshInstance3D.new()
	var prisma := _cilindro_mesh(0.0, 0.45, 1.6, 6)
	mi.mesh = prisma
	mi.material_override = m
	mi.position = pos + Vector3(0, 1.8, 0)
	add_child(mi)
	var mi2 := MeshInstance3D.new()
	mi2.mesh = _cilindro_mesh(0.45, 0.0, 0.8, 6)
	mi2.material_override = m
	mi2.position = pos + Vector3(0, 0.6, 0)
	add_child(mi2)
	var tw := mi.create_tween().set_loops()
	tw.tween_property(mi, "rotation:y", TAU, 6.0).from(0.0)


# Árvores repetidas com MultiMesh: centenas de árvores = 3 chamadas de desenho.
func _floresta(arvores: Array) -> void:
	if arvores.is_empty():
		return
	var partes := [
		[_cilindro_mesh(0.2, 0.28, 2.0, 6), Color(0.4, 0.27, 0.15), 1.0],
		[_cilindro_mesh(0.0, 1.6, 2.6, 7), Color(0.2, 0.45, 0.22), 3.0],
		[_cilindro_mesh(0.0, 1.2, 2.0, 7), Color(0.24, 0.52, 0.26), 4.2],
	]
	for parte in partes:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = parte[0]
		mm.instance_count = arvores.size()
		for i in arvores.size():
			var o: Dictionary = arvores[i]
			var esc := clampf(float(o["l"]) / 1.5, 0.7, 1.8)
			var t := Transform3D(Basis().scaled(Vector3.ONE * esc), Vector3(float(o["x"]), parte[2] * esc, float(o["z"])))
			mm.set_instance_transform(i, t)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = _material(parte[1])
		add_child(mmi)


# Tufos de grama e flores (decoração, sem colisão), com distância de visão.
func _decoracao() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var tufo := _cilindro_mesh(0.0, 0.18, 0.35, 4)
	var flor := SphereMesh.new()
	flor.radius = 0.08
	flor.height = 0.16
	flor.radial_segments = 5
	flor.rings = 2
	for item in [[tufo, Color(0.33, 0.55, 0.25), 1400, 0.17], [flor, Color(1, 0.85, 0.35), 300, 0.12], [flor, Color(0.95, 0.55, 0.7), 300, 0.12]]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = item[0]
		mm.instance_count = item[2]
		for i in item[2]:
			var x := rng.randf_range(-limite + 2, limite - 2)
			var z := rng.randf_range(-limite + 2, limite - 2)
			if absf(x) < 2.5 or absf(z) < 2.5:
				x += 6.0
			mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(x, item[3], z)))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = _material(item[1])
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)


func _criar_npcs() -> void:
	for n in mapa.get("npcs", []):
		var id: String = n.get("id", "")
		var p := Personagem.new()
		add_child(p)
		p.configurar(n.get("nome", id), "npc_" + id, false, 0, n.get("papel", ""))
		p.position = Vector3(float(n.get("x", 0)), 0, float(n.get("z", 0)))
		p.rotation.y = atan2(-p.position.x, -p.position.z) if p.position.length() > 0.5 else 0.0
		npcs[id] = p
		info_npc[id] = n


func _aplicar_opcoes() -> void:
	sol.shadow_enabled = Opcoes.sombras
	camera.far = Opcoes.distancia_m() + 25.0
	ambiente.fog_density = {"curta": 0.012, "media": 0.007, "longa": 0.004}.get(Opcoes.distancia, 0.007)


# ------------------------------------------------------------------ movimento

func _parar() -> void:
	if ultima_dir != Vector2.ZERO:
		Rede.enviar({"tipo": "mover", "dx": 0.0, "dz": 0.0})
		ultima_dir = Vector2.ZERO
		tempo_envio = 0.0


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
	if morto or hud.digitando():
		return Vector2.ZERO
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
	var v := Vector2(-sin(yaw), -cos(yaw)) * frente + Vector2(cos(yaw), -sin(yaw)) * lado
	if v.length() > 1.0:
		v = v.normalized()
	return v


# ------------------------------------------------------------------ quadro

func _process(delta: float) -> void:
	if meu_no == null:
		return
	if not hud.digitando():
		if Input.is_physical_key_pressed(KEY_Q):
			yaw += 2.0 * delta
		if Input.is_physical_key_pressed(KEY_E):
			yaw -= 2.0 * delta

	var dir := _ler_direcao()
	if dir != Vector2.ZERO:
		_mover_local(dir, delta)
		meu_no.rotation.y = lerp_angle(meu_no.rotation.y, atan2(dir.x, dir.y), 1.0 - exp(-15.0 * delta))
	elif alvo != 0 and _ent(alvo) != null:
		# Parado e com alvo: vira para ele
		var a: Node3D = _ent(alvo)
		var d := a.position - meu_no.position
		if d.length() > 0.3:
			meu_no.rotation.y = lerp_angle(meu_no.rotation.y, atan2(d.x, d.z), 1.0 - exp(-8.0 * delta))

	var dif := (pos_servidor - meu_no.position).length()
	if dif > 3.0:
		meu_no.position = pos_servidor
	elif dir == Vector2.ZERO:
		meu_no.position = meu_no.position.lerp(pos_servidor, 1.0 - exp(-8.0 * delta))
	elif dif > 1.0:
		meu_no.position = meu_no.position.lerp(pos_servidor, 1.0 - exp(-4.0 * delta))

	tempo_envio += delta
	tempo_ping += delta
	var dr := Vector2(snappedf(dir.x, 0.01), snappedf(dir.y, 0.01))
	if tempo_envio >= 0.1 and (dr != ultima_dir or (dr != Vector2.ZERO and tempo_envio >= 0.5)):
		Rede.enviar({"tipo": "mover", "dx": dr.x, "dz": dr.y})
		ultima_dir = dr
		tempo_envio = 0.0
		tempo_ping = 0.0
	elif tempo_ping > 20.0:
		Rede.enviar({"tipo": "ping"})
		tempo_ping = 0.0

	var k := 1.0 - exp(-12.0 * delta)
	for dic in [jogadores, mobs]:
		for id in dic:
			var no: Node3D = dic[id]
			no.position = no.position.lerp(no.alvo_pos, k)
			no.rotation.y = lerp_angle(no.rotation.y, no.alvo_rot, k)
			no.atualizar_lod(no.position.distance_to(meu_no.position), delta)
	for id in npcs:
		npcs[id].atualizar_lod(npcs[id].position.distance_to(meu_no.position), delta)

	var foco := meu_no.position + Vector3(0, 1.2, 0)
	camera.position = foco + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distancia
	camera.look_at(foco, Vector3.UP)

	hud.atualizar_alvo(_info_alvo())


func _zona() -> String:
	for z in zonas:
		var x := float(z.get("x", 0))
		var zz := float(z.get("z", 0))
		if absf(meu_no.position.x - x) <= float(z.get("l", 0)) / 2 and absf(meu_no.position.z - zz) <= float(z.get("p", 0)) / 2:
			return z.get("nome", "")
	return mapa.get("nome", "")


func _info_alvo() -> Dictionary:
	if alvo == 0:
		return {}
	var no: Node3D = _ent(alvo)
	if no == null:
		return {}
	if alvo < 0:
		var d: Dictionary = info_mob.get(alvo, {})
		var dist: float = no.position.distance_to(meu_no.position) - no.raio
		return {"nome": d.get("n", "?"), "nivel": d.get("nv", 1), "hp": d.get("hp", 0), "hp_max": d.get("hp_max", 1),
			"cat": d.get("cat", ""), "fora": dist > ALCANCE.get(meus_dados.get("classe", ""), 2.0) + 0.5}
	var j: Dictionary = info_jog.get(alvo, {})
	if alvo == meu_id:
		return {"nome": meus_dados.get("nome", ""), "nivel": hud.eu.get("nivel", 1), "hp": hud.eu.get("hp", 0), "hp_max": hud.eu.get("hp_max", 1)}
	return {"nome": j.get("nome", "?"), "nivel": j.get("nivel", 1), "hp": j.get("hp", 0), "hp_max": j.get("hp_max", 1)}


# ------------------------------------------------------------------ entrada

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_RIGHT:
			girando = e.pressed
		elif e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			distancia = maxf(4.0, distancia - 1.0)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			distancia = minf(28.0, distancia + 1.0)
		elif e.button_index == MOUSE_BUTTON_LEFT and e.pressed:
			_clicar(e.position)
	elif e is InputEventMouseMotion and girando:
		yaw -= e.relative.x * 0.008
		pitch = clampf(pitch + e.relative.y * 0.006, 0.2, 1.35)
	elif e is InputEventKey and e.pressed and not e.echo:
		if hud.digitando():
			if e.physical_keycode == KEY_ESCAPE:
				get_viewport().gui_release_focus()
			return
		match e.physical_keycode:
			KEY_ESCAPE:
				if not hud.fechar_janelas():
					if alvo != 0:
						_selecionar(0)
					else:
						hud.alternar("opcoes")
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6:
				hud.usar_skill(e.physical_keycode - KEY_1)
			KEY_Z:
				hud.usar_pocao("pocao_vida")
			KEY_X:
				hud.usar_pocao("pocao_mana")
			KEY_TAB:
				_proximo_mob()
			KEY_F:
				_atacar()
			KEY_T:
				_falar_npc_perto()
			KEY_I:
				hud.alternar("inventario")
			KEY_K:
				hud.alternar("skills")
			KEY_L:
				hud.alternar("missoes")
			KEY_G:
				hud.alternar("grupo")
			KEY_O:
				hud.alternar("opcoes")
		get_viewport().set_input_as_handled()


func _ent(id: int) -> Node3D:
	if id == meu_id:
		return meu_no
	if id > 0:
		return jogadores.get(id, null)
	return mobs.get(id, null)


func _selecionar(id: int) -> void:
	var antigo := _ent(alvo) if alvo != 0 else null
	if antigo:
		antigo.selecionar(false)
	alvo = id
	hud.alvo_id = id
	var novo := _ent(id) if id != 0 else null
	if novo:
		novo.selecionar(true)


func _clicar(pos_tela: Vector2) -> void:
	var melhor_d := 50.0
	var melhor_id := 0
	var melhor_npc := ""
	for dic in [mobs, jogadores]:
		for id in dic:
			var no: Node3D = dic[id]
			if not no.visible or (id < 0 and no.morto):
				continue
			var p := no.position + Vector3(0, 0.9, 0)
			if camera.is_position_behind(p):
				continue
			var d := camera.unproject_position(p).distance_to(pos_tela)
			if d < melhor_d:
				melhor_d = d
				melhor_id = id
				melhor_npc = ""
	for id in npcs:
		var p: Vector3 = npcs[id].position + Vector3(0, 1.0, 0)
		if camera.is_position_behind(p):
			continue
		var d := camera.unproject_position(p).distance_to(pos_tela)
		if d < melhor_d:
			melhor_d = d
			melhor_npc = id
			melhor_id = 0
	if melhor_npc != "":
		_falar_npc(melhor_npc)
		return
	if melhor_id == 0:
		# Clique no próprio personagem seleciona você (útil para curas)
		if camera.unproject_position(meu_no.position + Vector3(0, 0.9, 0)).distance_to(pos_tela) < 40:
			_selecionar(meu_id)
		return
	if melhor_id == alvo and melhor_id < 0:
		_atacar()
	else:
		_selecionar(melhor_id)


func _proximo_mob() -> void:
	var candidatos: Array = []
	for id in mobs:
		var no: Node3D = mobs[id]
		if no.morto or not no.visible:
			continue
		var d := no.position.distance_to(meu_no.position)
		if d < 30.0:
			candidatos.append([d, id])
	if candidatos.is_empty():
		return
	candidatos.sort()
	var idx := 0
	for i in candidatos.size():
		if candidatos[i][1] == alvo:
			idx = (i + 1) % candidatos.size()
	_selecionar(candidatos[idx][1])


func _atacar() -> void:
	if alvo >= 0:
		hud.mensagem("Selecione um monstro (clique nele ou aperte Tab).", "erro")
		return
	Rede.enviar({"tipo": "atacar", "alvo": alvo})


func _falar_npc(id: String) -> void:
	if npcs[id].position.distance_to(meu_no.position) > 4.5:
		hud.mensagem("Chegue mais perto de %s para conversar." % info_npc[id].get("nome", id), "erro")
		return
	Rede.enviar({"tipo": "falar_npc", "npc": id})


func _falar_npc_perto() -> void:
	var perto := ""
	var menor := 4.5
	for id in npcs:
		var d: float = npcs[id].position.distance_to(meu_no.position)
		if d < menor:
			menor = d
			perto = id
	if perto == "":
		hud.mensagem("Não há ninguém perto para conversar.", "erro")
	else:
		_falar_npc(perto)


# ------------------------------------------------------------------ servidor

func aplicar_estado(d: Dictionary) -> void:
	var vistos := {}
	for j in d.get("jogadores", []):
		var id := int(j["id"])
		vistos[id] = true
		var pos := Vector3(float(j["x"]), 0, float(j["z"]))
		if id == meu_id:
			pos_servidor = pos
			continue
		info_jog[id] = j
		var no = jogadores.get(id, null)
		if no == null:
			no = Personagem.new()
			add_child(no)
			no.configurar(j.get("nome", "?"), j.get("classe", ""), false, int(j.get("nivel", 1)))
			no.position = pos
			no.rotation.y = float(j.get("r", 0))
			jogadores[id] = no
		no.alvo_pos = pos
		no.alvo_rot = float(j.get("r", 0))
		no.definir_nome(j.get("nome", "?"), int(j.get("nivel", 1)))
		no.definir_vida(int(j.get("hp", 1)), int(j.get("hp_max", 1)), j.get("morto", false))
	for id in jogadores.keys():
		if not vistos.has(id):
			if id == alvo:
				_selecionar(0)
			jogadores[id].queue_free()
			jogadores.erase(id)
			info_jog.erase(id)

	var mvistos := {}
	for m in d.get("mobs", []):
		var id := int(m["id"])
		mvistos[id] = true
		info_mob[id] = m
		var pos := Vector3(float(m["x"]), 0, float(m["z"]))
		var no = mobs.get(id, null)
		if no == null:
			no = Mob.new()
			add_child(no)
			no.configurar(m)
			no.position = pos
			no.rotation.y = float(m.get("r", 0))
			mobs[id] = no
		no.alvo_pos = pos
		no.alvo_rot = float(m.get("r", 0))
		no.definir_vida(int(m.get("hp", 1)), int(m.get("hp_max", 1)), m.get("morto", false))
	for id in mobs.keys():
		if not mvistos.has(id):
			if id == alvo:
				_selecionar(0)
			mobs[id].queue_free()
			mobs.erase(id)
			info_mob.erase(id)

	for ev in d.get("ev", []):
		_evento(ev)

	var e = d.get("eu", null)
	if e is Dictionary:
		var estava_morto := morto
		morto = e.get("morto", false)
		meu_no.definir_vida(int(e.get("hp", 1)), int(e.get("hp_max", 1)), morto)
		if int(e.get("nivel", 1)) > 0:
			meu_no.definir_nome(meus_dados.get("nome", ""), int(e.get("nivel", 1)))
		if morto and not estava_morto:
			hud.mensagem("Você foi derrotado. Renasça no Altar de Aurora.", "erro")
		# Se o servidor começou a atacar algo e você não tinha alvo, seleciona
		var alvo_srv := int(e.get("alvo", 0))
		if alvo_srv != 0 and alvo == 0 and mobs.has(alvo_srv):
			_selecionar(alvo_srv)
		var z := _zona()
		if z != _zona_atual:
			if _zona_atual != "":
				hud.mensagem("Você entrou em: %s" % z, "sistema")
			_zona_atual = z
		hud.atualizar_eu(e, jogadores.size() + 1, z)
	total_online = jogadores.size() + 1


func _pos_ent(id: int) -> Vector3:
	var no := _ent(id)
	return no.position if no else Vector3.ZERO


func _evento(ev: Dictionary) -> void:
	var t: String = ev.get("t", "")
	match t:
		"dano":
			var de := _ent(int(ev.get("de", 0)))
			var para := _ent(int(ev.get("para", 0)))
			if de:
				de.acao_atacar()
			if para:
				para.acao_ferido()
				var crit: bool = ev.get("crit", false)
				var cor := Color(1, 0.35, 0.3) if int(ev.get("para", 0)) == meu_id else (Color(1, 0.85, 0.3) if crit else Color.WHITE)
				Efeitos.numero(self, para.position, ("%d!" if crit else "%d") % int(ev.get("v", 0)), cor, crit)
				if str(ev.get("skill", "")) != "":
					Efeitos.explosao(self, para.position, ev.get("skill", ""), 0.8)
		"cura":
			var para := _ent(int(ev.get("para", 0)))
			if para:
				Efeitos.numero(self, para.position, "+%d" % int(ev.get("v", 0)), Color(0.4, 1, 0.5), ev.get("crit", false))
				Efeitos.explosao(self, para.position, ev.get("skill", "prece_restauradora"), 0.7)
		"absorve":
			var para := _ent(int(ev.get("para", 0)))
			if para:
				Efeitos.numero(self, para.position, "(%d)" % int(ev.get("v", 0)), Color(0.75, 0.75, 0.8))
		"conj":
			var no := _ent(int(ev.get("id", 0)))
			if no:
				no.conjurar(true)
		"cancela":
			var no := _ent(int(ev.get("id", 0)))
			if no:
				no.conjurar(false)
		"skill":
			var no := _ent(int(ev.get("id", 0)))
			if no:
				no.conjurar(false)
				no.acao_atacar()
			var sk: String = ev.get("skill", "")
			var p := Vector3(float(ev.get("x", 0)), 0, float(ev.get("z", 0)))
			if p == Vector3.ZERO and int(ev.get("alvo", 0)) != 0:
				p = _pos_ent(int(ev.get("alvo", 0)))
			Efeitos.explosao(self, p, sk, RAIO_SKILL.get(sk, 1.0))
			if RAIO_SKILL.has(sk):
				Efeitos.circulo_chao(self, p, RAIO_SKILL[sk], Efeitos.CORES_SKILL.get(sk, Color.WHITE), 0.6)
		"teleporte":
			var id := int(ev.get("id", 0))
			var p := Vector3(float(ev.get("x", 0)), 0, float(ev.get("z", 0)))
			if id == meu_id:
				meu_no.position = p
				pos_servidor = p
			else:
				var no := _ent(id)
				if no:
					no.position = p
					no.alvo_pos = p
		"aviso":
			var dur := float(ev.get("dur", 1.5))
			var p := Vector3(float(ev.get("x", 0)), 0, float(ev.get("z", 0)))
			if ev.get("forma", "circulo") == "linha":
				Efeitos.linha_chao(self, p, Vector3(float(ev.get("x2", 0)), 0, float(ev.get("z2", 0))), float(ev.get("largura", 1.5)), Color(1, 0.15, 0.1), dur)
			else:
				Efeitos.circulo_chao(self, p, float(ev.get("raio", 3)), Color(1, 0.15, 0.1), dur)
		"area":
			var p := Vector3(float(ev.get("x", 0)), 0, float(ev.get("z", 0)))
			Efeitos.circulo_chao(self, p, float(ev.get("raio", 4)), Efeitos.CORES_SKILL.get(ev.get("skill", ""), Color(0.4, 1, 0.6)), float(ev.get("dur", 3)))
		"morte":
			var id := int(ev.get("id", 0))
			var no := _ent(id)
			if no:
				no.morrer()
			if id == alvo and id < 0:
				_selecionar(0)
		"renasce":
			var no := _ent(int(ev.get("id", 0)))
			if no and no.has_method("reviver"):
				no.reviver()
		"nivel":
			var id := int(ev.get("id", 0))
			var no := _ent(id)
			if no:
				Efeitos.subir_nivel(self, no)
			if id == meu_id:
				hud.mensagem("Você subiu para o nível %d!" % int(ev.get("nivel", 0)), "xp")
