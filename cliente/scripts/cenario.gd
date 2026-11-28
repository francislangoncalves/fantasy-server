# Monta o cenário do mapa: céu, luz, chão com textura, construções,
# árvores, pedras, cercas e decoração. Tudo o que tem colisão vem da lista
# de obstáculos que o servidor manda; aqui só desenhamos bonito em cima.
#
# Modelos: KayKit Medieval Hexagon Pack (CC0, Kay Lousberg).
# Coisas repetidas (árvores, cercas, grama, flores) usam MultiMesh em
# pedaços de 40 m: poucas chamadas de desenho, bom para PC fraco.
extends Node3D

const PASTA := "res://modelos/cenario/"
const PEDACO := 40.0

var ambiente: Environment
var sol: DirectionalLight3D
var limite := 120.0
var mapa: Dictionary

var _malhas_cache := {}
var _lotes := {}            # caminho -> Array[Transform3D]
var _lotes_vis := {}        # caminho -> distância de visão (0 = sem limite)
var _lotes_sombra := {}     # caminho -> projeta sombra?
var _mascara: Image         # R = pedra, G = terra (resolução PX_MASC)
const PX_MASC := 512


func montar(m: Dictionary) -> void:
	mapa = m
	limite = float(m.get("limite", 40))
	_ceu_e_luz()
	_mascara = _gerar_mascara()
	_chao()
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	for o in m.get("obstaculos", []):
		_obstaculo(o, rng)
	_altar()
	_borda(rng)
	_props_vila()
	_decoracao(rng)
	_multimesh(_grupos_arvore, _malha_arvore(), null, 0.0, true)
	_finalizar_lotes()


# ------------------------------------------------------------------ céu e luz

func _ceu_e_luz() -> void:
	var ceu_mat := ProceduralSkyMaterial.new()
	ceu_mat.sky_top_color = Color(0.22, 0.48, 0.9)
	ceu_mat.sky_horizon_color = Color(0.68, 0.84, 0.98)
	ceu_mat.ground_horizon_color = Color(0.68, 0.84, 0.98)
	ceu_mat.ground_bottom_color = Color(0.35, 0.5, 0.35)
	ceu_mat.sky_curve = 0.12
	ceu_mat.sun_angle_max = 20
	var ceu := Sky.new()
	ceu.sky_material = ceu_mat
	ambiente = Environment.new()
	ambiente.background_mode = Environment.BG_SKY
	ambiente.sky = ceu
	ambiente.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	ambiente.ambient_light_color = Color(0.78, 0.84, 1.0)
	ambiente.ambient_light_energy = 0.75
	ambiente.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	ambiente.tonemap_exposure = 1.05
	ambiente.tonemap_white = 6.0
	ambiente.fog_enabled = true
	ambiente.fog_mode = Environment.FOG_MODE_DEPTH
	ambiente.fog_light_color = Color(0.7, 0.85, 0.98)
	ambiente.fog_depth_begin = 40.0
	ambiente.fog_depth_end = 90.0
	ambiente.fog_depth_curve = 1.5
	ambiente.adjustment_enabled = true
	ambiente.adjustment_saturation = 1.18
	ambiente.adjustment_contrast = 1.05
	var we := WorldEnvironment.new()
	we.environment = ambiente
	add_child(we)

	sol = DirectionalLight3D.new()
	sol.rotation_degrees = Vector3(-50, 40, 0)
	sol.light_color = Color(1.0, 0.95, 0.84)
	sol.light_energy = 1.25
	sol.shadow_opacity = 0.7
	sol.directional_shadow_max_distance = 40
	sol.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(sol)


# Chamado pelo mundo quando o jogador muda a distância de visão.
func ajustar_distancia(d: float) -> void:
	ambiente.fog_depth_begin = d * 0.75
	ambiente.fog_depth_end = d + 25.0


# ------------------------------------------------------------------ chão

func _px(x: float) -> int:
	return int((x + limite) / (2.0 * limite) * PX_MASC)


func _gerar_mascara() -> Image:
	var img := Image.create(PX_MASC, PX_MASC, false, Image.FORMAT_RG8)
	img.fill(Color(0, 0, 0))
	var largura := 2.6
	# Estradas de terra em cruz, de ponta a ponta do mapa.
	_retangulo(img, -largura, -limite, largura, limite, Color(0, 1, 0))
	_retangulo(img, -limite, -largura, limite, largura, Color(0, 1, 0))
	# Trilha da floresta até as ruínas.
	for i in 40:
		var t := i / 39.0
		var cx := lerpf(-3.0, -88.0, t)
		var cz := lerpf(-40.0, -88.0, t) + sin(t * 9.0) * 3.0
		_circulo(img, cx, cz, 2.0, Color(0, 1, 0))
	# Dentro da vila as ruas viram calçamento de pedra.
	_retangulo(img, -largura, -36, largura, 36, Color(1, 0, 0))
	_retangulo(img, -36, -largura, 36, largura, Color(1, 0, 0))
	_circulo(img, 0, 0, 11.0, Color(1, 0, 0))
	var altar = mapa.get("altar", null)
	if altar is Dictionary:
		_circulo(img, float(altar.get("x", 0)), float(altar.get("z", 0)) - 2.0, 4.0, Color(1, 0, 0))
	# Caminhos de pedra até a porta de cada casa e terra em volta delas.
	for o in mapa.get("obstaculos", []):
		if str(o["tipo"]) == "casa":
			var x := float(o["x"])
			var z := float(o["z"])
			_retangulo(img, x - float(o["l"]) / 2 - 1.2, z - float(o["p"]) / 2 - 1.2, x + float(o["l"]) / 2 + 1.2, z + float(o["p"]) / 2 + 1.2, Color(0, 1, 0))
			_retangulo(img, minf(x, 0) - 1.2, z - 1.2, maxf(x, 0) + 1.2, z + 1.2, Color(1, 0, 0))
		elif str(o["tipo"]) == "ruina":
			var x := float(o["x"])
			var z := float(o["z"])
			_circulo(img, x, z, maxf(float(o["l"]), float(o["p"])) * 0.8, Color(1, 0, 0))
	# Borra para as bordas ficarem suaves.
	var b := img.duplicate() as Image
	b.resize(PX_MASC / 4, PX_MASC / 4, Image.INTERPOLATE_BILINEAR)
	b.resize(PX_MASC, PX_MASC, Image.INTERPOLATE_BILINEAR)
	return b


func _retangulo(img: Image, x0: float, z0: float, x1: float, z1: float, cor: Color) -> void:
	var a := Vector2i(clampi(_px(x0), 0, PX_MASC - 1), clampi(_px(z0), 0, PX_MASC - 1))
	var b := Vector2i(clampi(_px(x1), 0, PX_MASC - 1), clampi(_px(z1), 0, PX_MASC - 1))
	_pintar(img, Rect2i(a, b - a + Vector2i.ONE), cor)


func _circulo(img: Image, cx: float, cz: float, r: float, cor: Color) -> void:
	var c := Vector2(_px(cx), _px(cz))
	var rp := r / (2.0 * limite) * PX_MASC
	for y in range(maxi(0, int(c.y - rp)), mini(PX_MASC, int(c.y + rp) + 1)):
		for x in range(maxi(0, int(c.x - rp)), mini(PX_MASC, int(c.x + rp) + 1)):
			if Vector2(x, y).distance_to(c) <= rp:
				_pintar(img, Rect2i(x, y, 1, 1), cor)


# Pedra apaga a terra embaixo (cada pixel é pedra OU terra).
func _pintar(img: Image, r: Rect2i, cor: Color) -> void:
	if cor.r > 0.5:
		img.fill_rect(r, Color(1, 0, 0))
	else:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				if img.get_pixel(x, y).r < 0.5:
					img.set_pixel(x, y, Color(0, 1, 0))


# Valor da máscara num ponto do mundo (usado para não pôr grama na estrada).
func _caminho(x: float, z: float) -> float:
	var px := clampi(_px(x), 0, PX_MASC - 1)
	var pz := clampi(_px(z), 0, PX_MASC - 1)
	var c := _mascara.get_pixel(px, pz)
	return maxf(c.r, c.g)


func _saturar(c: Color) -> Color:
	return Color.from_hsv(c.h, clampf(c.s * 1.15, 0, 1), clampf(c.v * 1.06, 0, 1))


func _gerar_zonas() -> Image:
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	img.fill(_saturar(Color("#76a85a")))
	for z in mapa.get("zonas", []):
		var cor := _saturar(Color.from_string(str(z.get("cor", "#6aa84f")), Color(0.42, 0.63, 0.3)))
		var cx := float(z.get("x", 0))
		var cz := float(z.get("z", 0))
		var l := float(z.get("l", 10)) / 2
		var p := float(z.get("p", 10)) / 2
		var a := Vector2i(int((cx - l + limite) / (2 * limite) * n), int((cz - p + limite) / (2 * limite) * n))
		var b := Vector2i(int((cx + l + limite) / (2 * limite) * n), int((cz + p + limite) / (2 * limite) * n))
		img.fill_rect(Rect2i(a, b - a), cor)
	img.resize(n / 8, n / 8, Image.INTERPOLATE_BILINEAR)
	img.resize(n, n, Image.INTERPOLATE_CUBIC)
	return img


func _ruido(tipo: int, freq: float, retorno := 0, semente := 1) -> ImageTexture:
	var r := FastNoiseLite.new()
	r.noise_type = tipo
	r.frequency = freq
	r.seed = semente
	if tipo == FastNoiseLite.TYPE_CELLULAR:
		r.cellular_return_type = retorno
		r.cellular_jitter = 0.8
	else:
		r.fractal_octaves = 4
	var img := r.get_seamless_image(256, 256, false, false, 0.1, true)
	return ImageTexture.create_from_image(img)


func _chao() -> void:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
uniform sampler2D zona_tex : source_color, filter_linear, repeat_disable;
uniform sampler2D mascara_tex : filter_linear, repeat_disable;
uniform sampler2D ruido_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D borda_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D celula_tex : filter_linear_mipmap, repeat_enable;
uniform float limite;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 uvm = (wpos.xz + limite) / (2.0 * limite);
	vec3 tint = texture(zona_tex, uvm).rgb;
	vec2 m = texture(mascara_tex, uvm).rg;
	float n1 = texture(ruido_tex, wpos.xz / 6.0).r;
	float n2 = texture(ruido_tex, wpos.xz / 37.0 + 0.37).r;
	float n3 = texture(ruido_tex, wpos.xz / 1.3).r;
	vec3 grama = tint * (0.82 + 0.35 * n1) * (0.85 + 0.3 * n2) * (0.92 + 0.16 * n3);
	vec3 terra = mix(vec3(0.66, 0.5, 0.33), vec3(0.84, 0.7, 0.5), n1) * (0.9 + 0.15 * n3);
	vec2 up = wpos.xz / 1.7;
	float borda = texture(borda_tex, up).r;
	float cel = texture(celula_tex, up).r;
	vec3 pedra = mix(vec3(0.6, 0.57, 0.55), vec3(0.85, 0.78, 0.66), cel) * (0.94 + 0.1 * n3);
	pedra = mix(vec3(0.36, 0.34, 0.32), pedra, smoothstep(0.1, 0.3, borda));
	float tm = smoothstep(0.35, 0.6, m.g + (n1 - 0.5) * 0.4);
	float pm = smoothstep(0.42, 0.58, m.r + (n1 - 0.5) * 0.2);
	vec3 c = mix(grama, terra, tm);
	c = mix(c, pedra, pm);
	ALBEDO = c;
	ROUGHNESS = 1.0;
}
"""
	var mt := ShaderMaterial.new()
	mt.shader = sh
	mt.set_shader_parameter("zona_tex", ImageTexture.create_from_image(_gerar_zonas()))
	mt.set_shader_parameter("mascara_tex", ImageTexture.create_from_image(_mascara))
	mt.set_shader_parameter("ruido_tex", _ruido(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.02))
	mt.set_shader_parameter("borda_tex", _ruido(FastNoiseLite.TYPE_CELLULAR, 0.04, FastNoiseLite.RETURN_DISTANCE2_SUB, 5))
	mt.set_shader_parameter("celula_tex", _ruido(FastNoiseLite.TYPE_CELLULAR, 0.04, FastNoiseLite.RETURN_CELL_VALUE, 5))
	mt.set_shader_parameter("limite", limite)
	var pm := PlaneMesh.new()
	pm.size = Vector2(limite * 2 + 200, limite * 2 + 200)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.material_override = mt
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ------------------------------------------------------------------ modelos

# Lista [malha, transformação local] de todas as malhas de um modelo .gltf.
func _malhas(nome: String) -> Array:
	if _malhas_cache.has(nome):
		return _malhas_cache[nome]
	var res: Array = []
	var cena: PackedScene = load(PASTA + nome + ".gltf")
	if cena:
		var raiz := cena.instantiate()
		_coletar(raiz, Transform3D.IDENTITY, res, true)
		raiz.free()
	_malhas_cache[nome] = res
	return res


func _coletar(no: Node, t: Transform3D, res: Array, raiz: bool) -> void:
	var tt := t
	if no is Node3D and not raiz:
		tt = t * (no as Node3D).transform
	if no is MeshInstance3D and (no as MeshInstance3D).mesh:
		res.append([(no as MeshInstance3D).mesh, tt])
	for f in no.get_children():
		_coletar(f, tt, res, false)


# Põe uma cópia do modelo no lote (vira MultiMesh no final).
func _por(nome: String, pos: Vector3, rot_y := 0.0, esc := Vector3.ONE, vis := 0.0, sombra := true) -> void:
	if not _lotes.has(nome):
		_lotes[nome] = []
		_lotes_vis[nome] = vis
		_lotes_sombra[nome] = sombra
	_lotes[nome].append(Transform3D(Basis(Vector3.UP, rot_y).scaled(esc), pos))


func _finalizar_lotes() -> void:
	for nome in _lotes:
		var partes := _malhas(nome)
		if partes.is_empty():
			continue
		var grupos := {}
		for t: Transform3D in _lotes[nome]:
			var chave := Vector2i(floori(t.origin.x / PEDACO), floori(t.origin.z / PEDACO))
			if not grupos.has(chave):
				grupos[chave] = []
			grupos[chave].append(t)
		for chave in grupos:
			var lista: Array = grupos[chave]
			for parte in partes:
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = parte[0]
				mm.instance_count = lista.size()
				for i in lista.size():
					mm.set_instance_transform(i, lista[i] * parte[1])
				var mmi := MultiMeshInstance3D.new()
				mmi.multimesh = mm
				if _lotes_vis[nome] > 0:
					mmi.visibility_range_end = _lotes_vis[nome]
					mmi.visibility_range_end_margin = 4.0
					mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
				if not _lotes_sombra[nome]:
					mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(mmi)
	_lotes.clear()


# Tamanho (x, z) dos modelos na escala 1, medido nos arquivos.
const TAM := {
	"building_home_A_blue": Vector2(0.79, 0.85), "building_home_A_yellow": Vector2(0.79, 0.85),
	"building_home_B_red": Vector2(0.87, 1.1), "building_home_B_green": Vector2(0.87, 1.1),
	"building_tavern_red": Vector2(1.17, 1.33), "building_market_green": Vector2(1.8, 1.32),
	"building_blacksmith_yellow": Vector2(1.29, 1.25), "building_church_yellow": Vector2(1.03, 1.16),
	"building_well_blue": Vector2(0.65, 0.75), "building_destroyed": Vector2(1.0, 1.0),
}
const CASAS := ["building_home_B_red", "building_tavern_red", "building_home_A_blue", "building_blacksmith_yellow",
	"building_home_B_green", "building_church_yellow", "building_home_A_yellow"]
var _n_casa := 0
var _grupos_arvore := {}


# Árvore: pinheiro (modelo KayKit) ou árvore redonda (feita aqui), com
# tamanho e tom de verde variados. No bosque há mais pinheiros.
func _arvore(pos: Vector3, esc: float, rng: RandomNumberGenerator, bosque: bool) -> void:
	if rng.randf() < (0.7 if bosque else 0.3):
		var nome := "tree_single_A" if rng.randf() < 0.5 else "tree_single_B"
		_por(nome, pos, rng.randf() * TAU, Vector3.ONE * rng.randf_range(3.4, 4.6) * esc)
	else:
		var e := rng.randf_range(0.85, 1.2) * esc
		var t := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * e), pos)
		var cor := Color.from_hsv(rng.randf_range(0.22, 0.36), rng.randf_range(0.55, 0.75), rng.randf_range(0.55, 0.8))
		if rng.randf() < 0.12:
			cor = Color.from_hsv(rng.randf_range(0.9, 0.98), 0.35, 0.95)  # cerejeira
		_agrupar(_grupos_arvore, t, cor)


func _malha_arvore() -> ArrayMesh:
	var tronco_mt := StandardMaterial3D.new()
	tronco_mt.albedo_color = Color(0.5, 0.33, 0.2)
	tronco_mt.roughness = 1.0
	var copa_mt := StandardMaterial3D.new()
	copa_mt.vertex_color_use_as_albedo = true
	copa_mt.roughness = 1.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(_cilindro(0.18, 0.3, 2.2, 6), 0, Transform3D(Basis(), Vector3(0, 1.1, 0)))
	st.set_material(tronco_mt)
	st.deindex()
	st.generate_normals()
	var malha := st.commit()
	var esfera := SphereMesh.new()
	esfera.radial_segments = 8
	esfera.rings = 5
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in [[Vector3(0, 3.0, 0), 1.6], [Vector3(0.8, 2.6, 0.3), 1.1], [Vector3(-0.7, 2.7, -0.4), 1.2], [Vector3(0.1, 3.8, -0.1), 1.1]]:
		st2.append_from(esfera, 0, Transform3D(Basis().scaled(Vector3.ONE * b[1] * 1.9), b[0]))
	st2.set_material(copa_mt)
	st2.deindex()
	st2.generate_normals()
	return st2.commit(malha)


func _encaixar(nome: String, x: float, z: float, l: float, p: float, rot: float, folga := 1.08) -> void:
	var t: Vector2 = TAM[nome]
	var gira := absf(sin(rot)) > 0.5
	var tx := t.y if gira else t.x
	var tz := t.x if gira else t.y
	var e := minf(l / tx, p / tz) * folga
	_por(nome, Vector3(x, 0, z), rot, Vector3.ONE * e)


func _obstaculo(o: Dictionary, rng: RandomNumberGenerator) -> void:
	var x := float(o["x"])
	var z := float(o["z"])
	var l := float(o["l"])
	var p := float(o["p"])
	match str(o["tipo"]):
		"casa":
			var nome: String = CASAS[_n_casa % CASAS.size()]
			_n_casa += 1
			# Porta virada para a rua mais próxima (o modelo olha para +Z).
			var rot := 0.0
			if absf(x) > absf(z):
				rot = -PI / 2 if x > 0 else PI / 2
			else:
				rot = PI if z > 0 else 0.0
			_encaixar(nome, x, z, l, p, rot)
		"poco":
			_encaixar("building_well_blue", x, z, l, p, 0.0, 1.15)
		"pedra":
			var nome: String = "rock_single_" + ["A", "B", "C", "D", "E"][rng.randi() % 5]
			var e := (l + p) / 2 / 0.34 * 0.95
			_por(nome, Vector3(x, -0.05, z), rng.randf() * TAU, Vector3(l / 0.34, e * 0.9, p / 0.34) * 0.95)
		"arvore":
			_arvore(Vector3(x, 0, z), clampf(l / 1.5, 0.8, 1.5), rng, z < -40 and absf(x) < 50)
		"cerca":
			_cerca("fence_wood_straight", x, z, l, p, 2.0, 1.15)
		"ruina":
			if l > 2.5 * p or p > 2.5 * l:
				_cerca("fence_stone_straight", x, z, l, p, 5.0, 1.15, 1.6)
				for i in 3:
					var nome: String = "rock_single_" + ["A", "D", "E"][i]
					var dx := rng.randf_range(-l / 2, l / 2)
					var dz := rng.randf_range(-p / 2, p / 2)
					_por(nome, Vector3(x + dx + rng.randf_range(-1.5, 1.5), 0, z + dz + rng.randf_range(-1.5, 1.5)), rng.randf() * TAU, Vector3.ONE * 3.5)
			else:
				_encaixar("building_destroyed", x, z, l, p, rng.randf() * TAU, 1.1)
		"altar":
			pass  # desenhado em _altar
		_:
			_por("crate_A_big", Vector3(x, 0, z), 0, Vector3(l / 0.21, 4, p / 0.21))


# Cerca: segmentos do modelo repetidos ao longo do lado maior.
func _cerca(nome: String, x: float, z: float, l: float, p: float, esc: float, comp: float, alt := 1.0) -> void:
	var ao_x := l > p
	var total := l if ao_x else p
	var passo := comp * esc
	var n := maxi(1, ceili(total / passo))
	var real := total / n
	for i in n:
		var d := -total / 2 + real * (i + 0.5)
		var pos := Vector3(x + d, 0, z) if ao_x else Vector3(x, 0, z + d)
		_por(nome, pos, PI / 2 if ao_x else 0.0, Vector3(esc, esc * alt, esc * real / passo))


var _cristal_mat: StandardMaterial3D


func _altar() -> void:
	var a = mapa.get("altar", null)
	var pos := Vector3(0, 0, -18)
	for o in mapa.get("obstaculos", []):
		if str(o["tipo"]) == "altar":
			pos = Vector3(float(o["x"]), 0, float(o["z"]))
	if a is Dictionary and pos == Vector3(0, 0, -18) and not _tem_altar():
		pos = Vector3(float(a.get("x", 0)), 0, float(a.get("z", 0)))
	for i in 6:
		var ang := TAU * i / 6.0
		_por("rock_single_" + ["A", "B", "C", "D", "E", "B"][i], pos + Vector3(cos(ang), 0, sin(ang)) * 1.3, ang, Vector3(2.2, 2.6, 2.2))
	_cristal_mat = StandardMaterial3D.new()
	_cristal_mat.albedo_color = Color(0.55, 0.95, 1.0)
	_cristal_mat.emission_enabled = true
	_cristal_mat.emission = Color(0.3, 0.8, 1.0)
	_cristal_mat.emission_energy_multiplier = 1.6
	var topo := _cilindro(0.0, 0.42, 1.5, 6)
	var base := _cilindro(0.42, 0.0, 0.7, 6)
	var no := Node3D.new()
	no.position = pos + Vector3(0, 1.4, 0)
	add_child(no)
	for par in [[topo, 0.75], [base, -0.35]]:
		var mi := MeshInstance3D.new()
		mi.mesh = par[0]
		mi.material_override = _cristal_mat
		mi.position.y = par[1]
		no.add_child(mi)
	var tw := no.create_tween().set_loops()
	tw.tween_property(no, "rotation:y", TAU, 6.0).from(0.0)
	var tw2 := no.create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	tw2.tween_property(no, "position:y", pos.y + 1.6, 1.6)
	tw2.tween_property(no, "position:y", pos.y + 1.4, 1.6)
	var luz := OmniLight3D.new()
	luz.light_color = Color(0.4, 0.85, 1.0)
	luz.omni_range = 6
	luz.light_energy = 1.2
	luz.position = pos + Vector3(0, 1.5, 0)
	add_child(luz)


func _tem_altar() -> bool:
	for o in mapa.get("obstaculos", []):
		if str(o["tipo"]) == "altar":
			return true
	return false


func _cilindro(r_topo: float, r_base: float, altura: float, lados := 8) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r_topo
	c.bottom_radius = r_base
	c.height = altura
	c.radial_segments = lados
	c.rings = 1
	return c


# Borda do mundo: muro baixo de pedra e, do lado de fora, colinas,
# montanhas, um moinho e muitas árvores para não parecer o fim do mundo.
func _borda(rng: RandomNumberGenerator) -> void:
	for s in [-1.0, 1.0]:
		_cerca("fence_stone_straight", 0, s * (limite + 0.3), limite * 2, 0.4, 2.5, 1.15)
		_cerca("fence_stone_straight", s * (limite + 0.3), 0, 0.4, limite * 2, 2.5, 1.15)
	var fora := limite + 3.0
	var i := 0
	while i < 260:
		var lado := rng.randi() % 4
		var ao_longo := rng.randf_range(-limite - 30, limite + 30)
		var dist := fora + rng.randf_range(0, 22)
		var pos := Vector3(ao_longo, 0, dist) if lado < 2 else Vector3(dist, 0, ao_longo)
		if lado % 2 == 1:
			pos = -pos
		_arvore(pos, rng.randf_range(1.0, 1.4), rng, false)
		i += 1
	for k in 44:
		var ang := TAU * k / 44.0 + rng.randf() * 0.1
		var r := limite * 1.41 + rng.randf_range(15, 40)
		var pos := Vector3(cos(ang), 0, sin(ang)) * r
		pos.x = clampf(pos.x, -limite - 60, limite + 60)
		pos.z = clampf(pos.z, -limite - 60, limite + 60)
		var nome := "mountain_A_grass_trees" if k % 3 == 0 else "hills_A_trees"
		_por(nome, pos + Vector3(0, -1, 0), rng.randf() * TAU, Vector3.ONE * rng.randf_range(16, 26))
	_por("building_windmill_red", Vector3(limite + 14, 0, 30), -PI / 2, Vector3.ONE * 7)


# Pequenos objetos perto dos NPCs e das casas (sem colisão, baixinhos).
func _props_vila() -> void:
	var perto := {
		"tessa": [["weaponrack", Vector3(1.6, 0, -0.6), 0.0, 2.6], ["target", Vector3(-1.8, 0, -1.2), 0.4, 2.6], ["flag_red", Vector3(1.4, 0, 1.0), 0.0, 3.0]],
		"ilo": [["sack", Vector3(1.3, 0, 0.6), 0.0, 2.4], ["barrel", Vector3(-1.3, 0, 0.4), 0.0, 2.6], ["bucket_water", Vector3(0.9, 0, -1.0), 0.0, 2.4]],
		"borin": [["crate_A_big", Vector3(1.5, 0, 0.3), 0.3, 2.6], ["crate_B_small", Vector3(1.4, 0, 1.4), 0.9, 2.6], ["barrel", Vector3(-1.4, 0, 0.8), 0.0, 2.6]],
		"mirela": [["flag_blue", Vector3(1.6, 0, -0.4), 0.0, 3.0], ["flag_blue", Vector3(-1.6, 0, -0.4), 0.0, 3.0]],
	}
	for n in mapa.get("npcs", []):
		var id: String = n.get("id", "")
		var base := Vector3(float(n.get("x", 0)), 0, float(n.get("z", 0)))
		for item in perto.get(id, []):
			_por(item[0], base + item[1], item[2], Vector3.ONE * item[3])
	# Barris e caixotes encostados nas casas.
	var lista := ["barrel", "crate_A_big", "sack", "wheelbarrow"]
	var k := 0
	for o in mapa.get("obstaculos", []):
		if str(o["tipo"]) != "casa":
			continue
		var x := float(o["x"])
		var z := float(o["z"])
		var l := float(o["l"]) / 2
		var p := float(o["p"]) / 2
		var sx := -signf(x) if x != 0 else 1.0
		_por(lista[k % 4], Vector3(x + sx * (l + 0.5), 0, z + p * 0.6), k * 1.3, Vector3.ONE * 2.6)
		_por(lista[(k + 1) % 4], Vector3(x - sx * (l + 0.5), 0, z - p * 0.5), k * 0.7, Vector3.ONE * 2.6)
		k += 1


# ------------------------------------------------------------------ decoração

func _ocupado(x: float, z: float, folga: float) -> bool:
	for o in mapa.get("obstaculos", []):
		if absf(x - float(o["x"])) < float(o["l"]) / 2 + folga and absf(z - float(o["z"])) < float(o["p"]) / 2 + folga:
			return true
	return false


func _decoracao(rng: RandomNumberGenerator) -> void:
	# Tufos de grama: 3 lâminas cruzadas, cor varia por instância.
	var tufo := _malha_tufo()
	var flor := _malha_flor()
	var arbusto := SphereMesh.new()
	arbusto.radius = 0.6
	arbusto.height = 0.9
	arbusto.radial_segments = 7
	arbusto.rings = 4
	var mt_arb := StandardMaterial3D.new()
	mt_arb.albedo_color = Color(0.25, 0.55, 0.22)
	mt_arb.roughness = 1.0
	var grupos_tufo := {}
	var grupos_flor := {}
	var grupos_arb := {}
	var cores_flor := [Color(1, 0.85, 0.3), Color(1, 0.55, 0.7), Color(0.95, 0.95, 1), Color(0.7, 0.6, 1), Color(1, 0.45, 0.35)]
	for i in 9000:
		var x := rng.randf_range(-limite + 1, limite - 1)
		var z := rng.randf_range(-limite + 1, limite - 1)
		if _caminho(x, z) > 0.25:
			continue
		var t := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.7, 1.3)), Vector3(x, 0, z))
		_agrupar(grupos_tufo, t, Color.from_hsv(rng.randf_range(0.22, 0.3), rng.randf_range(0.55, 0.75), rng.randf_range(0.5, 0.75)))
	# Flores em canteiros (grupinhos), mais perto da vila.
	for c in 160:
		var raio := 40.0 if c < 70 else limite - 3
		var cx := rng.randf_range(-raio, raio)
		var cz := rng.randf_range(-raio, raio)
		var cor: Color = cores_flor[rng.randi() % cores_flor.size()]
		for k in rng.randi_range(5, 12):
			var x := cx + rng.randf_range(-1.4, 1.4)
			var z := cz + rng.randf_range(-1.4, 1.4)
			if _caminho(x, z) > 0.2 or _ocupado(x, z, 0.3):
				continue
			_agrupar(grupos_flor, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(1.6, 2.2)), Vector3(x, 0, z)), cor)
	# Arbustos: na beira da cerca da vila e espalhados.
	for i in 420:
		var x: float
		var z: float
		if i < 120:
			var lado := rng.randi() % 4
			var d := rng.randf_range(-33, 33)
			var dentro := 34.6
			x = d if lado < 2 else (dentro if lado == 2 else -dentro)
			z = (dentro if lado == 0 else -dentro) if lado < 2 else d
			if absf(d) < 4.5:
				continue
		else:
			x = rng.randf_range(-limite + 2, limite - 2)
			z = rng.randf_range(-limite + 2, limite - 2)
		if _caminho(x, z) > 0.2 or _ocupado(x, z, 0.4):
			continue
		var e := rng.randf_range(0.7, 1.4)
		var t := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(e, e * rng.randf_range(0.8, 1.1), e)), Vector3(x, 0.25 * e, z))
		_agrupar(grupos_arb, t, Color.from_hsv(rng.randf_range(0.24, 0.33), rng.randf_range(0.5, 0.7), rng.randf_range(0.42, 0.62)))
	_multimesh(grupos_tufo, tufo, _mat_cor(true), 38.0, false)
	_multimesh(grupos_flor, flor, _mat_cor(false), 38.0, false)
	_multimesh(grupos_arb, arbusto, _mat_cor(false), 70.0, true)


func _agrupar(grupos: Dictionary, t: Transform3D, cor: Color) -> void:
	var chave := Vector2i(floori(t.origin.x / PEDACO), floori(t.origin.z / PEDACO))
	if not grupos.has(chave):
		grupos[chave] = [[], []]
	grupos[chave][0].append(t)
	grupos[chave][1].append(cor)


func _multimesh(grupos: Dictionary, malha: Mesh, mt: Material, vis: float, sombra: bool) -> void:
	for chave in grupos:
		var ts: Array = grupos[chave][0]
		var cs: Array = grupos[chave][1]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = malha
		mm.instance_count = ts.size()
		for i in ts.size():
			mm.set_instance_transform(i, ts[i])
			mm.set_instance_color(i, cs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		if mt:
			mmi.material_override = mt
		mmi.visibility_range_end = vis
		if not sombra:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)


func _mat_cor(duas_faces: bool) -> StandardMaterial3D:
	var mt := StandardMaterial3D.new()
	mt.vertex_color_use_as_albedo = true
	mt.roughness = 1.0
	if duas_faces:
		mt.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mt


# Tufo: 3 lâminas triangulares cruzadas, mais escuras embaixo.
func _malha_tufo() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 5:
		var ang := TAU * k / 5.0 + 0.3
		var d := Vector3(cos(ang), 0, sin(ang))
		var lado := Vector3(-d.z, 0, d.x) * 0.05
		var base := d * 0.04
		var topo := d * 0.16 + Vector3(0, 0.28 + 0.08 * (k % 2), 0)
		st.set_normal(Vector3.UP)
		st.set_color(Color(0.6, 0.6, 0.6))
		st.add_vertex(base - lado)
		st.set_color(Color(0.6, 0.6, 0.6))
		st.add_vertex(base + lado)
		st.set_color(Color(1.25, 1.3, 1.1))
		st.add_vertex(topo)
	return st.commit()


# Flor: caule curto + 5 pétalas (o centro fica amarelo).
func _malha_flor() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := 0.32
	for k in 5:
		var a1 := TAU * k / 5.0
		var a2 := a1 + TAU / 10.0
		var a3 := a1 + TAU / 5.0
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(0, h, 0))
		st.add_vertex(Vector3(cos(a3), 0, sin(a3)) * 0.09 + Vector3(0, h, 0))
		st.add_vertex(Vector3(cos(a2), 0, sin(a2)) * 0.13 + Vector3(0, h + 0.02, 0))
		st.add_vertex(Vector3(0, h, 0))
		st.add_vertex(Vector3(cos(a2), 0, sin(a2)) * 0.13 + Vector3(0, h + 0.02, 0))
		st.add_vertex(Vector3(cos(a1), 0, sin(a1)) * 0.09 + Vector3(0, h, 0))
	st.generate_normals()
	var malha := st.commit()
	# Caule verde: segunda superfície com cor fixa.
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	st2.set_normal(Vector3(0, 0, 1))
	st2.add_vertex(Vector3(-0.015, 0, 0))
	st2.add_vertex(Vector3(0.015, 0, 0))
	st2.add_vertex(Vector3(0, h, 0))
	var mt := StandardMaterial3D.new()
	mt.albedo_color = Color(0.3, 0.55, 0.25)
	mt.cull_mode = BaseMaterial3D.CULL_DISABLED
	st2.set_material(mt)
	return st2.commit(malha)
