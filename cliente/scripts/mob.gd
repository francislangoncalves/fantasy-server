# Um mob na tela. Os modelos são montados por código com formas low-poly
# (poucos triângulos = leve). Posição, vida e morte vêm do servidor.
extends Node3D

static var _mats := {}

var tipo := ""
var categoria := "normal"
var hp := 1
var hp_max := 1
var morto := false
var alvo_pos := Vector3.ZERO
var alvo_rot := 0.0
var raio := 0.5            # tamanho, usado para o anel de seleção

var _corpo: Node3D         # parte que balança/pula
var _asas: Array = []
var _rotulo: Label3D
var _barra: Sprite3D
var _barra_img: Image
var _anel: MeshInstance3D
var destaque := false        # mouse em cima: mostra o nome
var _t := 0.0
var _velocidade := 0.0
var _ultima := Vector3.ZERO
var _voa := false


static func _mat(cor: Color) -> StandardMaterial3D:
	if not _mats.has(cor):
		var m := StandardMaterial3D.new()
		m.albedo_color = cor
		m.roughness = 0.85
		if cor.a < 1.0:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mats[cor] = m
	return _mats[cor]


func _parte(mesh: Mesh, pos: Vector3, cor: Color, escala := Vector3.ONE, rot := Vector3.ZERO, pai: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.scale = escala
	mi.rotation_degrees = rot
	mi.material_override = _mat(cor)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(pai if pai else _corpo).add_child(mi)
	return mi


func _esfera(r: float, pos: Vector3, cor: Color, escala := Vector3.ONE, pai: Node3D = null) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2
	s.radial_segments = 8
	s.rings = 4
	return _parte(s, pos, cor, escala, Vector3.ZERO, pai)


func _caixa(t: Vector3, pos: Vector3, cor: Color, rot := Vector3.ZERO, pai: Node3D = null) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = t
	return _parte(b, pos, cor, Vector3.ONE, rot, pai)


func _cone(r: float, h: float, pos: Vector3, cor: Color, rot := Vector3.ZERO, pai: Node3D = null) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 6
	c.rings = 1
	return _parte(c, pos, cor, Vector3.ONE, rot, pai)


func _cilindro(r: float, h: float, pos: Vector3, cor: Color, rot := Vector3.ZERO, pai: Node3D = null) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 6
	c.rings = 1
	return _parte(c, pos, cor, Vector3.ONE, rot, pai)


func _olhos(y: float, z: float, sep: float, r: float, cor := Color(0.08, 0.08, 0.08)) -> void:
	_esfera(r, Vector3(-sep, y, z), cor)
	_esfera(r, Vector3(sep, y, z), cor)


func configurar(dados: Dictionary) -> void:
	tipo = dados.get("t", "")
	categoria = dados.get("cat", "normal")
	_corpo = Node3D.new()
	add_child(_corpo)
	_montar(tipo)
	if categoria == "elite":
		_corpo.scale *= 1.25
	elif categoria == "chefe":
		_corpo.scale *= 1.15

	var sombra := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(raio * 2.4, raio * 2.4)
	q.orientation = PlaneMesh.FACE_Y
	sombra.mesh = q
	sombra.position.y = 0.03
	sombra.material_override = Efeitos.material_disco()
	add_child(sombra)

	var altura := 1.0 + raio * 1.6
	_rotulo = Label3D.new()
	_rotulo.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_rotulo.no_depth_test = true
	_rotulo.font_size = 32
	_rotulo.pixel_size = 0.0006
	_rotulo.fixed_size = true
	_rotulo.outline_size = 10
	_rotulo.position = Vector3(0, altura + 0.35, 0)
	var cor_nome := Color(1, 0.75, 0.75)
	if categoria == "elite":
		cor_nome = Color(1, 0.6, 0.2)
	elif categoria == "chefe":
		cor_nome = Color(1, 0.3, 0.3)
	if tipo == "boneco":
		cor_nome = Color(0.9, 0.9, 0.9)
	_rotulo.modulate = cor_nome
	_rotulo.text = "%s  Nv %d" % [dados.get("n", tipo), int(dados.get("nv", 1))]
	add_child(_rotulo)

	_barra_img = Image.create(48, 5, false, Image.FORMAT_RGBA8)
	_barra = Sprite3D.new()
	_barra.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_barra.no_depth_test = true
	_barra.pixel_size = 0.0016
	_barra.fixed_size = true
	_barra.position = Vector3(0, altura + 0.1, 0)
	_barra.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	add_child(_barra)
	definir_vida(int(dados.get("hp", 1)), int(dados.get("hp_max", 1)), dados.get("morto", false))


func _montar(t: String) -> void:
	match t:
		"coelho":
			raio = 0.4
			var musgo := Color(0.45, 0.62, 0.32)
			_esfera(0.32, Vector3(0, 0.32, 0), musgo, Vector3(1, 0.9, 1.25))
			_esfera(0.2, Vector3(0, 0.55, 0.3), musgo)
			_caixa(Vector3(0.07, 0.35, 0.12), Vector3(-0.08, 0.85, 0.27), musgo, Vector3(-10, 0, -8))
			_caixa(Vector3(0.07, 0.35, 0.12), Vector3(0.08, 0.85, 0.27), musgo, Vector3(-10, 0, 8))
			_esfera(0.09, Vector3(0, 0.38, -0.4), Color(0.85, 0.9, 0.75))
			_olhos(0.6, 0.47, 0.08, 0.035)
		"broto", "broto_invocado":
			raio = 0.35
			var caule := Color(0.55, 0.42, 0.25) if t == "broto" else Color(0.35, 0.22, 0.2)
			var folha := Color(0.4, 0.78, 0.3) if t == "broto" else Color(0.25, 0.5, 0.2)
			_esfera(0.3, Vector3(0, 0.3, 0), caule, Vector3(1, 1.1, 1))
			_esfera(0.22, Vector3(-0.2, 0.75, 0), folha, Vector3(1.3, 0.3, 0.7))
			_esfera(0.22, Vector3(0.2, 0.75, 0), folha, Vector3(1.3, 0.3, 0.7))
			_olhos(0.38, 0.26, 0.09, 0.04)
			if t == "broto_invocado":
				for i in 5:
					var a := i * TAU / 5
					_cone(0.05, 0.25, Vector3(cos(a) * 0.28, 0.3, sin(a) * 0.28), Color(0.6, 0.15, 0.15), Vector3(0, 0, 90).rotated(Vector3.UP, a))
		"javali":
			raio = 0.55
			var pelo := Color(0.45, 0.43, 0.42)
			_caixa(Vector3(0.6, 0.55, 1.0), Vector3(0, 0.6, 0), pelo)
			_caixa(Vector3(0.45, 0.42, 0.4), Vector3(0, 0.62, 0.65), pelo)
			_caixa(Vector3(0.22, 0.18, 0.15), Vector3(0, 0.55, 0.9), Color(0.75, 0.55, 0.55))
			_cone(0.04, 0.22, Vector3(-0.16, 0.5, 0.88), Color(0.95, 0.92, 0.85), Vector3(60, 0, 0))
			_cone(0.04, 0.22, Vector3(0.16, 0.5, 0.88), Color(0.95, 0.92, 0.85), Vector3(60, 0, 0))
			for x in [-0.2, 0.2]:
				for z in [-0.32, 0.32]:
					_caixa(Vector3(0.14, 0.35, 0.14), Vector3(x, 0.17, z), Color(0.3, 0.28, 0.27))
			_caixa(Vector3(0.12, 0.25, 0.5), Vector3(0, 0.95, 0), Color(0.3, 0.28, 0.27))
			_olhos(0.72, 0.86, 0.14, 0.04)
		"gosma", "gotinha":
			raio = 0.5 if t == "gosma" else 0.3
			var s := 1.0 if t == "gosma" else 0.55
			_esfera(0.5 * s, Vector3(0, 0.38 * s, 0), Color(0.35, 0.65, 0.95, 0.8), Vector3(1.1, 0.8, 1.1))
			_esfera(0.18 * s, Vector3(0, 0.38 * s, 0), Color(0.75, 0.95, 1.0))
			_olhos(0.5 * s, 0.4 * s, 0.14 * s, 0.06 * s)
		"corvo":
			raio = 0.4
			_voa = true
			var preto := Color(0.12, 0.12, 0.16)
			_esfera(0.25, Vector3(0, 1.3, 0), preto, Vector3(0.9, 0.9, 1.3))
			_esfera(0.15, Vector3(0, 1.45, 0.3), preto)
			_cone(0.06, 0.2, Vector3(0, 1.43, 0.5), Color(0.95, 0.75, 0.2), Vector3(90, 0, 0))
			_asas.append(_caixa(Vector3(0.6, 0.04, 0.3), Vector3(-0.35, 1.32, 0), preto))
			_asas.append(_caixa(Vector3(0.6, 0.04, 0.3), Vector3(0.35, 1.32, 0), preto))
			_olhos(1.5, 0.42, 0.07, 0.03, Color(0.95, 0.85, 0.2))
		"lobo", "alfa":
			raio = 0.55
			var pelo := Color(0.62, 0.64, 0.68) if t == "lobo" else Color(0.3, 0.31, 0.36)
			_caixa(Vector3(0.5, 0.5, 1.05), Vector3(0, 0.75, 0), pelo)
			_caixa(Vector3(0.42, 0.4, 0.42), Vector3(0, 0.95, 0.65), pelo)
			_caixa(Vector3(0.22, 0.2, 0.3), Vector3(0, 0.88, 0.95), pelo)
			_cone(0.09, 0.22, Vector3(-0.13, 1.25, 0.6), pelo)
			_cone(0.09, 0.22, Vector3(0.13, 1.25, 0.6), pelo)
			_caixa(Vector3(0.12, 0.12, 0.6), Vector3(0, 0.95, -0.7), pelo, Vector3(-30, 0, 0))
			for x in [-0.17, 0.17]:
				for z in [-0.38, 0.38]:
					_caixa(Vector3(0.13, 0.55, 0.13), Vector3(x, 0.27, z), pelo.darkened(0.2))
			_olhos(1.02, 0.87, 0.12, 0.045, Color(1, 0.25, 0.2) if t == "alfa" else Color(0.9, 0.9, 0.4))
		"duende":
			raio = 0.4
			var pele := Color(0.45, 0.6, 0.3)
			_cilindro(0.25, 0.6, Vector3(0, 0.55, 0), Color(0.6, 0.35, 0.2))
			_esfera(0.25, Vector3(0, 1.05, 0), pele)
			_cone(0.08, 0.35, Vector3(-0.3, 1.1, 0), pele, Vector3(0, 0, 80))
			_cone(0.08, 0.35, Vector3(0.3, 1.1, 0), pele, Vector3(0, 0, -80))
			_caixa(Vector3(0.25, 0.2, 0.25), Vector3(0.35, 0.6, 0.15), Color(0.55, 0.4, 0.3), Vector3(20, 30, 10))
			_caixa(Vector3(0.1, 0.3, 0.1), Vector3(-0.1, 0.12, 0), Color(0.3, 0.2, 0.15))
			_caixa(Vector3(0.1, 0.3, 0.1), Vector3(0.1, 0.12, 0), Color(0.3, 0.2, 0.15))
			_olhos(1.1, 0.22, 0.09, 0.05, Color(1, 0.8, 0.1))
		"golem":
			raio = 1.0
			var barro := Color(0.6, 0.42, 0.3)
			_caixa(Vector3(1.4, 1.3, 1.0), Vector3(0, 1.6, 0), barro)
			_caixa(Vector3(0.8, 0.7, 0.7), Vector3(0, 2.6, 0.05), barro.lightened(0.1))
			_caixa(Vector3(0.45, 1.3, 0.45), Vector3(-0.95, 1.4, 0.1), barro.darkened(0.1), Vector3(0, 0, 8))
			_caixa(Vector3(0.45, 1.3, 0.45), Vector3(0.95, 1.4, 0.1), barro.darkened(0.1), Vector3(0, 0, -8))
			_caixa(Vector3(0.5, 0.9, 0.5), Vector3(-0.35, 0.45, 0), barro.darkened(0.2))
			_caixa(Vector3(0.5, 0.9, 0.5), Vector3(0.35, 0.45, 0), barro.darkened(0.2))
			_esfera(0.18, Vector3(0, 1.7, 0.48), Color(1, 0.55, 0.2))
			_olhos(2.7, 0.4, 0.17, 0.07, Color(1, 0.6, 0.2))
		"rainha":
			raio = 1.5
			var verde := Color(0.25, 0.5, 0.25)
			_cone(1.1, 2.4, Vector3(0, 1.2, 0), verde)
			_cilindro(0.3, 1.0, Vector3(0, 2.7, 0), Color(0.35, 0.6, 0.3))
			_esfera(0.35, Vector3(0, 3.45, 0), Color(0.6, 0.85, 0.55))
			for i in 7:
				var a := i * TAU / 7
				_cone(0.07, 0.45, Vector3(cos(a) * 0.3, 3.85, sin(a) * 0.3), Color(0.55, 0.15, 0.2))
			for i in 6:
				var a := i * TAU / 6
				_cone(0.12, 0.7, Vector3(cos(a) * 0.9, 0.9, sin(a) * 0.9), Color(0.5, 0.2, 0.2), Vector3(0, 0, 60).rotated(Vector3.UP, -a))
			_caixa(Vector3(1.2, 0.12, 0.12), Vector3(-0.6, 2.8, 0.1), Color(0.35, 0.6, 0.3), Vector3(0, 0, 30))
			_caixa(Vector3(1.2, 0.12, 0.12), Vector3(0.6, 2.8, 0.1), Color(0.35, 0.6, 0.3), Vector3(0, 0, -30))
			_olhos(3.5, 0.3, 0.12, 0.05, Color(0.8, 0.1, 0.3))
		"boneco":
			raio = 0.4
			var madeira := Color(0.55, 0.38, 0.22)
			_cilindro(0.08, 1.6, Vector3(0, 0.8, 0), madeira)
			_caixa(Vector3(1.0, 0.1, 0.1), Vector3(0, 1.2, 0), madeira)
			_esfera(0.22, Vector3(0, 1.75, 0), Color(0.85, 0.75, 0.4))
			_cilindro(0.25, 0.5, Vector3(0, 1.15, 0), Color(0.8, 0.7, 0.4))
		_:
			raio = 0.5
			_esfera(0.45, Vector3(0, 0.5, 0), Color(0.6, 0.3, 0.7))
			_olhos(0.65, 0.38, 0.12, 0.05)


func definir_vida(v: int, vmax: int, esta_morto: bool) -> void:
	var mudou := v != hp or vmax != hp_max
	hp = v
	hp_max = maxi(vmax, 1)
	if mudou or _barra.texture == null:
		var w := _barra_img.get_width()
		_barra_img.fill(Color(0, 0, 0, 0.75))
		var cheio := int(round(float(w - 2) * clampf(float(hp) / float(hp_max), 0, 1)))
		if cheio > 0:
			_barra_img.fill_rect(Rect2i(1, 1, cheio, 3), Color(0.9, 0.2, 0.2))
		if _barra.texture == null:
			_barra.texture = ImageTexture.create_from_image(_barra_img)
		else:
			(_barra.texture as ImageTexture).update(_barra_img)
	_barra.visible = not esta_morto and (hp < hp_max or _anel != null)
	if esta_morto and not morto:
		morrer()


func selecionar(sim: bool) -> void:
	if sim and _anel == null:
		_anel = Efeitos.anel_selecao(Color(1, 0.3, 0.25), raio + 0.3)
		add_child(_anel)
	elif not sim and _anel:
		_anel.queue_free()
		_anel = null
	_barra.visible = not morto and (hp < hp_max or sim)


func acao_atacar() -> void:
	if morto:
		return
	var tw := _corpo.create_tween()
	tw.tween_property(_corpo, "position:z", 0.35, 0.1)
	tw.tween_property(_corpo, "position:z", 0.0, 0.2)


func acao_ferido() -> void:
	if morto:
		return
	var tw := _corpo.create_tween()
	var s := _corpo.scale
	tw.tween_property(_corpo, "scale", s * Vector3(1.12, 0.88, 1.12), 0.06)
	tw.tween_property(_corpo, "scale", s, 0.12)


func conjurar(_sim: bool) -> void:
	pass


func morrer() -> void:
	morto = true
	if _anel:
		_anel.queue_free()
		_anel = null
	_barra.visible = false
	_rotulo.visible = false
	var tw := _corpo.create_tween()
	tw.set_parallel(true)
	tw.tween_property(_corpo, "rotation:z", PI / 2, 0.4)
	tw.tween_property(_corpo, "position:y", -0.2 if not _voa else -1.0, 0.4)
	tw.chain().tween_property(_corpo, "scale", Vector3.ONE * 0.01, 0.8).set_delay(0.6)


func _process(delta: float) -> void:
	if morto:
		return
	_t += delta
	var d := Vector2(position.x - _ultima.x, position.z - _ultima.z).length()
	_ultima = position
	if delta > 0:
		_velocidade = lerpf(_velocidade, d / delta, 1.0 - exp(-10.0 * delta))
	var andando := _velocidade > 0.3
	match tipo:
		"coelho", "broto", "broto_invocado", "gotinha":
			_corpo.position.y = absf(sin(_t * 9.0)) * 0.25 if andando else absf(sin(_t * 2.0)) * 0.03
		"gosma":
			var s := 1.0 + sin(_t * (8.0 if andando else 3.0)) * 0.08
			_corpo.scale = Vector3(1.0 / sqrt(s), s, 1.0 / sqrt(s)) * (1.25 if categoria == "elite" else 1.0)
		"corvo":
			_corpo.position.y = sin(_t * 2.0) * 0.15
			for i in _asas.size():
				_asas[i].rotation.z = sin(_t * 14.0) * 0.6 * (1 if i == 0 else -1)
		"boneco":
			pass
		_:
			_corpo.rotation.z = sin(_t * 10.0) * 0.05 if andando else 0.0
			_corpo.position.y = absf(sin(_t * 10.0)) * 0.06 if andando else sin(_t * 1.5) * 0.015


func atualizar_lod(dist: float, _delta: float) -> void:
	_rotulo.visible = not morto and (destaque or _anel != null or dist < 12.0)
	visible = dist < Opcoes.distancia_m() + 10.0
