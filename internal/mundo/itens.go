package mundo

import (
	"math"
	"time"

	"fantasy/servidor/internal/jogo"
)

// darItem coloca no inventário (empilha quando dá). false = inventário cheio.
func (m *Mundo) darItem(j *Jogador, it *jogo.Item) bool {
	inv := j.Prog.Inventario
	nome := it.Nome()
	if it.Empilha() && it.Qtd > 1 {
		nome = itoa(int64(it.Qtd)) + "× " + nome
	}
	if it.Empilha() {
		for _, x := range inv {
			if x != nil && x.Base == it.Base && x.Qtd < jogo.MaxPilha {
				cabe := min(jogo.MaxPilha-x.Qtd, it.Qtd)
				x.Qtd += cabe
				it.Qtd -= cabe
				if it.Qtd == 0 {
					break
				}
			}
		}
	}
	if !it.Empilha() || it.Qtd > 0 {
		livre := -1
		for i, x := range inv {
			if x == nil {
				livre = i
				break
			}
		}
		if livre < 0 {
			m.msg(j, "Inventário cheio: "+it.Nome()+" foi perdido.", "erro")
			j.fichaSuja = true
			return false
		}
		inv[livre] = it
	}
	m.msg(j, "Você recebeu "+nome, "item")
	j.fichaSuja = true
	return true
}

func contarItem(j *Jogador, base string) int {
	n := 0
	for _, x := range j.Prog.Inventario {
		if x != nil && x.Base == base {
			n += x.Qtd
		}
	}
	return n
}

func removerItem(j *Jogador, base string, qtd int) {
	for i, x := range j.Prog.Inventario {
		if qtd == 0 {
			return
		}
		if x != nil && x.Base == base {
			tira := min(x.Qtd, qtd)
			x.Qtd -= tira
			qtd -= tira
			if x.Qtd <= 0 {
				j.Prog.Inventario[i] = nil
			}
		}
	}
}

func espacosLivres(j *Jogador) int {
	n := 0
	for _, x := range j.Prog.Inventario {
		if x == nil {
			n++
		}
	}
	return n
}

func (m *Mundo) jogadorVivo(id int64) (*Jogador, string) {
	j := m.jogadores[id]
	if j == nil {
		return nil, "personagem fora do jogo"
	}
	if j.Morto {
		return nil, "você está caído"
	}
	return j, ""
}

func slotValido(slot int) bool { return slot >= 0 && slot < jogo.MaxInventario }

// UsarItem: poções (recarga compartilhada de 15 s).
func (m *Mundo) UsarItem(id int64, slot int) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.agora = m.Relogio()
	j, erro := m.jogadorVivo(id)
	if erro != "" {
		return erro
	}
	if !slotValido(slot) || j.Prog.Inventario[slot] == nil {
		return "espaço vazio"
	}
	it := j.Prog.Inventario[slot]
	if it.Info().Tipo != "consumivel" {
		return "este item não pode ser usado"
	}
	if m.agora.Before(j.pocaoPronta) {
		return "poção em recarga"
	}
	switch it.Base {
	case "pocao_vida":
		j.HP = math.Min(j.HPMx, j.HP+80)
	case "pocao_mana":
		j.MP = math.Min(j.MPMx, j.MP+60)
	}
	j.pocaoPronta = m.agora.Add(time.Duration(jogo.RecargaPocao * float64(time.Second)))
	it.Qtd--
	if it.Qtd <= 0 {
		j.Prog.Inventario[slot] = nil
	}
	j.fichaSuja = true
	return ""
}

func (m *Mundo) Equipar(id int64, slot int) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	j, erro := m.jogadorVivo(id)
	if erro != "" {
		return erro
	}
	if !slotValido(slot) || j.Prog.Inventario[slot] == nil {
		return "espaço vazio"
	}
	it := j.Prog.Inventario[slot]
	b := it.Info()
	if b.Tipo != "equip" {
		return "este item não é um equipamento"
	}
	if b.Classe != "" && b.Classe != j.Classe {
		return "sua classe não usa este item"
	}
	if j.Nivel < it.Nivel-2 {
		return "nível insuficiente (precisa do nível " + itoa(int64(it.Nivel-2)) + ")"
	}
	velho := j.Prog.Equip[b.Slot]
	j.Prog.Equip[b.Slot] = it
	j.Prog.Inventario[slot] = velho // troca de lugar (pode ser nil)
	m.recalcular(j)
	j.fichaSuja = true
	return ""
}

func (m *Mundo) Desequipar(id int64, slotEquip string) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	j, erro := m.jogadorVivo(id)
	if erro != "" {
		return erro
	}
	it := j.Prog.Equip[slotEquip]
	if it == nil {
		return "nada equipado aí"
	}
	for i, x := range j.Prog.Inventario {
		if x == nil {
			j.Prog.Inventario[i] = it
			delete(j.Prog.Equip, slotEquip)
			m.recalcular(j)
			j.fichaSuja = true
			return ""
		}
	}
	return "inventário cheio"
}

func (m *Mundo) Descartar(id int64, slot int) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	j := m.jogadores[id]
	if j == nil {
		return "personagem fora do jogo"
	}
	if !slotValido(slot) || j.Prog.Inventario[slot] == nil {
		return "espaço vazio"
	}
	if j.Prog.Inventario[slot].Info().Tipo == "missao" {
		return "itens de missão não podem ser descartados"
	}
	it := j.Prog.Inventario[slot]
	if it.Rar >= jogo.Raro {
		m.Anotar("item_descartado", j.ID, map[string]any{"item": it.Base, "raridade": it.Rar, "nivel": it.Nivel})
	}
	j.Prog.Inventario[slot] = nil
	j.fichaSuja = true
	return ""
}

// npcPerto confere que o jogador está a até 4 m do NPC.
func (m *Mundo) npcPerto(j *Jogador, npc string) (*jogo.NPC, string) {
	n := jogo.NPCPorID(npc)
	if n == nil {
		return nil, "personagem desconhecido"
	}
	if dist(j.X, j.Z, n.X, n.Z) > jogo.DistanciaNPC+jogo.ToleranciaAlc {
		return nil, "chegue mais perto de " + n.Nome
	}
	return n, ""
}

func (m *Mundo) Comprar(id int64, npc, base string, qtd int) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	j, erro := m.jogadorVivo(id)
	if erro != "" {
		return erro
	}
	n, erro := m.npcPerto(j, npc)
	if erro != "" {
		return erro
	}
	vende := false
	for _, x := range n.Loja {
		vende = vende || x == base
	}
	b := jogo.Bases[base]
	if !vende || b == nil || b.Preco <= 0 {
		return n.Nome + " não vende isso"
	}
	if qtd < 1 || qtd > jogo.MaxPilha {
		return "quantidade inválida"
	}
	preco := b.Preco * int64(qtd)
	if j.Ouro < preco {
		return "moedas insuficientes"
	}
	// Confere espaço antes de cobrar.
	cabe := 0
	for _, x := range j.Prog.Inventario {
		if x == nil {
			cabe += jogo.MaxPilha
		} else if x.Base == base {
			cabe += jogo.MaxPilha - x.Qtd
		}
	}
	if cabe < qtd {
		return "inventário cheio"
	}
	j.Ouro -= preco
	m.darItem(j, jogo.NovoItem(base, qtd))
	return ""
}

func (m *Mundo) Reparar(id int64, npc string) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	j, erro := m.jogadorVivo(id)
	if erro != "" {
		return erro
	}
	n, erro := m.npcPerto(j, npc)
	if erro != "" {
		return erro
	}
	if !n.Repara {
		return n.Nome + " não faz reparos"
	}
	var custo int64
	for _, it := range j.Prog.Equip {
		if it != nil {
			custo += jogo.CustoReparo(it)
		}
	}
	if custo == 0 {
		return "seu equipamento já está perfeito"
	}
	if j.Ouro < custo {
		return "o reparo custa " + itoa(custo) + " moedas"
	}
	j.Ouro -= custo
	for _, it := range j.Prog.Equip {
		if it != nil {
			it.Dur = 100
		}
	}
	m.recalcular(j)
	m.msg(j, "Equipamento reparado por "+itoa(custo)+" moedas.", "ouro")
	j.fichaSuja = true
	return ""
}

// ---------- ficha (o que o cliente mostra nas janelas) ----------

func vistaItem(it *jogo.Item) map[string]any {
	if it == nil {
		return nil
	}
	b := it.Info()
	v := map[string]any{"b": it.Base, "nome": it.Nome(), "tipo": b.Tipo}
	if it.Empilha() {
		v["q"] = it.Qtd
	} else {
		v["slot"] = b.Slot
		v["n"] = it.Nivel
		v["r"] = it.Rar
		v["d"] = it.Dur
		if len(it.Bonus) > 0 {
			v["bo"] = it.Bonus
		}
		if b.Classe != "" {
			v["classe"] = b.Classe
		}
		if a, val := it.AtributoBase(); a != "" {
			v["base"] = map[string]any{a: math.Round(val*10) / 10}
		}
	}
	return v
}

func (m *Mundo) enviarFicha(j *Jogador) {
	skills := []map[string]any{}
	for _, s := range jogo.SkillsDaClasse[j.Classe] {
		rank := j.Prog.Skills[s.ID]
		mp := s.MP
		if rank > 0 {
			mp = int(custoMP(s, rank))
		}
		skills = append(skills, map[string]any{"id": s.ID, "nome": s.Nome, "nivel": s.Nivel, "rank": rank,
			"passiva": s.Passiva, "mp": mp, "recarga": s.Recarga, "conj": s.Conjuracao, "alcance": s.Alcance,
			"desc": s.Descricao, "liberada": rank > 0})
	}
	inv := make([]map[string]any, len(j.Prog.Inventario))
	for i, it := range j.Prog.Inventario {
		inv[i] = vistaItem(it)
	}
	equip := map[string]any{}
	for s, it := range j.Prog.Equip {
		if it != nil {
			equip[s] = vistaItem(it)
		}
	}
	concluidas := append([]int{}, j.Prog.Concluidas...)
	m.enviarJSON(j, map[string]any{"tipo": "ficha",
		"atributos": map[string]any{"hp_max": int(j.HPMx), "mp_max": int(j.MPMx), "ataque": math.Round(j.ataque()*10) / 10,
			"magia": math.Round(j.magia()*10) / 10, "defesa": math.Round(j.defesa()*10) / 10,
			"critico": math.Round((jogo.CriticoFisico+j.critExtra)*1000) / 10},
		"pontos": j.Prog.Pontos, "titulo": j.Prog.Titulo, "ouro": j.Ouro,
		"skills": skills, "inventario": inv, "equip": equip,
		"missoes": m.vistaMissoes(j), "concluidas": concluidas})
}

// Ficha reenvia a ficha completa (pedido do cliente).
func (m *Mundo) PedirFicha(id int64) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	j := m.jogadores[id]
	if j == nil {
		return "personagem fora do jogo"
	}
	m.enviarFicha(j)
	if j.grupo != nil {
		m.atualizarGrupo(j.grupo)
	}
	return ""
}
