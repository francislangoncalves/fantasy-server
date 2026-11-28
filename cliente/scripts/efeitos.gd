# Efeitos visuais leves: números de dano, explosões de skill, avisos no chão.
# Tudo feito com malhas simples + Tween (sem partículas pesadas), para rodar
# bem em PC modesto.
extends Node

const CORES_SKILL := {
	"golpe_firme": Color(1, 0.8, 0.4), "brado_desafio": Color(1, 0.45, 0.2), "investida": Color(1, 0.7, 0.3),
	"giro_lamina": Color(0.9, 0.9, 1), "muralha_ferro": Color(0.7, 0.75, 0.85),
	"seta_arcana": Color(0.6, 0.4, 1), "lamina_gelo": Color(0.5, 0.9, 1), "explosao_solar": Color(1, 0.55, 0.15),
	"passo_etereo": Color(0.7, 0.5, 1), "escudo_mana": Color(0.4, 0.6, 1),
	"luz_punitiva": Color(1, 0.95, 0.5), "prece_restauradora": Color(0.5, 1, 0.6), "bencao_aurora": Color(1, 0.85, 0.4),
	"circulo_renovacao": Color(0.4, 1, 0.6), "escudo_sagrado": Color(1, 0.95, 0.7), "graca_final": Color(1, 1, 0.8),
}

var _disco: StandardMaterial3D
var _cache_mat := {}


func material_disco() -> StandardMaterial3D:
	if _disco == null:
		var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		for y in 32:
			for x in 32:
				var d := Vector2(x - 15.5, y - 15.5).length() / 15.5
				img.set_pixel(x, y, Color(0, 0, 0, clampf(0.45 * (1.0 - d * d), 0, 1)))
		_disco = StandardMaterial3D.new()
		_disco.albedo_texture = ImageTexture.create_from_image(img)
		_disco.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_disco.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return _disco


func material_brilho(cor: Color) -> StandardMaterial3D:
	var chave := cor.to_html()
	if _cache_mat.has(chave):
		return _cache_mat[chave]
	var m := StandardMaterial3D.new()
	m.albedo_color = cor
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_cache_mat[chave] = m
	return m


func _anel_mesh(raio: float, espessura: float) -> Mesh:
	var t := TorusMesh.new()
	t.inner_radius = raio - espessura
	t.outer_radius = raio
	t.rings = 24
	t.ring_segments = 4
	return t


func anel_selecao(cor: Color, raio := 0.7) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _anel_mesh(raio, 0.08)
	mi.scale = Vector3(1, 0.15, 1)
	mi.position.y = 0.05
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.material_override = material_brilho(cor)
	return mi


func numero(mundo: Node3D, pos: Vector3, texto: String, cor: Color, grande := false) -> void:
	var l := Label3D.new()
	l.text = texto
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = 80 if grande else 56
	l.pixel_size = 0.006
	l.outline_size = 12
	l.modulate = cor
	l.position = pos + Vector3(randf_range(-0.3, 0.3), 2.3, randf_range(-0.3, 0.3))
	if grande:
		l.outline_modulate = Color(0.5, 0.1, 0.0)
	mundo.add_child(l)
	# "Pulo": nasce grande e encolhe rápido, depois sobe e some.
	l.scale = Vector3.ONE * (2.0 if grande else 1.5)
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "scale", Vector3.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "position:y", l.position.y + 1.4, 1.0).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 1.0).set_delay(0.4)
	tw.chain().tween_callback(l.queue_free)


func explosao(mundo: Node3D, pos: Vector3, skill: String, raio := 1.2) -> void:
	var cor: Color = CORES_SKILL.get(skill, Color(1, 1, 0.8))
	var esfera := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.5
	s.height = 1.0
	s.radial_segments = 12
	s.rings = 6
	esfera.mesh = s
	esfera.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m: StandardMaterial3D = material_brilho(Color(cor, 0.6)).duplicate()
	esfera.material_override = m
	esfera.position = pos + Vector3(0, 1.0, 0)
	esfera.scale = Vector3.ONE * 0.2
	mundo.add_child(esfera)
	var tw := esfera.create_tween()
	tw.set_parallel(true)
	tw.tween_property(esfera, "scale", Vector3.ONE * raio * 2.0, 0.35).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.45)
	tw.chain().tween_callback(esfera.queue_free)


func circulo_chao(mundo: Node3D, pos: Vector3, raio: float, cor: Color, dur: float) -> void:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = raio
	c.bottom_radius = raio
	c.height = 0.04
	c.radial_segments = 32
	c.rings = 1
	mi.mesh = c
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m: StandardMaterial3D = material_brilho(Color(cor, 0.35)).duplicate()
	mi.material_override = m
	mi.position = Vector3(pos.x, 0.06, pos.z)
	mundo.add_child(mi)
	var borda := anel_selecao(cor, raio)
	borda.position = Vector3(0, 0.02, 0)
	mi.add_child(borda)
	var tw := mi.create_tween()
	tw.tween_interval(maxf(dur - 0.3, 0.05))
	tw.tween_property(m, "albedo_color:a", 0.0, 0.3)
	tw.tween_callback(mi.queue_free)


func linha_chao(mundo: Node3D, a: Vector3, b: Vector3, largura: float, cor: Color, dur: float) -> void:
	var mi := MeshInstance3D.new()
	var bx := BoxMesh.new()
	var comp := Vector2(b.x - a.x, b.z - a.z).length()
	bx.size = Vector3(largura, 0.04, maxf(comp, 0.1))
	mi.mesh = bx
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m: StandardMaterial3D = material_brilho(Color(cor, 0.4)).duplicate()
	mi.material_override = m
	mi.position = Vector3((a.x + b.x) / 2, 0.06, (a.z + b.z) / 2)
	mi.rotation.y = atan2(b.x - a.x, b.z - a.z)
	mundo.add_child(mi)
	var tw := mi.create_tween()
	tw.tween_interval(maxf(dur - 0.3, 0.05))
	tw.tween_property(m, "albedo_color:a", 0.0, 0.3)
	tw.tween_callback(mi.queue_free)


func subir_nivel(mundo: Node3D, alvo: Node3D) -> void:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.9
	c.bottom_radius = 0.9
	c.height = 4.0
	c.radial_segments = 16
	c.cap_top = false
	c.cap_bottom = false
	mi.mesh = c
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m: StandardMaterial3D = material_brilho(Color(1, 0.85, 0.3, 0.5)).duplicate()
	mi.material_override = m
	mi.position = Vector3(0, 2, 0)
	alvo.add_child(mi)
	var tw := mi.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(1.6, 1.2, 1.6), 1.2)
	tw.tween_property(m, "albedo_color:a", 0.0, 1.2)
	tw.chain().tween_callback(mi.queue_free)
	numero(mundo, alvo.global_position + Vector3(0, 0.6, 0), "NÍVEL!", Color(1, 0.85, 0.3), true)
