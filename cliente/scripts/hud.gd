# Interface do jogo (HUD): barras, alvo, skills, mensagens e janelas
# (inventário, skills, missões, NPC, grupo, opções). Tudo montado por código.
# A interface só mostra o que o servidor mandou e envia pedidos; ela nunca
# decide nada sozinha.
extends CanvasLayer

signal sair_do_jogo
signal parar_para_conjurar

const NOMES_CLASSE := {"guerreiro": "Guerreiro", "mago": "Mago", "sacerdote": "Sacerdote"}
const CORES_RARIDADE := [Color(0.92, 0.92, 0.92), Color(0.4, 0.9, 0.4), Color(0.4, 0.65, 1.0), Color(0.75, 0.45, 1.0)]
const CORES_MSG := {"xp": Color(0.75, 0.6, 1), "item": Color(0.5, 0.9, 1), "ouro": Color(1, 0.85, 0.3),
	"erro": Color(1, 0.45, 0.4), "sistema": Color(0.9, 0.9, 0.9), "missao": Color(1, 0.8, 0.4)}
const SLOTS_EQUIP := ["arma", "elmo", "tronco", "botas", "anel", "amuleto"]
const NOMES_EQUIP := {"arma": "Arma", "elmo": "Elmo", "tronco": "Tronco", "botas": "Botas", "anel": "Anel", "amuleto": "Amuleto"}
const TECLAS := ["1", "2", "3", "4", "5", "6"]
const Icone := preload("res://scripts/icone.gd")
const Minimapa := preload("res://scripts/minimapa.gd")
const OURO := Color(0.86, 0.69, 0.33)
const FUNDO := Color(0.08, 0.09, 0.16, 0.9)

var dados_personagem: Dictionary
var ficha: Dictionary = {}
var eu: Dictionary = {}
var barra_skills: Array = []      # skills ativas, na ordem da ficha
var alvo_id := 0
var npc_aberto := ""

# elementos fixos
var _nome: Label
var _hp: ProgressBar
var _mp: ProgressBar
var _xp: ProgressBar
var _hp_txt: Label
var _mp_txt: Label
var _xp_txt: Label
var _alvo_painel: PanelContainer
var _alvo_nome: Label
var _alvo_hp: ProgressBar
var _alvo_txt: Label
var _conj: ProgressBar
var _conj_txt: Label
var _botoes_skill: Array = []
var _rec_txt: Array = []
var _pocoes: Array = []
var _log: VBoxContainer
var _canto: Label
var _rastreador: Label
var _efeitos_txt: Label
var _grupo_box: VBoxContainer
var _morte: PanelContainer
var _convite: PanelContainer
var _convite_txt: Label
var _retrato: Control
var _nivel_txt: Label
var _icones_skill: Array = []
var minimapa: Control
var _zona_txt: Label
var _tema: Theme

# janelas
var _janelas := {}
var _inv_grid: GridContainer
var _equip_box: VBoxContainer
var _atrib_txt: Label
var _skills_box: VBoxContainer
var _pontos_txt: Label
var _missoes_box: VBoxContainer
var _npc_box: VBoxContainer
var _npc_titulo: Label
var _menu_item: PopupMenu
var _menu_slot := -1
var _campo_convite: LineEdit


var _pronta_em := {}   # skill -> instante (s) em que sai da recarga
var _gcd_ate := 0.0

func configurar(dados: Dictionary) -> void:
	dados_personagem = dados
	_montar_status()
	_montar_alvo()
	_montar_conj()
	_montar_barra()
	_montar_log()
	_montar_canto()
	_montar_morte()
	_montar_convite()
	_montar_janelas()


# ------------------------------------------------------------------ helpers

func _painel(pos: Vector2, tam: Vector2 = Vector2.ZERO) -> PanelContainer:
	var p := PanelContainer.new()
	p.position = pos
	if tam != Vector2.ZERO:
		p.custom_minimum_size = tam
	p.add_theme_stylebox_override("panel", _moldura())
	p.theme = _obter_tema()
	add_child(p)
	return p


# Moldura padrão: fundo azul-escuro com borda dourada e sombra.
func _moldura(margem := 8, raio := 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = FUNDO
	sb.set_corner_radius_all(raio)
	sb.set_content_margin_all(margem)
	sb.border_color = OURO
	sb.set_border_width_all(2)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(0, 2)
	return sb


func _botao_estilo(cor: Color, borda: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = cor
	sb.set_corner_radius_all(5)
	sb.border_color = borda
	sb.set_border_width_all(1)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


func _obter_tema() -> Theme:
	if _tema:
		return _tema
	_tema = Theme.new()
	_tema.set_stylebox("normal", "Button", _botao_estilo(Color(0.2, 0.26, 0.45), Color(0.55, 0.47, 0.28)))
	_tema.set_stylebox("hover", "Button", _botao_estilo(Color(0.28, 0.36, 0.6), OURO))
	_tema.set_stylebox("pressed", "Button", _botao_estilo(Color(0.16, 0.2, 0.36), OURO.lightened(0.2)))
	_tema.set_stylebox("disabled", "Button", _botao_estilo(Color(0.15, 0.16, 0.22), Color(0.3, 0.3, 0.35)))
	_tema.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	_tema.set_color("font_color", "Button", Color(1, 0.96, 0.85))
	_tema.set_color("font_hover_color", "Button", Color(1, 0.9, 0.5))
	_tema.set_color("font_color", "Label", Color(0.95, 0.93, 0.88))
	_tema.set_stylebox("panel", "PopupMenu", _moldura(6, 6))
	_tema.set_stylebox("panel", "TooltipPanel", _moldura(6, 6))
	var sep := StyleBoxLine.new()
	sep.color = Color(OURO, 0.5)
	sep.vertical = true
	_tema.set_stylebox("separator", "VSeparator", sep)
	return _tema


func _faixa(cor: Color) -> StyleBoxTexture:
	# Preenchimento de barra com brilho: claro em cima, escuro embaixo.
	var g := Gradient.new()
	g.set_color(0, cor.lightened(0.35))
	g.set_color(1, cor.darkened(0.35))
	g.add_point(0.45, cor)
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	gt.width = 4
	gt.height = 32
	var sb := StyleBoxTexture.new()
	sb.texture = gt
	return sb


func _barra(cor: Color, altura := 16.0) -> ProgressBar:
	var b := ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = Vector2(0, altura)
	var fundo := StyleBoxFlat.new()
	fundo.bg_color = Color(0, 0, 0, 0.65)
	fundo.set_corner_radius_all(3)
	fundo.border_color = Color(0, 0, 0, 0.8)
	fundo.set_border_width_all(1)
	b.add_theme_stylebox_override("background", fundo)
	b.add_theme_stylebox_override("fill", _faixa(cor))
	return b


func _texto_sobre(barra: Control) -> Label:
	var l := Label.new()
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 4)
	barra.add_child(l)
	return l


func _rotulo(texto: String, tam := 14, cor := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = texto
	l.add_theme_font_size_override("font_size", tam)
	l.add_theme_color_override("font_color", cor)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 4)
	return l


func _ancorar(c: Control, ax: float, ay: float, offset: Vector2) -> void:
	# Prende o controle num ponto da tela; ele cresce para dentro da tela.
	c.anchor_left = ax
	c.anchor_right = ax
	c.anchor_top = ay
	c.anchor_bottom = ay
	c.offset_left = offset.x
	c.offset_right = offset.x
	c.offset_top = offset.y
	c.offset_bottom = offset.y
	c.grow_horizontal = Control.GROW_DIRECTION_BOTH if ax == 0.5 else (Control.GROW_DIRECTION_BEGIN if ax == 1.0 else Control.GROW_DIRECTION_END)
	c.grow_vertical = Control.GROW_DIRECTION_BOTH if ay == 0.5 else (Control.GROW_DIRECTION_BEGIN if ay == 1.0 else Control.GROW_DIRECTION_END)


# ------------------------------------------------------------------ fixos

func _montar_status() -> void:
	var p := _painel(Vector2(12, 12), Vector2(300, 0))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	p.add_child(hb)
	# Retrato: emblema da classe num círculo dourado, com o nível embaixo.
	var moldura_r := Control.new()
	moldura_r.custom_minimum_size = Vector2(68, 68)
	hb.add_child(moldura_r)
	var aro := Panel.new()
	var sb_aro := StyleBoxFlat.new()
	sb_aro.bg_color = OURO
	sb_aro.set_corner_radius_all(34)
	aro.add_theme_stylebox_override("panel", sb_aro)
	aro.size = Vector2(68, 68)
	moldura_r.add_child(aro)
	_retrato = Icone.new(dados_personagem.get("classe", ""), true)
	_retrato.position = Vector2(3, 3)
	_retrato.size = Vector2(62, 62)
	moldura_r.add_child(_retrato)
	var selo := PanelContainer.new()
	var sb_selo := _moldura(2, 9)
	sb_selo.shadow_size = 0
	sb_selo.content_margin_left = 6
	sb_selo.content_margin_right = 6
	selo.add_theme_stylebox_override("panel", sb_selo)
	selo.position = Vector2(18, 54)
	moldura_r.add_child(selo)
	_nivel_txt = _rotulo("1", 12, Color(1, 0.9, 0.5))
	selo.add_child(_nivel_txt)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(v)
	_nome = _rotulo("", 16, Color(1, 0.88, 0.3))
	v.add_child(_nome)
	_hp = _barra(Color(0.85, 0.22, 0.25), 18)
	v.add_child(_hp)
	_hp_txt = _texto_sobre(_hp)
	_mp = _barra(Color(0.25, 0.5, 0.95), 14)
	v.add_child(_mp)
	_mp_txt = _texto_sobre(_mp)
	_efeitos_txt = _rotulo("", 12, Color(0.8, 0.9, 1))
	v.add_child(_efeitos_txt)
	_grupo_box = VBoxContainer.new()
	v.add_child(_grupo_box)

	var xp_fundo := Control.new()
	xp_fundo.anchor_left = 0
	xp_fundo.anchor_right = 1
	xp_fundo.anchor_top = 1
	xp_fundo.anchor_bottom = 1
	xp_fundo.offset_top = -12
	add_child(xp_fundo)
	_xp = _barra(Color(0.65, 0.45, 1.0), 12)
	_xp.set_anchors_preset(Control.PRESET_FULL_RECT)
	xp_fundo.add_child(_xp)
	_xp_txt = _texto_sobre(_xp)
	_xp_txt.add_theme_font_size_override("font_size", 9)


func _montar_alvo() -> void:
	_alvo_painel = _painel(Vector2.ZERO, Vector2(300, 0))
	_ancorar(_alvo_painel, 0.5, 0.0, Vector2(0, 12))
	var v := VBoxContainer.new()
	_alvo_painel.add_child(v)
	_alvo_nome = _rotulo("", 15)
	_alvo_nome.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_alvo_nome)
	_alvo_hp = _barra(Color(0.85, 0.22, 0.25), 16)
	v.add_child(_alvo_hp)
	_alvo_txt = _texto_sobre(_alvo_hp)
	_alvo_painel.visible = false


func _montar_conj() -> void:
	_conj = _barra(Color(0.95, 0.8, 0.3), 14)
	_conj.custom_minimum_size = Vector2(260, 14)
	add_child(_conj)
	_ancorar(_conj, 0.5, 1.0, Vector2(0, -122))
	_conj_txt = _texto_sobre(_conj)
	_conj.visible = false


func _montar_barra() -> void:
	var p := _painel(Vector2.ZERO)
	_ancorar(p, 0.5, 1.0, Vector2(0, -34))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	p.add_child(h)
	for i in 6:
		var b := _slot()
		b.pressed.connect(usar_skill.bind(i))
		h.add_child(b)
		var ic := Icone.new()
		ic.set_anchors_preset(Control.PRESET_FULL_RECT)
		ic.offset_left = 3
		ic.offset_top = 3
		ic.offset_right = -3
		ic.offset_bottom = -3
		b.add_child(ic)
		_icones_skill.append(ic)
		var tecla := _rotulo(TECLAS[i], 12, Color(1, 0.9, 0.5))
		tecla.position = Vector2(4, 1)
		b.add_child(tecla)
		var rec := _rotulo("", 20)
		rec.set_anchors_preset(Control.PRESET_FULL_RECT)
		rec.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rec.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		b.add_child(rec)
		_botoes_skill.append(b)
		_rec_txt.append(rec)
	h.add_child(VSeparator.new())
	for info in [["Z", "pocao_vida", Color(0.85, 0.25, 0.25)], ["X", "pocao_mana", Color(0.3, 0.45, 0.95)]]:
		var b := _slot()
		b.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_BOTTOM
		b.add_theme_font_size_override("font_size", 13)
		b.add_theme_color_override("font_outline_color", Color.BLACK)
		b.add_theme_constant_override("outline_size", 4)
		b.pressed.connect(usar_pocao.bind(info[1]))
		var ic := Icone.new(info[1])
		ic.set_anchors_preset(Control.PRESET_FULL_RECT)
		ic.offset_left = 3
		ic.offset_top = 3
		ic.offset_right = -3
		ic.offset_bottom = -3
		b.add_child(ic)
		var qtd := _rotulo("", 13)
		qtd.set_anchors_preset(Control.PRESET_FULL_RECT)
		qtd.offset_right = -5
		qtd.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		qtd.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		b.add_child(qtd)
		b.set_meta("qtd", qtd)
		b.tooltip_text = "Poção Menor de Vida (Z)" if info[1] == "pocao_vida" else "Poção Menor de Mana (X)"
		h.add_child(b)
		var tecla := _rotulo(info[0], 12, Color(1, 0.9, 0.5))
		tecla.position = Vector2(3, 0)
		b.add_child(tecla)
		_pocoes.append(b)


# Casa da barra de atalhos: quadrado com borda dourada.
func _slot() -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(52, 52)
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = true
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.05, 0.06, 0.1)
	n.set_corner_radius_all(6)
	n.border_color = Color(0.6, 0.5, 0.3)
	n.set_border_width_all(2)
	var hv := n.duplicate() as StyleBoxFlat
	hv.border_color = Color(1, 0.88, 0.5)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", hv)
	b.add_theme_stylebox_override("pressed", hv)
	b.add_theme_stylebox_override("disabled", n)
	return b


func _montar_log() -> void:
	_log = VBoxContainer.new()
	_log.custom_minimum_size = Vector2(380, 0)
	_log.alignment = BoxContainer.ALIGNMENT_END
	add_child(_log)
	_ancorar(_log, 0.0, 1.0, Vector2(14, -40))


func _montar_canto() -> void:
	var pm := _painel(Vector2.ZERO)
	_ancorar(pm, 1.0, 0.0, Vector2(-12, 12))
	var vm := VBoxContainer.new()
	vm.add_theme_constant_override("separation", 4)
	pm.add_child(vm)
	_zona_txt = _rotulo("", 14, Color(1, 0.9, 0.55))
	_zona_txt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vm.add_child(_zona_txt)
	minimapa = Minimapa.new()
	minimapa.custom_minimum_size = Vector2(170, 170)
	vm.add_child(minimapa)
	_canto = _rotulo("", 13)
	_canto.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_canto)
	_ancorar(_canto, 1.0, 0.0, Vector2(-14, 232))
	_rastreador = _rotulo("", 13, Color(1, 0.92, 0.7))
	_rastreador.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_rastreador)
	_ancorar(_rastreador, 1.0, 0.0, Vector2(-14, 300))
	var ajuda := _rotulo("WASD andar · Clique: selecionar (2º clique ataca) · Tab: próximo mob · F: atacar · 1-6 skills · Z/X poções · T: falar com NPC · I inventário · K skills · L missões · G grupo · O opções", 11, Color(1, 1, 1, 0.7))
	add_child(ajuda)
	_ancorar(ajuda, 0.5, 1.0, Vector2(0, -12))
	ajuda.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _montar_morte() -> void:
	_morte = _painel(Vector2.ZERO, Vector2(300, 0))
	_ancorar(_morte, 0.5, 0.5, Vector2(0, 0))
	var v := VBoxContainer.new()
	_morte.add_child(v)
	var t := _rotulo("Você foi derrotado", 22, Color(1, 0.5, 0.4))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var b := Button.new()
	b.text = "Renascer no Altar de Aurora"
	b.pressed.connect(func(): Rede.enviar({"tipo": "renascer"}))
	v.add_child(b)
	_morte.visible = false


func _montar_convite() -> void:
	_convite = _painel(Vector2.ZERO, Vector2(320, 0))
	_ancorar(_convite, 0.5, 0.3, Vector2(0, 0))
	var v := VBoxContainer.new()
	_convite.add_child(v)
	_convite_txt = _rotulo("", 15)
	_convite_txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_convite_txt)
	var h := HBoxContainer.new()
	v.add_child(h)
	var sim := Button.new()
	sim.text = "Aceitar"
	sim.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sim.pressed.connect(func():
		Rede.enviar({"tipo": "grupo_aceitar"})
		_convite.visible = false)
	h.add_child(sim)
	var nao := Button.new()
	nao.text = "Recusar"
	nao.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nao.pressed.connect(func(): _convite.visible = false)
	h.add_child(nao)
	_convite.visible = false


# ------------------------------------------------------------------ janelas

func _janela(id: String, titulo: String, pos: Vector2, tam: Vector2) -> VBoxContainer:
	var p := _painel(pos, tam)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	var topo := HBoxContainer.new()
	v.add_child(topo)
	var t := _rotulo(titulo, 17, Color(1, 0.88, 0.5))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	topo.add_child(t)
	var x := Button.new()
	x.text = " X "
	x.focus_mode = Control.FOCUS_NONE
	x.pressed.connect(func(): p.visible = false)
	topo.add_child(x)
	p.visible = false
	_janelas[id] = p
	return v


func _rolagem(pai: Control, altura: float) -> VBoxContainer:
	var s := ScrollContainer.new()
	s.custom_minimum_size = Vector2(0, altura)
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pai.add_child(s)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	s.add_child(v)
	return v


func _montar_janelas() -> void:
	# Inventário e equipamento
	var inv := _janela("inventario", "Inventário e equipamento  (I)", Vector2(820, 90), Vector2(440, 0))
	var h := HBoxContainer.new()
	inv.add_child(h)
	_equip_box = VBoxContainer.new()
	_equip_box.custom_minimum_size = Vector2(130, 0)
	h.add_child(_equip_box)
	_inv_grid = GridContainer.new()
	_inv_grid.columns = 5
	h.add_child(_inv_grid)
	for i in 30:
		var b := Button.new()
		b.custom_minimum_size = Vector2(52, 44)
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 9)
		b.focus_mode = Control.FOCUS_NONE
		b.gui_input.connect(_clique_item.bind(i))
		_inv_grid.add_child(b)
	_atrib_txt = _rotulo("", 13)
	inv.add_child(_atrib_txt)
	var dica := _rotulo("Clique esquerdo: usar/equipar · Clique direito: opções", 11, Color(1, 1, 1, 0.6))
	inv.add_child(dica)
	_menu_item = PopupMenu.new()
	_menu_item.add_item("Usar / equipar", 0)
	_menu_item.add_item("Descartar", 1)
	_menu_item.id_pressed.connect(_menu_item_escolhido)
	add_child(_menu_item)

	# Skills
	var sk := _janela("skills", "Skills  (K)", Vector2(330, 90), Vector2(480, 0))
	_pontos_txt = _rotulo("", 14, Color(0.7, 1, 0.7))
	sk.add_child(_pontos_txt)
	_skills_box = _rolagem(sk, 420)

	# Missões
	var mi := _janela("missoes", "Missões  (L)", Vector2(330, 90), Vector2(460, 0))
	_missoes_box = _rolagem(mi, 380)

	# NPC
	var npc := _janela("npc", "", Vector2(340, 80), Vector2(480, 0))
	_npc_titulo = npc.get_child(0).get_child(0)
	_npc_box = _rolagem(npc, 430)

	# Grupo
	var g := _janela("grupo", "Grupo  (G)", Vector2(330, 120), Vector2(320, 0))
	g.add_child(_rotulo("Convidar jogador pelo nome:", 13))
	_campo_convite = LineEdit.new()
	_campo_convite.placeholder_text = "Nome do personagem"
	g.add_child(_campo_convite)
	var bc := Button.new()
	bc.text = "Convidar"
	bc.pressed.connect(_convidar)
	_campo_convite.text_submitted.connect(func(_t): _convidar())
	g.add_child(bc)
	var bs := Button.new()
	bs.text = "Sair do grupo"
	bs.pressed.connect(func(): Rede.enviar({"tipo": "grupo_sair"}))
	g.add_child(bs)

	# Opções
	var op := _janela("opcoes", "Opções  (O)", Vector2(440, 120), Vector2(380, 0))
	op.add_child(_rotulo("Resolução 3D (menor = mais FPS)", 13))
	var esc := HSlider.new()
	esc.min_value = 0.6
	esc.max_value = 1.0
	esc.step = 0.05
	esc.value = Opcoes.escala
	var esc_txt := _rotulo("%d%%" % int(Opcoes.escala * 100), 12)
	esc.value_changed.connect(func(v):
		Opcoes.escala = v
		esc_txt.text = "%d%%" % int(v * 100)
		Opcoes.aplicar()
		Opcoes.salvar())
	op.add_child(esc)
	op.add_child(esc_txt)
	var som := CheckBox.new()
	som.text = "Sombras"
	som.button_pressed = Opcoes.sombras
	som.toggled.connect(func(v):
		Opcoes.sombras = v
		Opcoes.aplicar()
		Opcoes.salvar())
	op.add_child(som)
	op.add_child(_rotulo("Distância de visão", 13))
	var dist := OptionButton.new()
	for d in ["curta", "media", "longa"]:
		dist.add_item({"curta": "Curta", "media": "Média", "longa": "Longa"}[d])
	dist.selected = ["curta", "media", "longa"].find(Opcoes.distancia)
	dist.item_selected.connect(func(i):
		Opcoes.distancia = ["curta", "media", "longa"][i]
		Opcoes.aplicar()
		Opcoes.salvar())
	op.add_child(dist)
	var fps := CheckBox.new()
	fps.text = "Mostrar FPS"
	fps.button_pressed = Opcoes.mostrar_fps
	fps.toggled.connect(func(v):
		Opcoes.mostrar_fps = v
		Opcoes.salvar())
	op.add_child(fps)
	op.add_child(HSeparator.new())
	var sair := Button.new()
	sair.text = "Sair para a tela de login"
	sair.pressed.connect(func(): sair_do_jogo.emit())
	op.add_child(sair)
	var fechar := Button.new()
	fechar.text = "Fechar o jogo"
	fechar.pressed.connect(func(): get_tree().quit())
	op.add_child(fechar)


func alternar(id: String) -> void:
	if _janelas.has(id):
		_janelas[id].visible = not _janelas[id].visible
		if id == "grupo" and _janelas[id].visible:
			_campo_convite.grab_focus()


func fechar_janelas() -> bool:
	var fechou := false
	for j in _janelas.values():
		if j.visible:
			j.visible = false
			fechou = true
	return fechou


func digitando() -> bool:
	return get_viewport().gui_get_focus_owner() is LineEdit


# ------------------------------------------------------------------ dados

func atualizar_eu(e: Dictionary, qtd_online: int, zona: String) -> void:
	eu = e
	var nivel := int(e.get("nivel", 1))
	_nome.text = "%s   %s" % [dados_personagem.get("nome", ""), NOMES_CLASSE.get(dados_personagem.get("classe", ""), "")]
	_nivel_txt.text = "Nv %d" % nivel
	_hp.max_value = maxf(1, e.get("hp_max", 1))
	_hp.value = e.get("hp", 0)
	_hp_txt.text = "%d / %d" % [int(e.get("hp", 0)), int(e.get("hp_max", 0))]
	_mp.max_value = maxf(1, e.get("mp_max", 1))
	_mp.value = e.get("mp", 0)
	_mp_txt.text = "%d / %d" % [int(e.get("mp", 0)), int(e.get("mp_max", 0))]
	_xp.max_value = maxf(1, e.get("xp_prox", 1))
	_xp.value = e.get("xp", 0)
	_xp_txt.text = "XP %d / %d" % [int(e.get("xp", 0)), int(e.get("xp_prox", 0))]
	var efs: Array = []
	for ef in e.get("efeitos", []):
		efs.append("%s %.0fs" % [ef.get("t", ""), float(ef.get("resta", 0))])
	_efeitos_txt.text = "  ".join(efs)
	_efeitos_txt.visible = not efs.is_empty()

	var conj = e.get("conj", null)
	if conj is Dictionary:
		_conj.visible = true
		var dur := maxf(0.01, float(conj.get("dur", 1)))
		_conj.max_value = dur
		_conj.value = dur - float(conj.get("resta", 0))
		_conj_txt.text = _nome_skill(conj.get("skill", ""))
	else:
		_conj.visible = false

	var rec: Dictionary = e.get("rec", {})
	var gcd := float(e.get("gcd", 0))
	var agora := Time.get_ticks_msec() / 1000.0
	_pronta_em.clear()
	for id in rec:
		_pronta_em[id] = agora + float(rec[id])
	_gcd_ate = agora + gcd
	for i in 6:
		var txt := ""
		if i < barra_skills.size():
			var r := float(rec.get(barra_skills[i]["id"], 0))
			if barra_skills[i].get("liberada", true):
				r = maxf(r, gcd)
			if r > 0.15:
				txt = ("%.1f" % r) if r < 3 else str(int(ceil(r)))
		_rec_txt[i].text = txt
		_botoes_skill[i].modulate = Color(0.55, 0.55, 0.6) if txt != "" else Color.WHITE
	var pocao := float(e.get("pocao", 0))
	for b in _pocoes:
		b.modulate = Color(0.55, 0.55, 0.6) if pocao > 0.05 else Color.WHITE

	_morte.visible = e.get("morto", false)
	_zona_txt.text = zona
	var linhas := []
	linhas.append("Jogadores por perto: %d" % qtd_online)
	linhas.append("Moedas: %d" % int(e.get("ouro", 0)))
	if Opcoes.mostrar_fps:
		linhas.append("%d FPS" % Engine.get_frames_per_second())
	_canto.text = "\n".join(linhas)
	if _atrib_txt and ficha.has("atributos"):
		_atualizar_atributos()


func atualizar_alvo(info: Dictionary) -> void:
	if info.is_empty():
		_alvo_painel.visible = false
		return
	_alvo_painel.visible = true
	var cat: String = info.get("cat", "")
	var extra := ""
	if cat == "elite":
		extra = "  [Elite]"
	elif cat == "chefe":
		extra = "  [Chefe]"
	_alvo_nome.text = "%s  Nv %d%s" % [info.get("nome", "?"), int(info.get("nivel", 1)), extra]
	_alvo_hp.max_value = maxf(1, info.get("hp_max", 1))
	_alvo_hp.value = info.get("hp", 0)
	_alvo_txt.text = "%d / %d" % [int(info.get("hp", 0)), int(info.get("hp_max", 0))]
	if info.get("fora", false):
		_alvo_txt.text += "  (fora de alcance)"


func mensagem(texto: String, cor_nome := "sistema") -> void:
	# Mesma mensagem seguida: só aumenta o contador "(x2)" em vez de repetir.
	var n := _log.get_child_count()
	if n > 0:
		var ult: Label = _log.get_child(n - 1)
		if ult.get_meta("texto", "") == texto and not ult.is_queued_for_deletion():
			var vezes: int = ult.get_meta("vezes", 1) + 1
			ult.set_meta("vezes", vezes)
			ult.text = "%s (x%d)" % [texto, vezes]
			ult.modulate.a = 1.0
			var tw0: Tween = ult.get_meta("tween")
			if tw0:
				tw0.kill()
			_sumir(ult)
			return
	var l := _rotulo(texto, 14, CORES_MSG.get(cor_nome, Color.WHITE))
	l.set_meta("texto", texto)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(380, 0)
	_log.add_child(l)
	while _log.get_child_count() > 8:
		_log.get_child(0).queue_free()
		_log.remove_child(_log.get_child(0))
	_sumir(l)


func _sumir(l: Label) -> void:
	var tw := l.create_tween()
	tw.tween_interval(8.0)
	tw.tween_property(l, "modulate:a", 0.0, 1.5)
	tw.tween_callback(l.queue_free)
	l.set_meta("tween", tw)


func atualizar_ficha(f: Dictionary) -> void:
	ficha = f
	barra_skills.clear()
	for s in f.get("skills", []):
		if not s.get("passiva", false):
			barra_skills.append(s)
	for i in 6:
		var b: Button = _botoes_skill[i]
		if i < barra_skills.size():
			var s: Dictionary = barra_skills[i]
			b.text = ""
			b.disabled = not s.get("liberada", true)
			_icones_skill[i].definir(s.get("id", ""))
			_icones_skill[i].modulate = Color.WHITE if s.get("liberada", true) else Color(0.35, 0.35, 0.4)
			b.tooltip_text = "%s (grau %d)\nMP %d · recarga %ss · conjuração %ss · alcance %s m\n%s%s" % [
				s.get("nome", ""), int(s.get("rank", 1)), int(s.get("mp", 0)), _num(s.get("recarga", 0)),
				_num(s.get("conj", 0)), _num(s.get("alcance", 0)), s.get("desc", ""),
				"" if s.get("liberada", true) else "\nLibera no nível %d" % int(s.get("nivel", 1))]
		else:
			b.text = ""
			b.disabled = true
			b.tooltip_text = ""
			_icones_skill[i].definir("")
	_atualizar_pocoes()
	_atualizar_inventario()
	_atualizar_skills()
	_atualizar_missoes()


func _num(v) -> String:
	var f := float(v)
	return str(int(f)) if is_equal_approx(f, round(f)) else ("%.1f" % f).replace(".", ",")


func _abreviar(nome: String) -> String:
	var partes := nome.split(" ")
	if nome.length() <= 9:
		return nome
	var s := ""
	for p in partes:
		if p.length() > 2:
			s += p.substr(0, 4) + "."
	return s.substr(0, 11)


func _nome_skill(id: String) -> String:
	for s in ficha.get("skills", []):
		if s.get("id", "") == id:
			return s.get("nome", id)
	return id


func _atualizar_pocoes() -> void:
	for i in 2:
		var base: String = ["pocao_vida", "pocao_mana"][i]
		var qtd := 0
		for it in ficha.get("inventario", []):
			if it is Dictionary and it.get("b", "") == base:
				qtd += int(it.get("q", 1))
		_pocoes[i].get_meta("qtd").text = "%d" % qtd


func _texto_item(it: Dictionary) -> String:
	var linhas := [it.get("nome", "?")]
	var r := int(it.get("r", 0))
	linhas[0] += "  (%s)" % ["Comum", "Incomum", "Raro", "Épico"][clampi(r, 0, 3)]
	if it.has("n"):
		linhas.append("Nível do item %d" % int(it["n"]))
	if it.has("atq"):
		linhas.append("Ataque/Magia +%s" % _num(it["atq"]))
	if it.has("def"):
		linhas.append("Defesa +%s" % _num(it["def"]))
	var bo: Dictionary = it.get("bo", {})
	for k in bo:
		linhas.append("%s +%s" % [k.capitalize(), _num(bo[k])])
	if it.has("d"):
		linhas.append("Durabilidade %d%%" % int(it["d"]))
	if it.has("q") and int(it["q"]) > 1:
		linhas.append("Quantidade %d" % int(it["q"]))
	return "\n".join(linhas)


func _atualizar_inventario() -> void:
	var inv: Array = ficha.get("inventario", [])
	for i in 30:
		var b: Button = _inv_grid.get_child(i)
		var it = inv[i] if i < inv.size() else null
		if it is Dictionary:
			var q := int(it.get("q", 1))
			b.text = _abreviar(it.get("nome", "?")) + ("\nx%d" % q if q > 1 else "")
			b.add_theme_color_override("font_color", CORES_RARIDADE[clampi(int(it.get("r", 0)), 0, 3)])
			b.tooltip_text = _texto_item(it)
		else:
			b.text = ""
			b.tooltip_text = ""
	for c in _equip_box.get_children():
		c.queue_free()
	var equip: Dictionary = ficha.get("equip", {})
	for slot in SLOTS_EQUIP:
		var b := Button.new()
		b.custom_minimum_size = Vector2(130, 34)
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 11)
		b.focus_mode = Control.FOCUS_NONE
		var it = equip.get(slot, null)
		if it is Dictionary:
			b.text = "%s: %s" % [NOMES_EQUIP[slot], it.get("nome", "")]
			b.add_theme_color_override("font_color", CORES_RARIDADE[clampi(int(it.get("r", 0)), 0, 3)])
			b.tooltip_text = _texto_item(it) + "\n(clique para tirar)"
			b.pressed.connect(func(): Rede.enviar({"tipo": "desequipar", "equip": slot}))
		else:
			b.text = "%s: —" % NOMES_EQUIP[slot]
			b.disabled = true
		_equip_box.add_child(b)
	_atualizar_atributos()


func _atualizar_atributos() -> void:
	var a: Dictionary = ficha.get("atributos", {})
	_atrib_txt.text = "Ataque %s · Magia %s · Defesa %s · Crítico %s%% · Moedas %d" % [
		_num(a.get("ataque", 0)), _num(a.get("magia", 0)), _num(a.get("defesa", 0)),
		_num(a.get("critico", 0)), int(eu.get("ouro", 0))]


func _clique_item(ev: InputEvent, slot: int) -> void:
	if not (ev is InputEventMouseButton and ev.pressed):
		return
	var inv: Array = ficha.get("inventario", [])
	if slot >= inv.size() or not (inv[slot] is Dictionary):
		return
	if ev.button_index == MOUSE_BUTTON_LEFT:
		_usar_slot(slot)
	elif ev.button_index == MOUSE_BUTTON_RIGHT:
		_menu_slot = slot
		_menu_item.position = Vector2i(get_viewport().get_mouse_position())
		_menu_item.popup()


func _usar_slot(slot: int) -> void:
	var it: Dictionary = ficha["inventario"][slot]
	if it.get("tipo", "") == "equip":
		Rede.enviar({"tipo": "equipar", "slot": slot})
	elif it.get("tipo", "") == "consumivel":
		Rede.enviar({"tipo": "usar_item", "slot": slot})
	else:
		mensagem("%s é um material: serve para missões." % it.get("nome", "Isto"), "sistema")


func _menu_item_escolhido(id: int) -> void:
	if _menu_slot < 0:
		return
	if id == 0:
		_usar_slot(_menu_slot)
	else:
		Rede.enviar({"tipo": "descartar", "slot": _menu_slot})


func _atualizar_skills() -> void:
	for c in _skills_box.get_children():
		c.queue_free()
	var pontos := int(ficha.get("pontos", 0))
	_pontos_txt.text = "Pontos de skill: %d" % pontos
	for s in ficha.get("skills", []):
		var linha := HBoxContainer.new()
		var txt := _rotulo("%s%s  —  grau %d/5\n%s\n%s" % [
			s.get("nome", ""), "  (passiva)" if s.get("passiva", false) else "", int(s.get("rank", 0)),
			"Nível %d · MP %d · recarga %ss · conjuração %ss · alcance %s m" % [int(s.get("nivel", 1)), int(s.get("mp", 0)), _num(s.get("recarga", 0)), _num(s.get("conj", 0)), _num(s.get("alcance", 0))] if not s.get("passiva", false) else "Nível %d" % int(s.get("nivel", 1)),
			s.get("desc", "")], 12, Color.WHITE if s.get("liberada", true) else Color(0.6, 0.6, 0.6))
		txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		linha.add_child(txt)
		var b := Button.new()
		b.text = "+"
		b.custom_minimum_size = Vector2(36, 36)
		b.disabled = pontos <= 0 or not s.get("liberada", true) or int(s.get("rank", 0)) >= 5
		b.tooltip_text = "Gastar 1 ponto para melhorar (+12% de efeito)"
		var id: String = s.get("id", "")
		b.pressed.connect(func(): Rede.enviar({"tipo": "melhorar_skill", "skill": id}))
		linha.add_child(b)
		_skills_box.add_child(linha)
		_skills_box.add_child(HSeparator.new())


func _atualizar_missoes() -> void:
	for c in _missoes_box.get_children():
		c.queue_free()
	var rastreio: Array = []
	var missoes: Array = ficha.get("missoes", [])
	if missoes.is_empty():
		_missoes_box.add_child(_rotulo("Nenhuma missão ativa. Fale com os moradores da vila (tecla T perto deles).", 13))
	for m in missoes:
		var objs: Array = []
		for o in m.get("obj", []):
			objs.append("• %s: %d/%d" % [o.get("texto", ""), int(o.get("atual", 0)), int(o.get("qtd", 1))])
		var estado := "  ✔ pronta para entregar" if m.get("completa", false) else ""
		var l := _rotulo("%s%s\n%s" % [m.get("nome", ""), estado, "\n".join(objs)], 13)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_missoes_box.add_child(l)
		var b := Button.new()
		b.text = "Abandonar"
		var id := int(m.get("id", 0))
		b.pressed.connect(func(): Rede.enviar({"tipo": "abandonar_missao", "missao": id}))
		_missoes_box.add_child(b)
		_missoes_box.add_child(HSeparator.new())
		rastreio.append("%s%s\n%s" % [m.get("nome", ""), " ✔" if m.get("completa", false) else "", "\n".join(objs)])
	_rastreador.text = "\n\n".join(rastreio.slice(0, 3))


func abrir_npc(d: Dictionary) -> void:
	var npc: Dictionary = d.get("npc", {})
	npc_aberto = npc.get("id", "")
	_npc_titulo.text = npc.get("nome", "")
	for c in _npc_box.get_children():
		c.queue_free()
	var fala := _rotulo("\"%s\"" % npc.get("fala", "..."), 14, Color(0.95, 0.95, 0.85))
	fala.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_npc_box.add_child(fala)
	for m in d.get("entregaveis", []):
		var b := Button.new()
		b.text = "Entregar: %s" % m.get("nome", "")
		var id := int(m.get("id", 0))
		b.pressed.connect(func(): Rede.enviar({"tipo": "entregar_missao", "missao": id, "npc": npc_aberto}))
		_npc_box.add_child(b)
	for m in d.get("disponiveis", []):
		_npc_box.add_child(HSeparator.new())
		var t := _rotulo("%s  (nível %d)\n%s\nObjetivos: %s\nRecompensa: %d XP, %d moedas%s" % [
			m.get("nome", ""), int(m.get("nivel", 1)), m.get("texto", ""), ", ".join(m.get("objetivos", [])),
			int(m.get("xp", 0)), int(m.get("ouro", 0)),
			(", " + ", ".join(m.get("itens", []))) if not m.get("itens", []).is_empty() else ""], 13)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_npc_box.add_child(t)
		var b := Button.new()
		b.text = "Aceitar missão"
		var id := int(m.get("id", 0))
		b.pressed.connect(func(): Rede.enviar({"tipo": "aceitar_missao", "missao": id, "npc": npc_aberto}))
		_npc_box.add_child(b)
	var loja: Array = d.get("loja", [])
	if not loja.is_empty():
		_npc_box.add_child(HSeparator.new())
		_npc_box.add_child(_rotulo("Loja", 15, Color(1, 0.85, 0.3)))
		for it in loja:
			var h := HBoxContainer.new()
			var l := _rotulo("%s — %d moedas" % [it.get("nome", ""), int(it.get("preco", 0))], 13)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(l)
			for q in [1, 5]:
				var b := Button.new()
				b.text = "Comprar %d" % q
				var item: String = it.get("item", "")
				b.pressed.connect(func(): Rede.enviar({"tipo": "comprar", "npc": npc_aberto, "item": item, "qtd": q}))
				h.add_child(b)
			_npc_box.add_child(h)
	if d.get("repara", false):
		var b := Button.new()
		b.text = "Reparar todo o equipamento"
		b.pressed.connect(func(): Rede.enviar({"tipo": "reparar", "npc": npc_aberto}))
		_npc_box.add_child(b)
	_janelas["npc"].visible = true


func atualizar_grupo(d: Dictionary) -> void:
	for c in _grupo_box.get_children():
		c.queue_free()
	var membros: Array = d.get("membros", [])
	if membros.size() <= 1:
		return
	_grupo_box.add_child(_rotulo("Grupo", 13, Color(0.7, 0.9, 1)))
	for m in membros:
		if int(m.get("id", 0)) == int(dados_personagem.get("id", 0)):
			continue
		var l := _rotulo("%s%s · Nv %d" % ["★ " if int(m.get("id", 0)) == int(d.get("lider", 0)) else "", m.get("nome", ""), int(m.get("nivel", 1))], 12)
		_grupo_box.add_child(l)
		var b := _barra(Color(0.3, 0.75, 0.3), 8)
		b.max_value = maxf(1, m.get("hp_max", 1))
		b.value = m.get("hp", 0)
		_grupo_box.add_child(b)


func convite_grupo(de: String) -> void:
	_convite_txt.text = "%s te convidou para um grupo." % de
	_convite.visible = true


func _convidar() -> void:
	var nome := _campo_convite.text.strip_edges()
	if nome == "":
		return
	Rede.enviar({"tipo": "grupo_convidar", "nome": nome})
	_campo_convite.text = ""
	_campo_convite.release_focus()


# ------------------------------------------------------------------ ações

func usar_skill(i: int) -> void:
	if i >= barra_skills.size():
		return
	var s: Dictionary = barra_skills[i]
	if not s.get("liberada", true):
		mensagem("%s libera no nível %d." % [s.get("nome", ""), int(s.get("nivel", 1))], "erro")
		return
	# Ainda em recarga: ignora o aperto (o número no botão já mostra).
	var agora := Time.get_ticks_msec() / 1000.0
	if agora < float(_pronta_em.get(s.get("id", ""), 0.0)) - 0.1 or agora < _gcd_ate - 0.1:
		_piscar(_botoes_skill[i])
		return
	if float(s.get("conj", 0)) > 0:
		# Skills com conjuração exigem ficar parado: para antes de pedir.
		parar_para_conjurar.emit()
	Rede.enviar({"tipo": "usar_skill", "skill": s.get("id", ""), "alvo": alvo_id})


func _piscar(b: Control) -> void:
	b.pivot_offset = b.size / 2
	var tw := b.create_tween()
	tw.tween_property(b, "scale", Vector2(0.9, 0.9), 0.06)
	tw.tween_property(b, "scale", Vector2.ONE, 0.08)


func usar_pocao(base: String) -> void:
	var inv: Array = ficha.get("inventario", [])
	for i in inv.size():
		if inv[i] is Dictionary and inv[i].get("b", "") == base:
			Rede.enviar({"tipo": "usar_item", "slot": i})
			return
	mensagem("Você não tem essa poção. Compre com a Herbalista Ilo.", "erro")
