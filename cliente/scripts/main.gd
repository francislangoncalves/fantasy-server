# Tela principal: login, seleção/criação de personagem e entrada no mundo.
# As telas são montadas por código, para ficar tudo em um lugar só.
extends Node

const PORTA := 7443
const NOMES_CLASSE := {"guerreiro": "Guerreiro", "mago": "Mago", "sacerdote": "Sacerdote"}
const Mundo := preload("res://scripts/mundo.gd")

var camada: CanvasLayer
var tela: Control
var aviso: Label
var acao_pendente: Dictionary = {}
var usuario := ""
var senha := ""
var host := "localhost"
var classes: Array = []
var personagens: Array = []
var lista: ItemList
var campo_nome: LineEdit
var opcao_classe: OptionButton
var descricao_classe: Label
var mundo: Node3D

# Modo de teste automático (usado para testar sem tela):
#   Godot --headless -- --teste-auto <usuario> <senha>
var auto := false


func _ready() -> void:
	camada = CanvasLayer.new()
	add_child(camada)
	Rede.conectado.connect(_ao_conectar)
	Rede.desconectado.connect(_ao_desconectar)
	Rede.mensagem.connect(_ao_receber)
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--cert="):
			Rede.caminho_cert = a.substr(7)
	if args.size() >= 2 and args[0] == "--demo-foto":
		_demo_foto(args[1])
		return
	if args.size() >= 3 and args[0] == "--teste-auto":
		auto = true
		usuario = args[1]
		senha = args[2]
		print("TESTE: conectando...")
		_conectar_e({"tipo": "entrar", "usuario": usuario, "senha": senha})
	else:
		_tela_login()


# ---------- conexão ----------

func _conectar_e(acao: Dictionary) -> void:
	if Rede.esta_pronto():
		Rede.enviar(acao)
		return
	acao_pendente = acao
	var erro := Rede.conectar(host, PORTA)
	if erro != "":
		acao_pendente = {}
		_avisar(erro)
		if auto:
			print("TESTE: ", erro)
			get_tree().quit(1)


func _ao_conectar() -> void:
	if not acao_pendente.is_empty():
		Rede.enviar(acao_pendente)
		acao_pendente = {}


func _ao_desconectar(motivo: String) -> void:
	if auto:
		print("TESTE: desconectado: ", motivo)
		get_tree().quit(1)
		return
	_sair_do_mundo()
	_tela_login(motivo)


func _ao_receber(d: Dictionary) -> void:
	var tipo: String = d.get("tipo", "")
	match tipo:
		"estado":
			if mundo:
				mundo.aplicar_estado(d)
			return
		"ficha":
			if mundo:
				mundo.hud.atualizar_ficha(d)
			return
		"msg":
			if mundo:
				mundo.hud.mensagem(d.get("texto", ""), d.get("cor", "sistema"))
			if auto:
				print("TESTE: msg: ", d.get("texto", ""))
			return
		"grupo":
			if mundo:
				mundo.hud.atualizar_grupo(d)
			return
		"convite_grupo":
			if mundo:
				mundo.hud.convite_grupo(d.get("de", "?"))
			return
	if not d.get("ok", false):
		var erro: String = d.get("erro", "erro desconhecido")
		if mundo and not auto:
			mundo.hud.mensagem(erro, "erro")
			return
		if auto:
			print("TESTE: resposta de erro em ", tipo, ": ", erro)
			if tipo == "entrar" and erro.begins_with("usuário ou senha"):
				Rede.enviar({"tipo": "registrar", "usuario": usuario, "senha": senha})
			elif tipo in ["registrar", "entrar", "escolher_personagem", "criar_personagem", "listar_personagens"]:
				get_tree().quit(1)
			return
		_avisar(erro)
		return
	match tipo:
		"registrar":
			Rede.enviar({"tipo": "entrar", "usuario": usuario, "senha": senha})
		"entrar":
			Rede.enviar({"tipo": "classes"})
		"classes":
			classes = d.get("classes", [])
			Rede.enviar({"tipo": "listar_personagens"})
		"listar_personagens":
			personagens = d.get("personagens", [])
			if auto:
				if personagens.is_empty():
					Rede.enviar({"tipo": "criar_personagem", "nome": "Teste%d" % (randi() % 1000), "classe": "mago"})
				else:
					Rede.enviar({"tipo": "escolher_personagem", "personagem_id": int(personagens[0]["id"])})
			else:
				_tela_selecao()
		"criar_personagem":
			Rede.enviar({"tipo": "listar_personagens"})
		"escolher_personagem":
			_entrar_no_mundo(d["personagem"], d["mapa"])
		"falar_npc":
			if mundo:
				mundo.hud.abrir_npc(d.get("dados", {}))
			if auto:
				print("TESTE: npc respondeu: ", d.get("dados", {}).get("npc", {}).get("nome", "?"))


# ---------- telas ----------

func _limpar_tela() -> void:
	if tela:
		tela.queue_free()
	tela = null
	aviso = null


func _avisar(texto: String) -> void:
	if aviso and is_instance_valid(aviso):
		aviso.text = texto


func _painel(titulo: String) -> VBoxContainer:
	_limpar_tela()
	var fundo := ColorRect.new()
	fundo.color = Color(0.08, 0.1, 0.15)
	fundo.set_anchors_preset(Control.PRESET_FULL_RECT)
	camada.add_child(fundo)
	tela = fundo
	var centro := CenterContainer.new()
	centro.set_anchors_preset(Control.PRESET_FULL_RECT)
	fundo.add_child(centro)
	var painel := PanelContainer.new()
	centro.add_child(painel)
	var margem := MarginContainer.new()
	for lado in ["left", "right", "top", "bottom"]:
		margem.add_theme_constant_override("margin_" + lado, 24)
	painel.add_child(margem)
	var caixa := VBoxContainer.new()
	caixa.custom_minimum_size = Vector2(400, 0)
	caixa.add_theme_constant_override("separation", 10)
	margem.add_child(caixa)
	var t := Label.new()
	t.text = titulo
	t.add_theme_font_size_override("font_size", 30)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caixa.add_child(t)
	aviso = Label.new()
	aviso.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	aviso.custom_minimum_size = Vector2(400, 0)
	aviso.add_theme_color_override("font_color", Color(1, 0.78, 0.4))
	return caixa


func _campo(caixa: VBoxContainer, rotulo: String, valor: String) -> LineEdit:
	var l := Label.new()
	l.text = rotulo
	caixa.add_child(l)
	var e := LineEdit.new()
	e.text = valor
	caixa.add_child(e)
	return e


func _botao(pai: Control, texto: String) -> Button:
	var b := Button.new()
	b.text = texto
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 38)
	pai.add_child(b)
	return b


var _campo_host: LineEdit
var _campo_usuario: LineEdit
var _campo_senha: LineEdit


func _tela_login(mensagem := "") -> void:
	var c := _painel("Fantasy")
	_campo_host = _campo(c, "Servidor", host)
	_campo_usuario = _campo(c, "Usuário", usuario)
	_campo_senha = _campo(c, "Senha", "")
	_campo_senha.secret = true
	var linha := HBoxContainer.new()
	c.add_child(linha)
	_botao(linha, "Entrar").pressed.connect(_enviar_login.bind("entrar"))
	_botao(linha, "Criar conta").pressed.connect(_enviar_login.bind("registrar"))
	_campo_senha.text_submitted.connect(func(_t): _enviar_login("entrar"))
	c.add_child(aviso)
	aviso.text = mensagem
	if usuario == "":
		_campo_usuario.grab_focus.call_deferred()
	else:
		_campo_senha.grab_focus.call_deferred()


func _enviar_login(tipo: String) -> void:
	usuario = _campo_usuario.text.strip_edges()
	senha = _campo_senha.text
	host = _campo_host.text.strip_edges()
	if usuario == "" or senha == "":
		_avisar("Preencha usuário e senha.")
		return
	_avisar("Conectando...")
	_conectar_e({"tipo": tipo, "usuario": usuario, "senha": senha})


func _tela_selecao() -> void:
	var c := _painel("Seus personagens")
	lista = ItemList.new()
	lista.custom_minimum_size = Vector2(0, 130)
	for p in personagens:
		lista.add_item("%s   ·   %s   ·   Nível %d" % [p["nome"], NOMES_CLASSE.get(p["classe"], p["classe"]), int(p["nivel"])])
	if not personagens.is_empty():
		lista.select(0)
	else:
		lista.add_item("(nenhum personagem ainda)")
		lista.set_item_disabled(0, true)
	lista.item_activated.connect(func(_i): _jogar())
	c.add_child(lista)
	var b_jogar := _botao(c, "Jogar")
	b_jogar.disabled = personagens.is_empty()
	b_jogar.pressed.connect(_jogar)

	c.add_child(HSeparator.new())
	var sub := Label.new()
	sub.text = "Criar novo personagem (até 3 por conta)"
	c.add_child(sub)
	campo_nome = LineEdit.new()
	campo_nome.placeholder_text = "Nome do personagem"
	campo_nome.max_length = 16
	c.add_child(campo_nome)
	opcao_classe = OptionButton.new()
	for cl in classes:
		opcao_classe.add_item(cl["nome"])
	opcao_classe.item_selected.connect(_mostrar_classe)
	c.add_child(opcao_classe)
	descricao_classe = Label.new()
	descricao_classe.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	descricao_classe.custom_minimum_size = Vector2(400, 0)
	c.add_child(descricao_classe)
	_mostrar_classe(0)
	_botao(c, "Criar personagem").pressed.connect(_criar_personagem)
	campo_nome.text_submitted.connect(func(_t): _criar_personagem())
	c.add_child(aviso)


func _mostrar_classe(i: int) -> void:
	if i < 0 or i >= classes.size():
		return
	var cl: Dictionary = classes[i]
	descricao_classe.text = "%s\nVida %d · Mana %d · Ataque %d · Magia %d · Defesa %d" % [
		cl["descricao"], int(cl["hp_base"]), int(cl["mp_base"]), int(cl["ataque"]),
		int(cl["magia"]), int(cl["defesa"])]


func _criar_personagem() -> void:
	if classes.is_empty():
		return
	var nome := campo_nome.text.strip_edges()
	if nome == "":
		_avisar("Digite um nome.")
		return
	_avisar("Criando...")
	Rede.enviar({"tipo": "criar_personagem", "nome": nome, "classe": classes[opcao_classe.selected]["id"]})


func _jogar() -> void:
	var sel := lista.get_selected_items()
	if sel.is_empty() or personagens.is_empty():
		return
	_avisar("Entrando no mundo...")
	Rede.enviar({"tipo": "escolher_personagem", "personagem_id": int(personagens[sel[0]]["id"])})


# ---------- mundo ----------

func _entrar_no_mundo(p: Dictionary, mapa: Dictionary) -> void:
	_limpar_tela()
	mundo = Mundo.new()
	add_child(mundo)
	mundo.iniciar(mapa, int(p["id"]), Vector3(float(p["x"]), 0, float(p["z"])), p)
	mundo.sair.connect(_ao_sair)
	if auto:
		_roteiro_teste()


func _sair_do_mundo() -> void:
	if mundo:
		mundo.queue_free()
		mundo = null


func _ao_sair() -> void:
	Rede.fechar()
	_sair_do_mundo()
	_tela_login("Você saiu do jogo.")


func _roteiro_teste() -> void:
	var inicio: Vector3 = mundo.pos_servidor
	print("TESTE: no mundo em ", inicio, " com ", mundo.obstaculos.size(), " obstáculos, ", mundo.npcs.size(), " NPCs")
	mundo.dir_auto = Vector2(1, 0)
	await get_tree().create_timer(2.0).timeout
	mundo.dir_auto = Vector2.ZERO
	await get_tree().create_timer(0.5).timeout
	var fim: Vector3 = mundo.pos_servidor
	print("TESTE: andou de ", inicio, " para ", fim, " (", snappedf(inicio.distance_to(fim), 0.01), " m); mobs vistos: ", mundo.mobs.size(), "; skills na barra: ", mundo.hud.barra_skills.size())
	mundo._proximo_mob()
	if OS.has_environment("TESTE_MOB"):
		var melhor := 9999.0
		for id in mundo.mobs:
			if mundo.info_mob[id].get("t", "") == OS.get_environment("TESTE_MOB") and not mundo.mobs[id].morto:
				var dd: float = mundo.mobs[id].position.distance_to(mundo.meu_no.position)
				if dd < melhor:
					melhor = dd
					mundo._selecionar(id)
	if mundo.alvo != 0:
		print("TESTE: alvo ", mundo.alvo, " ", mundo._info_alvo())
		# Anda até o alvo do mesmo jeito que o clique: segue e ataca no alcance.
		mundo._atacar()
		for i in 150:
			if not mundo.andando_clique:
				break
			await get_tree().create_timer(0.1).timeout
		print("TESTE: chegou perto do alvo (andando=", mundo.andando_clique, ", distância ", snappedf(mundo._ent(mundo.alvo).position.distance_to(mundo.meu_no.position), 0.1), " m)")
		var espera := float(OS.get_environment("TESTE_ESPERA")) if OS.has_environment("TESTE_ESPERA") else 2.0
		var t := 0.0
		while t < espera:
			mundo.hud.usar_skill(0)
			await get_tree().create_timer(1.0).timeout
			t += 1.0
		print("TESTE: alvo depois ", mundo._info_alvo())
	if OS.has_environment("TESTE_FOTO"):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(OS.get_environment("TESTE_FOTO"))
	print("TESTE: fim; jogadores ", mundo.total_online, ", mobs ", mundo.mobs.size(), ", hp ", mundo.hud.eu.get("hp", "?"), ", mp ", mundo.hud.eu.get("mp", "?"), ", xp ", mundo.hud.eu.get("xp", "?"))
	Rede.fechar()
	get_tree().quit(0)


func _demo_foto(caminho: String) -> void:
	var Demo := load("res://scripts/demo.gd")
	_entrar_no_mundo({"id": 1, "nome": "Aldric", "classe": "guerreiro", "nivel": 3, "x": -2, "z": -14}, Demo.mapa())
	# DEMO_CAM="x,z,yaw,pitch,distancia" muda o ponto de vista da foto.
	var cam := OS.get_environment("DEMO_CAM").split(",")
	if cam.size() == 5:
		mundo.yaw = float(cam[2])
		mundo.pitch = float(cam[3])
		mundo.distancia = float(cam[4])
	mundo.hud.atualizar_ficha(Demo.ficha())
	mundo.aplicar_estado(Demo.estado(0))
	if cam.size() == 5:
		mundo.meu_no.position = Vector3(float(cam[0]), 0, float(cam[1]))
		mundo.pos_servidor = mundo.meu_no.position
	mundo._selecionar(-3)
	mundo.hud.mensagem("+16 XP", "xp")
	mundo.hud.mensagem("Você recebeu: Tufo de Musgo", "item")
	for nome in OS.get_cmdline_user_args().slice(2):
		mundo.hud.alternar(nome)
	await get_tree().create_timer(1.5).timeout
	mundo._evento({"t": "dano", "de": 1, "para": -3, "v": 31, "crit": true, "skill": "golpe_firme"})
	mundo._evento({"t": "aviso", "forma": "circulo", "x": 8, "z": -31, "raio": 4, "dur": 3})
	await get_tree().create_timer(0.25).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(caminho)
	get_tree().quit()
