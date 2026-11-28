# Ícone desenhado por código (sem imagens): skills, poções e emblema das
# classes. Fundo colorido com brilho e um símbolo branco por cima.
extends Control

const FORMA := {
	"golpe_firme": "espada", "brado_desafio": "brado", "investida": "investida", "giro_lamina": "giro",
	"couraca_viva": "coracao", "muralha_ferro": "escudo", "seta_arcana": "orbe", "lamina_gelo": "gelo",
	"explosao_solar": "sol", "passo_etereo": "asa", "mente_clara": "olho", "escudo_mana": "escudo",
	"luz_punitiva": "raio", "prece_restauradora": "cruz", "bencao_aurora": "sol", "circulo_renovacao": "anel",
	"fe_serena": "coracao", "escudo_sagrado": "escudo", "graca_final": "estrela",
	"pocao_vida": "frasco", "pocao_mana": "frasco",
	"guerreiro": "espada_escudo", "mago": "cajado", "sacerdote": "cruz",
}
const COR := {
	"pocao_vida": Color(0.9, 0.2, 0.25), "pocao_mana": Color(0.25, 0.45, 1.0),
	"guerreiro": Color(0.85, 0.35, 0.25), "mago": Color(0.45, 0.35, 0.95), "sacerdote": Color(0.95, 0.8, 0.35),
	"couraca_viva": Color(0.9, 0.4, 0.4), "fe_serena": Color(1, 0.6, 0.7), "mente_clara": Color(0.5, 0.75, 1),
}

var tipo := ""
var redondo := false


func _init(t := "", r := false) -> void:
	tipo = t
	redondo = r
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func definir(t: String) -> void:
	tipo = t
	queue_redraw()


func _cor() -> Color:
	if COR.has(tipo):
		return COR[tipo]
	return Efeitos.CORES_SKILL.get(tipo, Color(0.6, 0.6, 0.7))


func _draw() -> void:
	if tipo == "":
		return
	var s := minf(size.x, size.y)
	var c := Vector2(size.x / 2, size.y / 2)
	var cor := _cor()
	if redondo:
		draw_circle(c, s / 2, cor.darkened(0.55))
		draw_circle(c - Vector2(0, s * 0.08), s * 0.4, cor.darkened(0.25))
		draw_circle(c - Vector2(0, s * 0.14), s * 0.26, cor.darkened(0.05))
	else:
		draw_rect(Rect2(Vector2.ZERO, size), cor.darkened(0.6))
		draw_circle(c - Vector2(0, s * 0.1), s * 0.46, cor.darkened(0.35))
		draw_circle(c - Vector2(0, s * 0.16), s * 0.3, cor.darkened(0.12))
	var claro := Color(1, 1, 1, 0.95)
	var sombra := Color(0, 0, 0, 0.35)
	var forma: String = FORMA.get(tipo, "orbe")
	# sombra deslocada + símbolo
	_simbolo(forma, c + Vector2(1.5, 2), s * 0.62, sombra, cor)
	_simbolo(forma, c, s * 0.62, claro, cor)


func _p(c: Vector2, k: float, pts: Array) -> PackedVector2Array:
	var r := PackedVector2Array()
	for q in pts:
		r.append(c + Vector2(q[0], q[1]) * k)
	return r


func _simbolo(forma: String, c: Vector2, k: float, cor: Color, base: Color) -> void:
	match forma:
		"espada":
			draw_colored_polygon(_p(c, k, [[-0.42, 0.42], [0.3, -0.3], [0.42, -0.42], [0.36, -0.24], [-0.36, 0.48]]), cor)
			draw_line(c + Vector2(-0.38, 0.12) * k, c + Vector2(-0.12, 0.38) * k, cor, k * 0.1)
			draw_line(c + Vector2(-0.3, 0.3) * k, c + Vector2(-0.46, 0.46) * k, cor, k * 0.09)
		"espada_escudo":
			draw_colored_polygon(_p(c, k, [[-0.05, -0.4], [0.4, -0.3], [0.38, 0.05], [0.18, 0.38], [-0.05, 0.48], [-0.28, 0.38], [-0.46, 0.05], [-0.48, -0.3]]), cor)
			draw_colored_polygon(_p(c, k, [[-0.05, -0.28], [0.25, -0.2], [0.24, 0.03], [-0.05, 0.34], [-0.33, 0.03], [-0.34, -0.2]]), base.darkened(0.2))
			draw_line(c + Vector2(-0.05, -0.2) * k, c + Vector2(-0.05, 0.28) * k, cor, k * 0.1)
		"brado":
			for i in 3:
				draw_arc(c + Vector2(-0.3, 0) * k, k * (0.25 + 0.2 * i), -0.7, 0.7, 10, cor, k * 0.08)
			draw_circle(c + Vector2(-0.3, 0) * k, k * 0.12, cor)
		"investida":
			draw_colored_polygon(_p(c, k, [[-0.1, -0.35], [0.45, 0], [-0.1, 0.35], [0.05, 0]]), cor)
			for i in 3:
				var y := -0.22 + 0.22 * i
				draw_line(c + Vector2(-0.5, y) * k, c + Vector2(-0.15, y) * k, cor, k * 0.07)
		"giro":
			draw_arc(c, k * 0.38, 0.3, TAU - 0.6, 20, cor, k * 0.1)
			draw_colored_polygon(_p(c, k, [[0.42, -0.02], [0.2, -0.32], [0.56, -0.32]]).duplicate(), cor)
			draw_colored_polygon(_p(c, k, [[-0.06, -0.06], [0.2, -0.16], [0.06, 0.06]]), cor)
		"escudo":
			draw_colored_polygon(_p(c, k, [[0, -0.48], [0.4, -0.32], [0.36, 0.08], [0, 0.48], [-0.36, 0.08], [-0.4, -0.32]]), cor)
			draw_colored_polygon(_p(c, k, [[0, -0.32], [0.24, -0.22], [0.21, 0.05], [0, 0.32]]), base.darkened(0.15))
		"orbe":
			draw_circle(c + Vector2(0.12, -0.12) * k, k * 0.22, cor)
			for i in 3:
				var off := Vector2(-0.12 * (i + 1), 0.12 * (i + 1))
				draw_circle(c + Vector2(0.12, -0.12) * k + off * k * 1.2, k * (0.12 - 0.03 * i), Color(cor, 0.7 - 0.2 * i))
		"gelo":
			for i in 3:
				var a := PI / 3 * i
				var d := Vector2(cos(a), sin(a)) * k * 0.46
				draw_line(c - d, c + d, cor, k * 0.09)
			draw_circle(c, k * 0.1, cor)
		"sol":
			draw_circle(c, k * 0.22, cor)
			for i in 8:
				var a := TAU * i / 8.0
				draw_line(c + Vector2(cos(a), sin(a)) * k * 0.3, c + Vector2(cos(a), sin(a)) * k * 0.48, cor, k * 0.08)
		"asa":
			draw_colored_polygon(_p(c, k, [[-0.4, 0.3], [-0.2, -0.1], [0.1, -0.4], [0.45, -0.42], [0.2, -0.2], [0.38, -0.18], [0.12, 0.0], [0.28, 0.05], [0.0, 0.2]]), cor)
		"olho":
			draw_colored_polygon(_p(c, k, [[-0.48, 0], [-0.2, -0.26], [0.2, -0.26], [0.48, 0], [0.2, 0.26], [-0.2, 0.26]]), cor)
			draw_circle(c, k * 0.17, base.darkened(0.4))
			draw_circle(c, k * 0.07, cor)
		"raio":
			draw_colored_polygon(_p(c, k, [[0.08, -0.5], [-0.25, 0.06], [-0.02, 0.06], [-0.12, 0.5], [0.26, -0.1], [0.04, -0.1], [0.2, -0.5]]), cor)
		"cruz":
			draw_rect(Rect2(c + Vector2(-0.11, -0.45) * k, Vector2(0.22, 0.9) * k), cor)
			draw_rect(Rect2(c + Vector2(-0.38, -0.2) * k, Vector2(0.76, 0.22) * k), cor)
		"anel":
			draw_arc(c, k * 0.36, 0, TAU, 24, cor, k * 0.08)
			for i in 6:
				var a := TAU * i / 6.0
				draw_circle(c + Vector2(cos(a), sin(a)) * k * 0.36, k * 0.08, cor)
			draw_rect(Rect2(c + Vector2(-0.05, -0.18) * k, Vector2(0.1, 0.36) * k), cor)
			draw_rect(Rect2(c + Vector2(-0.18, -0.05) * k, Vector2(0.36, 0.1) * k), cor)
		"coracao":
			draw_circle(c + Vector2(-0.17, -0.1) * k, k * 0.2, cor)
			draw_circle(c + Vector2(0.17, -0.1) * k, k * 0.2, cor)
			draw_colored_polygon(_p(c, k, [[-0.36, -0.02], [0.36, -0.02], [0, 0.42]]), cor)
		"estrela":
			var pts := PackedVector2Array()
			for i in 10:
				var a := -PI / 2 + TAU * i / 10.0
				pts.append(c + Vector2(cos(a), sin(a)) * k * (0.48 if i % 2 == 0 else 0.2))
			draw_colored_polygon(pts, cor)
		"frasco":
			draw_rect(Rect2(c + Vector2(-0.09, -0.46) * k, Vector2(0.18, 0.22) * k), cor)
			draw_circle(c + Vector2(0, 0.12) * k, k * 0.32, cor)
			draw_circle(c + Vector2(0, 0.16) * k, k * 0.24, base.lightened(0.15))
			draw_circle(c + Vector2(-0.1, 0.06) * k, k * 0.06, Color(1, 1, 1, 0.8))
		"cajado":
			draw_line(c + Vector2(-0.35, 0.45) * k, c + Vector2(0.15, -0.15) * k, cor, k * 0.1)
			var pts := PackedVector2Array()
			for i in 8:
				var a := -PI / 2 + TAU * i / 8.0
				pts.append(c + Vector2(0.24, -0.24) * k + Vector2(cos(a), sin(a)) * k * (0.26 if i % 2 == 0 else 0.11))
			draw_colored_polygon(pts, cor)
