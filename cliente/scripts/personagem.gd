# Um personagem na tela (jogador ou NPC): modelo 3D com animações, nome
# flutuante, barra de vida e sombra simples.
# Modelos: pacote KayKit Adventurers (CC0). O cliente só escolhe o visual;
# tudo que importa (posição, vida, dano) vem do servidor.
extends Node3D

const MODELOS := {
	"guerreiro": {"glb": "res://modelos/personagens/Knight.glb", "esconder": ["Knight_Helmet", "2H_Sword", "1H_Sword_Offhand", "Badge_Shield", "Rectangle_Shield", "Spike_Shield"], "textura": ""},
	"mago": {"glb": "res://modelos/personagens/Mage.glb", "esconder": ["1H_Wand", "Spellbook", "Spellbook_open"], "textura": ""},
	"sacerdote": {"glb": "res://modelos/personagens/Mage.glb", "esconder": ["Mage_Hat", "1H_Wand", "Spellbook_open", "2H_Staff"], "textura": "res://modelos/personagens/sacerdote_texture.png"},
	# NPCs da vila
	"npc_mirela": {"glb": "res://modelos/personagens/Mage.glb", "esconder": ["1H_Wand", "Spellbook", "Spellbook_open", "2H_Staff"], "textura": ""},
	"npc_tessa": {"glb": "res://modelos/personagens/Knight.glb", "esconder": ["2H_Sword", "1H_Sword_Offhand", "Badge_Shield", "Rectangle_Shield", "Round_Shield"], "textura": ""},
	"npc_ilo": {"glb": "res://modelos/personagens/Rogue_Hooded.glb", "esconder": [], "textura": ""},
	"npc_borin": {"glb": "res://modelos/personagens/Barbarian.glb", "esconder": [], "textura": ""},
}
const ATAQUE := {"guerreiro": "1H_Melee_Attack_Chop", "mago": "Spellcast_Shoot", "sacerdote": "Spellcast_Shoot"}

static var _cache := {}
static var _materiais := {}

var classe := ""
var eu := false
var morto := false
var hp := 1
var hp_max := 1
var alvo_pos := Vector3.ZERO
var alvo_rot := 0.0
var velocidade := 0.0

var _ap: AnimationPlayer
var _anim_atual := ""
var _acao_ate := 0.0        # até quando uma animação de ação (ataque, ferido) tem prioridade
var _conjurando := false
var _rotulo: Label3D
var _barra: Sprite3D
var _barra_img: Image
var _anel: MeshInstance3D
var _ultima_pos := Vector3.ZERO
var _lod_tempo := 0.0
var _longe := false
var destaque := false        # mouse em cima: mostra o nome


func configurar(nome: String, cls: String, e_eu: bool, nivel: int = 0, subtitulo: String = "") -> void:
	classe = cls
	eu = e_eu
	var def: Dictionary = MODELOS.get(cls, MODELOS["guerreiro"])
	var modelo: Node3D = null
	if not _cache.has(def["glb"]):
		_cache[def["glb"]] = load(def["glb"])
	var cena: PackedScene = _cache[def["glb"]]
	if cena:
		modelo = cena.instantiate()
		modelo.scale = Vector3.ONE * 0.95
		add_child(modelo)
		for n in def["esconder"]:
			var no := modelo.find_child(n, true, false)
			if no:
				no.queue_free()
		if def["textura"] != "":
			if not _materiais.has(def["textura"]):
				var m := StandardMaterial3D.new()
				m.albedo_texture = load(def["textura"])
				_materiais[def["textura"]] = m
			for mi in modelo.find_children("*", "MeshInstance3D", true, false):
				mi.material_override = _materiais[def["textura"]]
		# Só o seu personagem projeta sombra de verdade; os outros usam o disco.
		for mi in modelo.find_children("*", "MeshInstance3D", true, false):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if eu else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ap = modelo.find_child("AnimationPlayer", true, false)
		if _ap:
			for a in ["Idle", "Walking_A", "Running_A", "Spellcasting", "2H_Melee_Idle"]:
				if _ap.has_animation(a):
					_ap.get_animation(a).loop_mode = Animation.LOOP_LINEAR
			_tocar("Idle")
	else:
		var corpo := MeshInstance3D.new()
		corpo.mesh = CapsuleMesh.new()
		corpo.position.y = 0.9
		add_child(corpo)

	_sombra_simples()

	_rotulo = Label3D.new()
	_rotulo.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_rotulo.no_depth_test = true
	_rotulo.position = Vector3(0, 2.45, 0)
	_rotulo.font_size = 36
	_rotulo.pixel_size = 0.0006
	_rotulo.fixed_size = true
	_rotulo.outline_size = 10
	_rotulo.modulate = Color(1, 0.88, 0.3) if eu else (Color(0.75, 1, 0.75) if cls.begins_with("npc_") else Color.WHITE)
	_rotulo.text = nome if nivel <= 0 else "%s  Nv %d" % [nome, nivel]
	if subtitulo != "":
		_rotulo.text += "\n<" + subtitulo + ">"
	add_child(_rotulo)

	if not cls.begins_with("npc_"):
		_barra_img = Image.create(48, 5, false, Image.FORMAT_RGBA8)
		_barra = Sprite3D.new()
		_barra.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_barra.no_depth_test = true
		_barra.pixel_size = 0.0016
		_barra.fixed_size = true
		_barra.position = Vector3(0, 2.2, 0)
		_barra.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		add_child(_barra)
		_desenhar_barra()


func _sombra_simples() -> void:
	var disco := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.1, 1.1)
	q.orientation = PlaneMesh.FACE_Y
	disco.mesh = q
	disco.position.y = 0.03
	disco.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	disco.material_override = Efeitos.material_disco()
	add_child(disco)


func definir_nome(nome: String, nivel: int) -> void:
	if _rotulo:
		_rotulo.text = "%s  Nv %d" % [nome, nivel]


func definir_vida(v: int, vmax: int, esta_morto: bool) -> void:
	var mudou := v != hp or vmax != hp_max
	hp = v
	hp_max = maxi(vmax, 1)
	if mudou:
		_desenhar_barra()
	if esta_morto and not morto:
		morrer()
	elif not esta_morto and morto:
		reviver()


func _desenhar_barra() -> void:
	if _barra_img == null:
		return
	var w := _barra_img.get_width()
	var h := _barra_img.get_height()
	_barra_img.fill(Color(0, 0, 0, 0.75))
	var cheio := int(round(float(w - 2) * clampf(float(hp) / float(hp_max), 0, 1)))
	var cor := Color(0.3, 0.85, 0.3) if eu else Color(0.85, 0.2, 0.2)
	if cheio > 0:
		_barra_img.fill_rect(Rect2i(1, 1, cheio, h - 2), cor)
	if _barra.texture == null:
		_barra.texture = ImageTexture.create_from_image(_barra_img)
	else:
		(_barra.texture as ImageTexture).update(_barra_img)
	# Barra só aparece quando não está com vida cheia (menos poluição)
	_barra.visible = hp < hp_max and not morto


func selecionar(sim: bool) -> void:
	if sim and _anel == null:
		_anel = Efeitos.anel_selecao(Color(1, 0.85, 0.2))
		add_child(_anel)
	elif not sim and _anel:
		_anel.queue_free()
		_anel = null


func _tocar(nome: String, blend := 0.15) -> void:
	if _ap == null or _anim_atual == nome or not _ap.has_animation(nome):
		return
	_anim_atual = nome
	_ap.play(nome, blend)


func acao_atacar() -> void:
	if morto:
		return
	_tocar_acao(ATAQUE.get(classe, "1H_Melee_Attack_Chop"))


func acao_ferido() -> void:
	if morto or _conjurando or Time.get_ticks_msec() / 1000.0 < _acao_ate:
		return
	_tocar_acao("Hit_A")


func _tocar_acao(nome: String) -> void:
	if _ap == null or not _ap.has_animation(nome):
		return
	_anim_atual = ""
	_tocar(nome, 0.08)
	_acao_ate = Time.get_ticks_msec() / 1000.0 + _ap.get_animation(nome).length * 0.9


func conjurar(sim: bool) -> void:
	_conjurando = sim
	if sim and not morto:
		_tocar("Spellcasting")


func morrer() -> void:
	morto = true
	_conjurando = false
	if _barra:
		_barra.visible = false
	if _ap and _ap.has_animation("Death_A"):
		_anim_atual = ""
		_tocar("Death_A", 0.1)


func reviver() -> void:
	morto = false
	_anim_atual = ""
	_tocar("Idle")
	_desenhar_barra()


func _process(delta: float) -> void:
	# Velocidade estimada pelo deslocamento (para escolher andar/correr)
	var desloc := Vector2(position.x - _ultima_pos.x, position.z - _ultima_pos.z).length()
	_ultima_pos = position
	if delta > 0:
		velocidade = lerpf(velocidade, desloc / delta, 1.0 - exp(-10.0 * delta))
	if _ap == null or morto:
		return
	if Time.get_ticks_msec() / 1000.0 < _acao_ate:
		return
	if velocidade > 3.0:
		_conjurando = false
		_tocar("Running_A")
	elif velocidade > 0.4:
		_conjurando = false
		_tocar("Walking_A")
	elif _conjurando:
		_tocar("Spellcasting")
	else:
		_tocar("Idle")


# Personagens longe (mais de 30 m) animam a 10 quadros por segundo.
func atualizar_lod(dist: float, delta: float) -> void:
	# Nomes só de quem está perto, selecionado ou com o mouse em cima.
	_rotulo.visible = eu or destaque or _anel != null or dist < (16.0 if classe.begins_with("npc_") else 20.0)
	if _ap == null:
		return
	var longe := dist > 30.0
	if longe != _longe:
		_longe = longe
		_ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL if longe else AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
		_lod_tempo = 0.0
	if longe:
		_lod_tempo += delta
		if _lod_tempo >= 0.1:
			_ap.advance(_lod_tempo)
			_lod_tempo = 0.0
	visible = dist < Opcoes.distancia_m() + 10.0
