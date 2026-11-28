# Modo de demonstração (só para desenvolvimento): monta o mundo com dados
# falsos, sem servidor, e salva uma foto da tela. Uso:
#   Godot --path cliente -- --demo-foto /caminho/foto.png
extends RefCounted


static func mapa() -> Dictionary:
	var f := FileAccess.open("res://dados/demo_mapa.json", FileAccess.READ)
	if f:
		return JSON.parse_string(f.get_as_text())
	var obst: Array = [
		{"tipo": "casa", "x": -12, "z": -10, "l": 6, "p": 5}, {"tipo": "casa", "x": 12, "z": -10, "l": 6, "p": 5},
		{"tipo": "casa", "x": -12, "z": 12, "l": 5, "p": 6}, {"tipo": "poco", "x": 0, "z": 6, "l": 2, "p": 2},
		{"tipo": "cerca", "x": -20, "z": -36, "l": 32, "p": 0.6}, {"tipo": "cerca", "x": 20, "z": -36, "l": 32, "p": 0.6},
		{"tipo": "ruina", "x": 30, "z": -60, "l": 6, "p": 6}, {"tipo": "pedra", "x": 8, "z": -28, "l": 3, "p": 2},
		{"tipo": "altar", "x": 0, "z": -18, "l": 3, "p": 3},
	]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 120:
		var x := rng.randf_range(-115, 115)
		var z := rng.randf_range(-115, 115)
		if absf(x) < 38 and absf(z) < 38:
			continue
		obst.append({"tipo": "arvore", "x": x, "z": z, "l": rng.randf_range(1.2, 2.2), "p": 1.5})
	return {"id": "vila_inicial", "nome": "Vila de Aurora", "limite": 120, "obstaculos": obst,
		"zonas": [{"id": "vila", "nome": "Vila de Aurora", "x": 0, "z": 0, "l": 72, "p": 72, "cor": "#7fb069"},
			{"id": "campos", "nome": "Campos do Sol", "x": 0, "z": -75, "l": 90, "p": 70, "cor": "#a7c957"}],
		"npcs": [{"id": "mirela", "nome": "Anciã Mirela", "x": -3, "z": -4, "papel": "Líder da vila"},
			{"id": "tessa", "nome": "Guarda Tessa", "x": 3, "z": -6, "papel": "Combate"},
			{"id": "ilo", "nome": "Herbalista Ilo", "x": -7, "z": 2, "papel": "Poções"},
			{"id": "borin", "nome": "Ferreiro Borin", "x": 7, "z": 3, "papel": "Equipamento"}],
		"altar": {"x": 0, "z": -18}}


static func estado(t: float) -> Dictionary:
	var mobs: Array = []
	var tipos := ["coelho", "broto", "javali", "gosma", "corvo", "lobo", "duende", "golem", "rainha", "boneco", "alfa", "gotinha"]
	var nomes := ["Coelho-de-Musgo", "Broto Saltitante", "Javali Cinzento", "Gosma de Orvalho", "Corvo Gatuno", "Lobo da Névoa", "Duende Ferrugento", "Golem de Barro", "Rainha Espinhosa", "Boneco de Treino", "Alfa da Matilha", "Gotinha"]
	for i in tipos.size():
		var cat := "elite" if tipos[i] in ["golem", "alfa"] else ("chefe" if tipos[i] == "rainha" else "normal")
		mobs.append({"id": -(i + 1), "t": tipos[i], "n": nomes[i], "nv": i + 1, "cat": cat,
			"x": -14.0 + (i % 6) * 5.5, "z": -24.0 - floorf(i / 6.0) * 7.0, "r": 0.4, "hp": 40 if i == 2 else 100, "hp_max": 100, "morto": false})
	return {"tipo": "estado", "tick": 1,
		"jogadores": [{"id": 1, "nome": "Aldric", "classe": "guerreiro", "nivel": 3, "x": -2, "z": -14, "r": 3.0, "hp": 180, "hp_max": 180},
			{"id": 2, "nome": "Lúmina", "classe": "mago", "nivel": 3, "x": -4.5, "z": -13, "r": 3.0, "hp": 90, "hp_max": 101},
			{"id": 3, "nome": "Seren", "classe": "sacerdote", "nivel": 2, "x": 0.5, "z": -12.5, "r": 3.0, "hp": 110, "hp_max": 110}],
		"mobs": mobs, "ev": [],
		"eu": {"hp": 150, "hp_max": 180, "mp": 22, "mp_max": 36, "nivel": 3, "xp": 120, "xp_prox": 318, "ouro": 45,
			"morto": false, "alvo": -3, "pontos": 1, "rec": {"golpe_firme": 2.4}, "gcd": 0.0, "pocao": 0,
			"conj": null, "efeitos": []}}


static func ficha() -> Dictionary:
	var inv: Array = []
	inv.resize(30)
	inv[0] = {"b": "pocao_vida", "nome": "Poção Menor de Vida", "tipo": "consumivel", "q": 5}
	inv[1] = {"b": "pocao_mana", "nome": "Poção Menor de Mana", "tipo": "consumivel", "q": 3}
	inv[2] = {"b": "tufo_musgo", "nome": "Tufo de Musgo", "tipo": "material", "q": 7}
	inv[3] = {"b": "botas", "nome": "Botas Comuns", "tipo": "equip", "slot": "botas", "n": 3, "r": 0, "d": 100}
	return {"tipo": "ficha", "atributos": {"hp_max": 180, "mp_max": 36, "ataque": 16.8, "magia": 2.4, "defesa": 14.4, "critico": 5},
		"pontos": 1, "skills": [
			{"id": "golpe_firme", "nome": "Golpe Firme", "nivel": 1, "rank": 1, "passiva": false, "mp": 6, "recarga": 4, "conj": 0, "alcance": 2.5, "desc": "160% Atq + 10 de dano físico", "liberada": true},
			{"id": "brado_desafio", "nome": "Brado de Desafio", "nivel": 3, "rank": 1, "passiva": false, "mp": 10, "recarga": 12, "conj": 0, "alcance": 8, "desc": "Provoca até 5 mobs", "liberada": true},
			{"id": "investida", "nome": "Investida", "nivel": 5, "rank": 0, "passiva": false, "mp": 12, "recarga": 15, "conj": 0, "alcance": 15, "desc": "Corre até o alvo", "liberada": false},
			{"id": "giro_lamina", "nome": "Giro de Lâmina", "nivel": 8, "rank": 0, "passiva": false, "mp": 18, "recarga": 10, "conj": 0, "alcance": 4, "desc": "90% Atq em área", "liberada": false},
			{"id": "couraca_viva", "nome": "Couraça Viva", "nivel": 10, "rank": 0, "passiva": true, "desc": "+10% HP", "liberada": false},
			{"id": "muralha_ferro", "nome": "Muralha de Ferro", "nivel": 12, "rank": 0, "passiva": false, "mp": 20, "recarga": 60, "conj": 0, "alcance": 0, "desc": "-40% de dano", "liberada": false}],
		"inventario": inv,
		"equip": {"arma": {"b": "arma_guerreiro", "nome": "Espada Incomum", "tipo": "equip", "slot": "arma", "n": 2, "r": 1, "bo": {"ataque": 4.5}, "d": 100, "atq": 6.4}},
		"missoes": [{"id": 2, "nome": "Primeiro Golpe", "npc_entrega": "tessa", "completa": false, "obj": [{"texto": "Derrotar Coelho-de-Musgo", "atual": 3, "qtd": 5}]}],
		"concluidas": [1]}
