# Opções gráficas (salvas no PC do jogador). Na primeira vez, se o PC for
# modesto (até 4 núcleos ou até 6 GB de RAM), já começa no modo leve.
extends Node

signal mudou

const ARQUIVO := "user://opcoes.cfg"
const DISTANCIAS := {"curta": 45.0, "media": 70.0, "longa": 110.0}

var escala := 1.0          # escala de resolução 3D (0.7 a 1.0)
var sombras := true
var distancia := "media"
var mostrar_fps := true


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(ARQUIVO) == OK:
		escala = cfg.get_value("grafico", "escala", 1.0)
		sombras = cfg.get_value("grafico", "sombras", true)
		distancia = cfg.get_value("grafico", "distancia", "media")
		mostrar_fps = cfg.get_value("grafico", "fps", true)
	else:
		var ram_gb := float(OS.get_memory_info().get("physical", 8.0 * 1073741824.0)) / 1073741824.0
		if OS.get_processor_count() <= 4 or ram_gb <= 6.0:
			escala = 0.8
			sombras = false
			distancia = "curta"
		salvar()
	aplicar()


func distancia_m() -> float:
	return DISTANCIAS.get(distancia, 70.0)


func aplicar() -> void:
	var vp := get_viewport()
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = clampf(escala, 0.5, 1.0)
	mudou.emit()


func salvar() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("grafico", "escala", escala)
	cfg.set_value("grafico", "sombras", sombras)
	cfg.set_value("grafico", "distancia", distancia)
	cfg.set_value("grafico", "fps", mostrar_fps)
	cfg.save(ARQUIVO)
