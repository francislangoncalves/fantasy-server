# Minimapa (canto superior direito): mostra 50 m em volta do jogador,
# com o norte para cima. Desenha zonas, estradas, casas, árvores, NPCs
# (amarelo), monstros (vermelho), jogadores (azul) e você (seta branca).
extends Control

const RAIO_M := 50.0

var mundo: Node3D
var _t := 0.0


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_t += delta
	if _t > 0.1:
		_t = 0.0
		queue_redraw()


func _draw() -> void:
	if mundo == null or mundo.meu_no == null:
		return
	var tam := size
	var c := tam / 2
	var k := minf(tam.x, tam.y) / 2 / RAIO_M
	var eu: Vector3 = mundo.meu_no.position
	var para_tela := func(x: float, z: float) -> Vector2:
		return c + Vector2(x - eu.x, z - eu.z) * k
	draw_rect(Rect2(Vector2.ZERO, tam), Color(0.36, 0.55, 0.3))
	for z in mundo.zonas:
		var cor := Color.from_string(str(z.get("cor", "#6aa84f")), Color(0.42, 0.63, 0.3))
		var l := float(z.get("l", 10))
		var p := float(z.get("p", 10))
		var a: Vector2 = para_tela.call(float(z.get("x", 0)) - l / 2, float(z.get("z", 0)) - p / 2)
		draw_rect(Rect2(a, Vector2(l, p) * k), cor)
	# Estradas
	var lim: float = mundo.limite
	var terra := Color(0.8, 0.68, 0.48)
	draw_line(para_tela.call(0, -lim), para_tela.call(0, lim), terra, 5.2 * k)
	draw_line(para_tela.call(-lim, 0), para_tela.call(lim, 0), terra, 5.2 * k)
	# Fora do mapa
	var cant_a: Vector2 = para_tela.call(-lim, -lim)
	var cant_b: Vector2 = para_tela.call(lim, lim)
	var fora := Color(0.15, 0.22, 0.15)
	draw_rect(Rect2(Vector2(-10, -10), Vector2(cant_a.x + 10, tam.y + 20)), fora)
	draw_rect(Rect2(Vector2(cant_b.x, -10), Vector2(tam.x, tam.y + 20)), fora)
	draw_rect(Rect2(Vector2(-10, -10), Vector2(tam.x + 20, cant_a.y + 10)), fora)
	draw_rect(Rect2(Vector2(-10, cant_b.y), Vector2(tam.x + 20, tam.y)), fora)
	for o in mundo.obstaculos:
		var x := float(o["x"])
		var zz := float(o["z"])
		if absf(x - eu.x) > RAIO_M + 20 or absf(zz - eu.z) > RAIO_M + 20:
			continue
		var l := float(o["l"])
		var p := float(o["p"])
		var a: Vector2 = para_tela.call(x - l / 2, zz - p / 2)
		match str(o["tipo"]):
			"casa":
				draw_rect(Rect2(a, Vector2(l, p) * k), Color(0.75, 0.35, 0.25))
				draw_rect(Rect2(a, Vector2(l, p) * k), Color(0.3, 0.15, 0.1), false, 1.0)
			"arvore":
				draw_circle(para_tela.call(x, zz), maxf(2.0, 1.3 * k), Color(0.16, 0.38, 0.18))
			"cerca":
				draw_rect(Rect2(a, Vector2(l, p) * k), Color(0.45, 0.3, 0.18))
			"pedra", "ruina":
				draw_rect(Rect2(a, Vector2(l, p) * k), Color(0.55, 0.55, 0.55))
			"poco":
				draw_circle(para_tela.call(x, zz), maxf(2.0, l / 2 * k), Color(0.35, 0.55, 0.85))
			"altar":
				draw_circle(para_tela.call(x, zz), 3.5, Color(0.5, 0.95, 1.0))
	for id in mundo.mobs:
		var m: Node3D = mundo.mobs[id]
		if m.morto:
			continue
		var pt: Vector2 = para_tela.call(m.position.x, m.position.z)
		if Rect2(Vector2.ZERO, tam).has_point(pt):
			draw_circle(pt, 3.0 if id != mundo.alvo else 4.5, Color(0.95, 0.25, 0.2))
	for id in mundo.jogadores:
		var j: Node3D = mundo.jogadores[id]
		draw_circle(para_tela.call(j.position.x, j.position.z), 3.2, Color(0.35, 0.65, 1.0))
	for id in mundo.npcs:
		var n: Node3D = mundo.npcs[id]
		var pt: Vector2 = para_tela.call(n.position.x, n.position.z)
		draw_circle(pt, 4.0, Color(0.2, 0.15, 0.05))
		draw_circle(pt, 3.0, Color(1, 0.85, 0.2))
	# Você: seta na direção em que o personagem olha.
	var r: float = mundo.meu_no.rotation.y
	var frente := Vector2(sin(r), cos(r))
	var lado := Vector2(frente.y, -frente.x)
	var seta := PackedVector2Array([c + frente * 8, c - frente * 5 + lado * 5, c - frente * 2, c - frente * 5 - lado * 5])
	draw_colored_polygon(seta, Color.WHITE)
	draw_polyline(seta + PackedVector2Array([seta[0]]), Color(0, 0, 0, 0.7), 1.2)
	# Direção da câmera (cone claro).
	var y: float = mundo.yaw
	var olhar := Vector2(-sin(y), -cos(y))
	var esq := olhar.rotated(-0.5) * 40
	var dir := olhar.rotated(0.5) * 40
	draw_colored_polygon(PackedVector2Array([c, c + esq, c + dir]), Color(1, 1, 1, 0.12))
	# N no topo
	draw_string(ThemeDB.fallback_font, Vector2(c.x - 4, 13), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 0.95, 0.7))
