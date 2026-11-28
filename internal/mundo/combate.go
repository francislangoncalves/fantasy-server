package mundo

import (
	"fmt"
	"math"
	"time"

	"fantasy/servidor/internal/jogo"
)

// ---------- atributos e progressão ----------

func (m *Mundo) temPassiva(j *Jogador, id string) bool {
	return j.Prog.Skills[id] > 0
}

// liberarSkills dá o grau 1 de cada skill cujo nível já foi alcançado.
func (m *Mundo) liberarSkills(j *Jogador) {
	for _, s := range jogo.SkillsDaClasse[j.Classe] {
		if j.Nivel >= s.Nivel && j.Prog.Skills[s.ID] == 0 {
			j.Prog.Skills[s.ID] = 1
		}
	}
}

// recalcular: atributos = base do nível + equipamento + passivas.
func (m *Mundo) recalcular(j *Jogador) {
	b := jogo.AtributosBase(j.Classe, j.Nivel)
	soma := map[string]float64{}
	pct := map[string]float64{}
	for _, it := range j.Prog.Equip {
		if it == nil || it.Dur <= 0 {
			continue
		}
		if a, v := it.AtributoBase(); a != "" {
			soma[a] += v
		}
		for k, v := range it.Bonus {
			pct[k] += v
		}
	}
	hpMx := (b.HPMax + soma["hp"]) * (1 + pct["hp"]/100)
	if m.temPassiva(j, "couraca_viva") {
		hpMx *= 1.10
	}
	j.HPMx = math.Round(hpMx)
	j.MPMx = math.Round((b.MPMax + soma["mp"]) * (1 + pct["mp"]/100))
	j.Atq = (b.Ataque + soma["ataque"]) * (1 + pct["ataque"]/100)
	j.Mag = (b.Magia + soma["magia"]) * (1 + pct["magia"]/100)
	j.Def = (b.Defesa + soma["defesa"]) * (1 + pct["defesa"]/100)
	j.critExtra = pct["critico"] / 100
	j.HP = math.Min(j.HP, j.HPMx)
	j.MP = math.Min(j.MP, j.MPMx)
}

// Valores efetivos, com buffs ativos.
func (a *Ator) ataque() float64 {
	v := a.Atq
	if a.tem("bencao") {
		v *= 1.08
	}
	return v
}

func (a *Ator) magia() float64 {
	v := a.Mag
	if a.tem("bencao") {
		v *= 1.08
	}
	return v
}

func (a *Ator) defesa() float64 {
	v := a.Def
	if a.tem("bencao") {
		v += 5
	}
	if e := a.efeito("defesa_pct"); e != nil {
		v *= 1 + e.Valor
	}
	return v
}

// ganharXP aplica o XP e sobe de nível quantas vezes for preciso.
func (m *Mundo) ganharXP(j *Jogador, xp int64) {
	if xp <= 0 || j.Nivel >= jogo.NivelMaximo {
		return
	}
	j.XP += xp
	m.msg(j, fmt.Sprintf("+%d XP", xp), "xp")
	subiu := false
	for j.Nivel < jogo.NivelMaximo && j.XP >= jogo.XPProximo(j.Nivel) {
		j.XP -= jogo.XPProximo(j.Nivel)
		j.Nivel++
		j.Prog.Pontos++
		subiu = true
	}
	if j.Nivel >= jogo.NivelMaximo {
		j.XP = 0
	}
	if subiu {
		m.liberarSkills(j)
		m.recalcular(j)
		j.HP, j.MP = j.HPMx, j.MPMx
		m.evento(j.X, j.Z, map[string]any{"t": "nivel", "id": j.ID, "nivel": j.Nivel})
		m.msg(j, fmt.Sprintf("Você alcançou o nível %d! (+1 ponto de skill)", j.Nivel), "sistema")
		m.Anotar("nivel", j.ID, map[string]any{"nivel": j.Nivel})
		m.atualizarGrupo(j.grupo)
	}
	j.fichaSuja = true
}

// ---------- alvos ----------

func (m *Mundo) ator(id int64) *Ator {
	if id < 0 {
		if mob, ok := m.mobs[id]; ok {
			return &mob.Ator
		}
		return nil
	}
	if j, ok := m.jogadores[id]; ok {
		return &j.Ator
	}
	return nil
}

// distBorda: distância do centro de a até a borda do corpo de b.
func distBorda(a, b *Ator) float64 {
	return math.Max(0, dist(a.X, a.Z, b.X, b.Z)-b.Raio)
}

// ---------- dano e cura ----------

func (m *Mundo) rolarDano(atk *Ator, alvo *Ator, poder, mult, bonus float64, magico bool, critExtra float64) (float64, bool) {
	red := jogo.Reducao(alvo.defesa(), atk.Nivel)
	v := (poder*mult + bonus) * (1 - red) * jogo.Variacao() * jogo.NivelMod(atk.Nivel, alvo.Nivel)
	chance := jogo.CriticoFisico
	if magico {
		chance = jogo.CriticoMagico
	}
	crit := jogo.Sorte() < chance+critExtra
	if crit {
		v *= jogo.MultCritico
	}
	return math.Max(1, math.Round(v)), crit
}

func (m *Mundo) critJogador(j *Jogador, magico bool) float64 {
	c := j.critExtra
	if magico && m.temPassiva(j, "mente_clara") {
		c += 0.05
	}
	return c
}

// causarDano aplica dano já calculado (escudos, redução, morte, ameaça).
func (m *Mundo) causarDano(fonte *Ator, alvo *Ator, v float64, crit bool, skill string) {
	if alvo.Morto {
		return
	}
	agora := m.agora
	if alvo.ID < 0 {
		if mob := m.mobs[alvo.ID]; mob != nil && mob.voltando {
			return // mob voltando para casa não leva dano
		}
	}
	if e := alvo.efeito("reducao_dano"); e != nil {
		v = math.Round(v * (1 - e.Valor))
	}
	if e := alvo.efeito("escudo_sagrado"); e != nil {
		abs := math.Min(v, e.Valor)
		e.Valor -= abs
		v -= abs
		if e.Valor <= 0 {
			alvo.tirarEfeito("escudo_sagrado")
		}
		if abs > 0 {
			m.evento(alvo.X, alvo.Z, map[string]any{"t": "absorve", "para": alvo.ID, "v": int(abs)})
		}
	}
	if alvo.tem("escudo_mana") && v > 0 {
		metade := v / 2
		custo := math.Min(alvo.MP, metade/2)
		abs := custo * 2
		alvo.MP -= custo
		v -= abs
		if abs > 0 {
			m.evento(alvo.X, alvo.Z, map[string]any{"t": "absorve", "para": alvo.ID, "v": int(abs)})
		}
	}
	v = math.Max(0, math.Round(v))
	alvo.HP -= v
	m.evento(alvo.X, alvo.Z, map[string]any{"t": "dano", "de": fonte.ID, "para": alvo.ID, "v": int(v), "crit": crit, "skill": skill})

	if fonte.ID > 0 {
		if j := m.jogadores[fonte.ID]; j != nil {
			j.ultimoCombate = agora
		}
	}
	if alvo.ID > 0 {
		if j := m.jogadores[alvo.ID]; j != nil {
			j.ultimoCombate = agora
		}
	}
	if alvo.ID < 0 {
		mob := m.mobs[alvo.ID]
		if fonte.ID > 0 {
			mob.dano[fonte.ID] += v
			m.somarAmeaca(mob, fonte.ID, v)
		}
	}
	if alvo.HP <= 0 {
		alvo.HP = 0
		if alvo.ID < 0 {
			m.matarMob(m.mobs[alvo.ID])
		} else {
			m.matarJogador(m.jogadores[alvo.ID])
		}
	}
}

func (m *Mundo) curar(fonte *Jogador, alvo *Jogador, v float64, crit bool, skill string) {
	if alvo.Morto {
		return
	}
	v = math.Round(math.Min(v, alvo.HPMx-alvo.HP))
	alvo.HP += v
	m.evento(alvo.X, alvo.Z, map[string]any{"t": "cura", "de": fonte.ID, "para": alvo.ID, "v": int(v), "crit": crit, "skill": skill})
	if v <= 0 {
		return
	}
	// Ameaça de cura: 0,5 por ponto, dividida entre os mobs que lutam com o curado.
	var lutando []*Mob
	for _, mob := range m.mobs {
		if !mob.Morto && mob.ameaca[alvo.ID] > 0 {
			lutando = append(lutando, mob)
		}
	}
	for _, mob := range lutando {
		m.somarAmeaca(mob, fonte.ID, v*0.5/float64(len(lutando)))
	}
	if len(lutando) > 0 {
		fonte.ultimoCombate = m.agora
	}
}

func (m *Mundo) rolarCura(j *Jogador, alvo *Jogador, mult, bonus float64) (float64, bool) {
	v := (j.magia()*mult + bonus) * jogo.Variacao()
	chance := jogo.CriticoCura + j.critExtra
	if m.temPassiva(j, "fe_serena") {
		chance += 0.05
		if alvo.HP < alvo.HPMx*0.3 {
			v *= 1.15
		}
	}
	crit := jogo.Sorte() < chance
	if crit {
		v *= jogo.MultCritico
	}
	return v, crit
}

// ---------- ataque básico ----------

// Atacar liga (ou desliga, com alvo 0) o ataque automático.
func (m *Mundo) Atacar(id, alvo int64) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	j := m.jogadores[id]
	if j == nil || j.Morto {
		return "você não pode atacar agora"
	}
	if alvo == 0 {
		j.alvoAuto = 0
		return ""
	}
	if alvo > 0 {
		return "não é possível atacar jogadores aqui"
	}
	mob := m.mobs[alvo]
	if mob == nil || mob.Morto {
		return "alvo inválido"
	}
	j.alvoAuto = alvo
	return ""
}

func (m *Mundo) ataqueAutomatico(j *Jogador) {
	if j.alvoAuto == 0 || j.conj != nil || j.tem("atordoado") {
		return
	}
	mob := m.mobs[j.alvoAuto]
	if mob == nil || mob.Morto {
		j.alvoAuto = 0
		return
	}
	if m.agora.Before(j.proxAtaque) {
		return
	}
	base := jogo.AtaquesBasicos[j.Classe]
	alc := jogo.Classes[j.Classe].Alcance + jogo.ToleranciaAlc
	if distBorda(&j.Ator, &mob.Ator) > alc || !m.Mapa.visao(j.X, j.Z, mob.X, mob.Z) {
		return // fora de alcance: espera o jogador se aproximar
	}
	poder := j.ataque()
	if base.Magico {
		poder = j.magia()
	}
	j.Rot = math.Atan2(mob.X-j.X, mob.Z-j.Z)
	v, crit := m.rolarDano(&j.Ator, &mob.Ator, poder, base.Mult, 0, base.Magico, m.critJogador(j, base.Magico))
	j.proxAtaque = m.agora.Add(time.Duration(base.Intervalo * float64(time.Second)))
	m.causarDano(&j.Ator, &mob.Ator, v, crit, "")
	if j.Classe == "guerreiro" {
		j.MP = math.Min(j.MPMx, j.MP+jogo.MPGuerreiroPorHit)
	}
	if mob.Tipo.ID == "boneco" {
		m.boneco(mob)
	}
}

// ---------- morte ----------

func (m *Mundo) matarJogador(j *Jogador) {
	j.Morto = true
	j.MorreuEm = m.agora
	j.conj = nil
	j.alvoAuto = 0
	j.Efeitos = nil
	m.evento(j.X, j.Z, map[string]any{"t": "morte", "id": j.ID})
	for _, mob := range m.mobs {
		delete(mob.ameaca, j.ID)
	}
	if j.Nivel >= jogo.NivelSemPerdaXP {
		perda := int64(float64(jogo.XPProximo(j.Nivel)) * jogo.PerdaXPMorte)
		j.XP = max(0, j.XP-perda)
		m.msg(j, fmt.Sprintf("Você caiu e perdeu %d XP.", perda), "erro")
	} else {
		m.msg(j, "Você caiu! Abaixo do nível 5 não há perda de XP.", "erro")
	}
	for _, it := range j.Prog.Equip {
		if it != nil {
			it.Dur = max(0, it.Dur-jogo.DurabilidadePerdida)
		}
	}
	m.recalcular(j)
	j.HP = 0
	j.fichaSuja = true
}

// Renascer: no Altar de Aurora, com 50% de HP e MP.
func (m *Mundo) Renascer(id int64) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	j := m.jogadores[id]
	if j == nil || !j.Morto {
		return "você não está caído"
	}
	m.reviver(j, 0.5)
	j.X, j.Z = m.Mapa.Altar.X, m.Mapa.Altar.Z
	m.evento(j.X, j.Z, map[string]any{"t": "teleporte", "id": j.ID, "x": j.X, "z": j.Z})
	return ""
}

func (m *Mundo) reviver(j *Jogador, fracao float64) {
	j.Morto = false
	j.HP = math.Round(j.HPMx * fracao)
	j.MP = math.Round(j.MPMx * fracao)
	m.evento(j.X, j.Z, map[string]any{"t": "renasce", "id": j.ID})
}
