package mundo

import (
	"strings"

	"fantasy/servidor/internal/jogo"
)

// Grupo de até 5 jogadores: dividem XP (com bônus), moedas e drops, e
// contam kills de missão juntos.
type Grupo struct {
	Lider   int64
	Membros []int64
}

// lider devolve o jogador que representa a "equipe" de j.
func (m *Mundo) lider(j *Jogador) *Jogador {
	if j.grupo != nil {
		if l := m.jogadores[j.grupo.Lider]; l != nil {
			return l
		}
	}
	return j
}

// membrosPerto: membros vivos da equipe de l a até 40 m do ponto.
func (m *Mundo) membrosPerto(l *Jogador, x, z float64) []*Jogador {
	if l == nil {
		return nil
	}
	ids := []int64{l.ID}
	if l.grupo != nil {
		ids = l.grupo.Membros
	}
	var r []*Jogador
	for _, id := range ids {
		if j := m.jogadores[id]; j != nil && !j.Morto && dist(j.X, j.Z, x, z) <= jogo.RaioGrupo {
			r = append(r, j)
		}
	}
	return r
}

func (m *Mundo) porNome(nome string) *Jogador {
	for _, j := range m.jogadores {
		if strings.EqualFold(j.Nome, nome) {
			return j
		}
	}
	return nil
}

func (m *Mundo) ConvidarGrupo(id int64, nome string) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	j := m.jogadores[id]
	if j == nil {
		return "personagem fora do jogo"
	}
	o := m.porNome(nome)
	if o == nil {
		return "jogador não encontrado"
	}
	if o.ID == j.ID {
		return "você não pode se convidar"
	}
	if o.grupo != nil {
		return o.Nome + " já está em um grupo"
	}
	if j.grupo != nil {
		if j.grupo.Lider != j.ID {
			return "só o líder convida"
		}
		if len(j.grupo.Membros) >= jogo.MaxGrupo {
			return "o grupo está cheio"
		}
	}
	o.conviteDe = j.ID
	m.enviarJSON(o, map[string]any{"tipo": "convite_grupo", "de": j.Nome})
	m.msg(j, "Convite enviado para "+o.Nome, "sistema")
	return ""
}

func (m *Mundo) AceitarGrupo(id int64) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	j := m.jogadores[id]
	if j == nil {
		return "personagem fora do jogo"
	}
	l := m.jogadores[j.conviteDe]
	j.conviteDe = 0
	if l == nil {
		return "o convite expirou"
	}
	if j.grupo != nil {
		return "você já está em um grupo"
	}
	if l.grupo == nil {
		l.grupo = &Grupo{Lider: l.ID, Membros: []int64{l.ID}}
	}
	if len(l.grupo.Membros) >= jogo.MaxGrupo {
		return "o grupo está cheio"
	}
	l.grupo.Membros = append(l.grupo.Membros, j.ID)
	j.grupo = l.grupo
	m.atualizarGrupo(l.grupo)
	return ""
}

func (m *Mundo) SairGrupo(id int64) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	j := m.jogadores[id]
	if j == nil || j.grupo == nil {
		return "você não está em um grupo"
	}
	m.sairDoGrupo(j)
	return ""
}

func (m *Mundo) sairDoGrupo(j *Jogador) {
	g := j.grupo
	if g == nil {
		return
	}
	j.grupo = nil
	n := g.Membros[:0]
	for _, id := range g.Membros {
		if id != j.ID {
			n = append(n, id)
		}
	}
	g.Membros = n
	m.enviarJSON(j, map[string]any{"tipo": "grupo", "lider": 0, "membros": []any{}})
	if len(g.Membros) == 1 { // sobrou um: o grupo acaba
		if o := m.jogadores[g.Membros[0]]; o != nil {
			o.grupo = nil
			m.enviarJSON(o, map[string]any{"tipo": "grupo", "lider": 0, "membros": []any{}})
		}
		return
	}
	if g.Lider == j.ID && len(g.Membros) > 0 {
		g.Lider = g.Membros[0]
	}
	m.atualizarGrupo(g)
}

func (m *Mundo) atualizarGrupo(g *Grupo) {
	if g == nil {
		return
	}
	membros := []map[string]any{}
	for _, id := range g.Membros {
		if j := m.jogadores[id]; j != nil {
			membros = append(membros, map[string]any{"id": j.ID, "nome": j.Nome, "classe": j.Classe,
				"nivel": j.Nivel, "hp": hpInt(j.HP), "hp_max": int(j.HPMx)})
		}
	}
	for _, id := range g.Membros {
		if j := m.jogadores[id]; j != nil {
			m.enviarJSON(j, map[string]any{"tipo": "grupo", "lider": g.Lider, "membros": membros})
		}
	}
}
