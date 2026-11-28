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
const Cenario := preload("res://scripts/cenario.gd")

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
var pitch := 0.6
var distancia := 10.0
var girando := false

var ultima_dir := Vector2.ZERO
var tempo_envio := 0.0
var tempo_ping := 0.0
var dir_auto := Vector2.ZERO  # usado só no teste automático
# Andar com clique: até um ponto do chão, ou seguindo um mob/NPC.
var andando_clique := false
var destino := Vector3.ZERO
var seguir_id := 0
var seguir_npc := ""
var _marcador: MeshInstance3D
var _preso_t := 0.0
var _hover_t := 0.0
var _hover: Node3D
var _dist_cam := 10.0
var _zona_atual := ""
var cenario: Node3D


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
	hud.minimapa.mundo = self
	hud.sair_do_jogo.connect(func(): sair.emit())
	hud.parar_para_conjurar.connect(_parar)
	hud.mensagem("Bem-vindo a %s! Fale com a Anciã Mirela (tecla T perto dela)." % m.get("nome", "Aurora"), "missao")
	Opcoes.mudou.connect(_aplicar_opcoes)
	_aplicar_opcoes()


# ------------------------------------------------------------------ cenário

func _cenario() -> void:
	cenario = Cenario.new()
	add_child(cenario)
	cenario.montar(mapa)
	ambiente = cenario.ambiente
	sol = cenario.sol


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
	cenario.ajustar_distancia(Opcoes.distancia_m())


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
	if v != Vector2.ZERO:
		_cancelar_clique()
		return v.normalized()
	return _direcao_clique()


func _direcao_clique() -> Vector2:
	if not andando_clique:
		return Vector2.ZERO
	var alvo_p := destino
	var parar := 0.25
	if seguir_id != 0:
		var m: Node3D = _ent(seguir_id)
		if m == null or (seguir_id < 0 and m.morto):
			_cancelar_clique()
			return Vector2.ZERO
		alvo_p = m.position
		parar = _alcance() + (m.raio * 0.8 if seguir_id < 0 else 0.0)
	elif seguir_npc != "":
		alvo_p = npcs[seguir_npc].position
		parar = 3.5
	var d := Vector2(alvo_p.x - meu_no.position.x, alvo_p.z - meu_no.position.z)
	if d.length() <= parar:
		var id := seguir_id
		var npc := seguir_npc
		_cancelar_clique()
		if id < 0:
			Rede.enviar({"tipo": "atacar", "alvo": id})
		elif npc != "":
			Rede.enviar({"tipo": "falar_npc", "npc": npc})
		return Vector2.ZERO
	return d.normalized()


func _alcance() -> float:
	return maxf(1.5, float(ALCANCE.get(meus_dados.get("classe", ""), 2.0)) - 0.3)


func _cancelar_clique() -> void:
	andando_clique = false
	seguir_id = 0
	seguir_npc = ""
	_preso_t = 0.0
	if _marcador:
		_marcador.queue_free()
		_marcador = null


func _andar_ate(p: Vector3) -> void:
	_cancelar_clique()
	if morto:
		return
	destino = Vector3(clampf(p.x, -limite + 1, limite - 1), 0, clampf(p.z, -limite + 1, limite - 1))
	andando_clique = true
	_marcador = Efeitos.anel_selecao(Color(0.4, 1.0, 0.5), 0.45)
	add_child(_marcador)
	_marcador.position = destino + Vector3(0, 0.03, 0)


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
		var antes := meu_no.position
		_mover_local(dir, delta)
		# Andando por clique e bateu num obstáculo: desiste.
		if andando_clique and delta > 0.0:
			_preso_t = _preso_t + delta if antes.distance_to(meu_no.position) < VELOCIDADE * delta * 0.3 else 0.0
			if _preso_t > 0.4:
				_cancelar_clique()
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

	_hover_t += delta
	if _hover_t > 0.08:
		_hover_t = 0.0
		_atualizar_hover()
	if _marcador:
		_marcador.rotation.y += delta * 2.0

	var foco := meu_no.position + Vector3(0, 1.2, 0)
	var dir_cam := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	var dist_real := _dist_camera(foco, dir_cam, distancia)
	_dist_cam = lerpf(_dist_cam, dist_real, 1.0 - exp(-(20.0 if dist_real < _dist_cam else 4.0) * delta))
	camera.position = foco + dir_cam * _dist_cam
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


# Aproxima a câmera quando uma casa fica entre ela e o personagem.
func _dist_camera(foco: Vector3, d: Vector3, dist: float) -> float:
	var melhor := dist
	for o in obstaculos:
		if str(o["tipo"]) != "casa":
			continue
		var x0 := float(o["x"]) - float(o["l"]) / 2 - 0.6
		var x1 := float(o["x"]) + float(o["l"]) / 2 + 0.6
		var z0 := float(o["z"]) - float(o["p"]) / 2 - 0.6
		var z1 := float(o["z"]) + float(o["p"]) / 2 + 0.6
		var t0 := 0.0
		var t1 := dist
		var ok := true
		for eixo in [[foco.x, d.x, x0, x1], [foco.z, d.z, z0, z1]]:
			var p0: float = eixo[0]
			var v: float = eixo[1]
			if absf(v) < 0.0001:
				if p0 < eixo[2] or p0 > eixo[3]:
					ok = false
				continue
			var ta: float = (eixo[2] - p0) / v
			var tb: float = (eixo[3] - p0) / v
			t0 = maxf(t0, minf(ta, tb))
			t1 = minf(t1, maxf(ta, tb))
		if ok and t0 <= t1 and foco.y + d.y * t0 < 7.5:
			melhor = minf(melhor, maxf(4.0, t0 - 0.3))
	return melhor


# ------------------------------------------------------------------ entrada

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_RIGHT:
			girando = e.pressed
		elif e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			distancia = maxf(4.0, distancia - 1.0)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			distancia = minf(22.0, distancia + 1.0)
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


# Mob, jogador ou NPC sob o ponto da tela: [id, npc] (0 e "" se nada).
func _entidade_em(pos_tela: Vector2) -> Array:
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
	return [melhor_id, melhor_npc]


func _atualizar_hover() -> void:
	var r := _entidade_em(get_viewport().get_mouse_position())
	var no: Node3D = null
	if r[1] != "":
		no = npcs[r[1]]
	elif r[0] != 0:
		no = _ent(r[0])
	if no == _hover:
		return
	if is_instance_valid(_hover):
		_hover.destaque = false
	_hover = no
	if no:
		no.destaque = true
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if no else Input.CURSOR_ARROW)


func _clicar(pos_tela: Vector2) -> void:
	var r := _entidade_em(pos_tela)
	var melhor_id: int = r[0]
	var melhor_npc: String = r[1]
	if melhor_npc != "":
		_falar_npc(melhor_npc)
		return
	if melhor_id == 0:
		# Clique no próprio personagem seleciona você (útil para curas)
		if camera.unproject_position(meu_no.position + Vector3(0, 0.9, 0)).distance_to(pos_tela) < 40:
			_selecionar(meu_id)
			return
		# Clique no chão: anda até lá.
		var p = Plane(Vector3.UP, 0).intersects_ray(camera.project_ray_origin(pos_tela), camera.project_ray_normal(pos_tela))
		if p != null:
			_andar_ate(p)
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
	var m: Node3D = _ent(alvo)
	if m and Vector2(m.position.x - meu_no.position.x, m.position.z - meu_no.position.z).length() > _alcance() + m.raio:
		# Longe: anda até ficar no alcance e então ataca.
		_cancelar_clique()
		andando_clique = true
		seguir_id = alvo
		return
	Rede.enviar({"tipo": "atacar", "alvo": alvo})


func _falar_npc(id: String) -> void:
	if npcs[id].position.distance_to(meu_no.position) > 4.5:
		_cancelar_clique()
		andando_clique = true
		seguir_npc = id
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
		if morto:
			_cancelar_clique()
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
