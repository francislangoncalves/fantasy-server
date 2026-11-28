package mundo

import (
	"time"

	"fantasy/servidor/internal/jogo"
)

var fusoBrasilia = func() *time.Location {
	if l, err := time.LoadLocation("America/Sao_Paulo"); err == nil {
		return l
	}
	return time.FixedZone("BRT", -3*3600)
}()

func (m *Mundo) hoje() string { return m.agora.In(fusoBrasilia).Format("2006-01-02") }

// objetivoAtual devolve quanto falta/tem de um objetivo.
func (m *Mundo) contagem(j *Jogador, mi *jogo.Missao, est *jogo.EstadoMissao, i int) int {
	o := mi.Objetivos[i]
	if o.Tipo == "coletar" {
		return min(o.Qtd, contarItem(j, o.Alvo))
	}
	if i < len(est.Contagem) {
		return min(o.Qtd, est.Contagem[i])
	}
	return 0
}

func (m *Mundo) completa(j *Jogador, mi *jogo.Missao, est *jogo.EstadoMissao) bool {
	for i, o := range mi.Objetivos {
		if m.contagem(j, mi, est, i) < o.Qtd {
			return false
		}
	}
	return true
}

// avancar soma 1 em todo objetivo ativo que bate com o teste.
func (m *Mundo) avancar(j *Jogador, teste func(o jogo.Objetivo) bool) {
	for id, est := range j.Prog.Missoes {
		mi := jogo.Missoes[id]
		if mi == nil {
			continue
		}
		for i, o := range mi.Objetivos {
			if o.Tipo == "coletar" || !teste(o) {
				continue
			}
			for len(est.Contagem) <= i {
				est.Contagem = append(est.Contagem, 0)
			}
			if est.Contagem[i] < o.Qtd {
				est.Contagem[i]++
				j.fichaSuja = true
				if est.Contagem[i] == o.Qtd {
					m.msg(j, mi.Nome+": "+o.Texto()+" ("+itoa(int64(o.Qtd))+"/"+itoa(int64(o.Qtd))+")", "missao")
				}
			}
		}
	}
}

func (m *Mundo) progressoKill(j *Jogador, mob *Mob) {
	m.avancar(j, func(o jogo.Objetivo) bool {
		if o.Tipo == "matar" {
			return o.Alvo == mob.Tipo.ID
		}
		return o.Tipo == "patrulha" && mob.Nivel >= j.Nivel-3
	})
}

func (m *Mundo) progressoTreino(j *Jogador) {
	m.avancar(j, func(o jogo.Objetivo) bool { return o.Tipo == "treino" })
}

func (m *Mundo) vistaMissoes(j *Jogador) []map[string]any {
	l := []map[string]any{}
	for _, id := range jogo.OrdemMissoes {
		est, ok := j.Prog.Missoes[id]
		if !ok {
			continue
		}
		mi := jogo.Missoes[id]
		obj := []map[string]any{}
		for i, o := range mi.Objetivos {
			obj = append(obj, map[string]any{"texto": o.Texto(), "atual": m.contagem(j, mi, est, i), "qtd": o.Qtd})
		}
		l = append(l, map[string]any{"id": id, "nome": mi.Nome, "texto": mi.Texto, "npc_entrega": mi.Entrega,
			"completa": m.completa(j, mi, est), "obj": obj})
	}
	return l
}

func (m *Mundo) disponivel(j *jogo.Missao, p *jogo.Progresso, nivel int, hoje string) bool {
	if _, ativa := p.Missoes[j.ID]; ativa {
		return false
	}
	if nivel < j.Nivel {
		return false
	}
	if j.Diaria {
		return p.DiariaDia != hoje
	}
	if p.Concluiu(j.ID) {
		return false
	}
	return j.Requer == 0 || p.Concluiu(j.Requer)
}

// FalarNPC: conversa (conta objetivos "falar com") e lista missões e loja.
func (m *Mundo) FalarNPC(id int64, npc string) (map[string]any, string) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.agora = m.Relogio()
	j, erro := m.jogadorVivo(id)
	if erro != "" {
		return nil, erro
	}
	n, erro := m.npcPerto(j, npc)
	if erro != "" {
		return nil, erro
	}
	m.avancar(j, func(o jogo.Objetivo) bool { return o.Tipo == "falar" && o.Alvo == npc })
	hoje := m.hoje()
	disp := []map[string]any{}
	entregaveis := []map[string]any{}
	for _, mid := range jogo.OrdemMissoes {
		mi := jogo.Missoes[mid]
		if mi.NPC == npc && m.disponivel(mi, &j.Prog, j.Nivel, hoje) {
			objs := []string{}
			for _, o := range mi.Objetivos {
				objs = append(objs, o.Texto()+" ("+itoa(int64(o.Qtd))+")")
			}
			xp := mi.XP
			if mi.Diaria {
				xp = jogo.XPDiaria(j.Nivel)
			}
			disp = append(disp, map[string]any{"id": mi.ID, "nome": mi.Nome, "texto": mi.Texto, "nivel": mi.Nivel,
				"objetivos": objs, "xp": xp, "ouro": mi.Ouro, "itens": mi.TextoItens(j.Classe)})
		}
		if est, ativa := j.Prog.Missoes[mid]; ativa && mi.Entrega == npc && m.completa(j, mi, est) {
			entregaveis = append(entregaveis, map[string]any{"id": mi.ID, "nome": mi.Nome})
		}
	}
	loja := []map[string]any{}
	for _, b := range n.Loja {
		base := jogo.Bases[b]
		loja = append(loja, map[string]any{"item": b, "nome": base.Nome, "preco": base.Preco})
	}
	return map[string]any{"npc": map[string]any{"id": n.ID, "nome": n.Nome, "fala": n.Fala},
		"disponiveis": disp, "entregaveis": entregaveis, "loja": loja, "repara": n.Repara}, ""
}

func (m *Mundo) AceitarMissao(id int64, missao int, npc string) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.agora = m.Relogio()
	j, erro := m.jogadorVivo(id)
	if erro != "" {
		return erro
	}
	mi := jogo.Missoes[missao]
	if mi == nil || mi.NPC != npc {
		return "missão desconhecida"
	}
	if _, erro := m.npcPerto(j, npc); erro != "" {
		return erro
	}
	if !m.disponivel(mi, &j.Prog, j.Nivel, m.hoje()) {
		return "esta missão não está disponível para você"
	}
	if len(j.Prog.Missoes) >= jogo.MaxMissoes {
		return "você já tem 15 missões ativas"
	}
	j.Prog.Missoes[mi.ID] = &jogo.EstadoMissao{Contagem: make([]int, len(mi.Objetivos))}
	m.msg(j, "Nova missão: "+mi.Nome, "missao")
	j.fichaSuja = true
	return ""
}

func (m *Mundo) AbandonarMissao(id int64, missao int) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	j := m.jogadores[id]
	if j == nil {
		return "personagem fora do jogo"
	}
	if _, ok := j.Prog.Missoes[missao]; !ok {
		return "missão não está ativa"
	}
	delete(j.Prog.Missoes, missao)
	j.fichaSuja = true
	return ""
}

func (m *Mundo) EntregarMissao(id int64, missao int, npc string) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.agora = m.Relogio()
	j, erro := m.jogadorVivo(id)
	if erro != "" {
		return erro
	}
	mi := jogo.Missoes[missao]
	est, ativa := j.Prog.Missoes[missao]
	if mi == nil || !ativa {
		return "missão não está ativa"
	}
	if mi.Entrega != npc {
		return "entregue esta missão a outra pessoa"
	}
	if _, erro := m.npcPerto(j, npc); erro != "" {
		return erro
	}
	if !m.completa(j, mi, est) {
		return "a missão ainda não foi completada"
	}
	// Espaço para as recompensas (itens de coleta saem antes).
	precisa := 0
	for _, r := range mi.Itens {
		if r.Base == "arma_classe" || jogo.Bases[r.Base].Tipo == "equip" || contarItem(j, r.Base) == 0 {
			precisa++
		}
	}
	livres := espacosLivres(j)
	for _, o := range mi.Objetivos {
		if o.Tipo == "coletar" && contarItem(j, o.Alvo) == o.Qtd {
			livres++ // a pilha inteira some ao entregar
		}
	}
	if livres < precisa {
		return "libere espaço no inventário para receber a recompensa"
	}
	for _, o := range mi.Objetivos {
		if o.Tipo == "coletar" {
			removerItem(j, o.Alvo, o.Qtd)
		}
	}
	delete(j.Prog.Missoes, missao)
	if mi.Diaria {
		j.Prog.DiariaDia = m.hoje()
	} else {
		j.Prog.Concluidas = append(j.Prog.Concluidas, mi.ID)
	}
	m.msg(j, "Missão concluída: "+mi.Nome, "missao")
	xp := mi.XP
	if mi.Diaria {
		xp = jogo.XPDiaria(j.Nivel)
	}
	if mi.Ouro > 0 {
		j.Ouro += mi.Ouro
		m.msg(j, "+"+itoa(mi.Ouro)+" moedas", "ouro")
	}
	for _, r := range mi.Itens {
		base := r.Base
		if base == "arma_classe" {
			base = "arma_" + j.Classe
		}
		if jogo.Bases[base].Tipo == "equip" {
			m.darItem(j, jogo.NovoEquip(base, r.Nivel, r.Raridade))
		} else {
			m.darItem(j, jogo.NovoItem(base, r.Qtd))
		}
	}
	if mi.PontoSkill > 0 {
		j.Prog.Pontos += mi.PontoSkill
		m.msg(j, "+1 ponto de skill!", "sistema")
	}
	if mi.Titulo != "" {
		j.Prog.Titulo = mi.Titulo
		m.msg(j, "Novo título: "+mi.Titulo, "sistema")
	}
	m.Anotar("missao_concluida", j.ID, map[string]any{"missao": mi.ID})
	m.ganharXP(j, xp)
	j.fichaSuja = true
	return ""
}
