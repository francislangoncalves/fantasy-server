package mundo

import (
	"math"
	"sort"
	"time"

	"fantasy/servidor/internal/jogo"
)

func seg(s float64) time.Duration { return time.Duration(s * float64(time.Second)) }

// UsarSkill: o jogador pede para usar uma skill. Tudo é conferido aqui.
func (m *Mundo) UsarSkill(id int64, skillID string, alvo int64) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.agora = m.Relogio()
	j := m.jogadores[id]
	if j == nil {
		return "personagem fora do jogo"
	}
	s := jogo.Skills[skillID]
	if s == nil || s.Classe != j.Classe {
		return "skill desconhecida"
	}
	if s.Passiva {
		return "esta skill é passiva"
	}
	rank := j.Prog.Skills[s.ID]
	if rank == 0 {
		return "você ainda não aprendeu esta skill"
	}
	if j.Morto {
		return "você está caído"
	}
	if j.tem("atordoado") {
		return "você está atordoado"
	}
	if j.conj != nil {
		return "você já está conjurando"
	}
	if m.agora.Before(j.gcd) {
		return "aguarde"
	}
	if fim, ok := j.recargas[s.ID]; ok && m.agora.Before(fim) {
		return "skill em recarga"
	}
	if j.MP < custoMP(s, rank) {
		return "mana insuficiente"
	}
	alvo, erro := m.validarAlvo(j, s, alvo)
	if erro != "" {
		return erro
	}
	j.gcd = m.agora.Add(seg(jogo.RecargaGlobal))
	if s.Conjuracao > 0 {
		if j.dx != 0 || j.dz != 0 {
			return "pare de andar para conjurar"
		}
		j.conj = &conjuracao{skill: s, alvo: alvo, inicio: m.agora, fim: m.agora.Add(seg(s.Conjuracao))}
		m.evento(j.X, j.Z, map[string]any{"t": "conj", "id": j.ID, "skill": s.ID, "dur": s.Conjuracao})
		return ""
	}
	return m.executarSkill(j, s, alvo)
}

func custoMP(s *jogo.Skill, rank int) float64 {
	return math.Round(float64(s.MP) * jogo.CustoRank(rank))
}

func (m *Mundo) cancelarConj(j *Jogador) {
	j.conj = nil
	m.evento(j.X, j.Z, map[string]any{"t": "cancela", "id": j.ID})
}

// validarAlvo confere alvo, alcance e linha de visão. Devolve o alvo final
// (skills de aliado sem alvo válido vão no próprio jogador).
func (m *Mundo) validarAlvo(j *Jogador, s *jogo.Skill, alvo int64) (int64, string) {
	switch s.Alvo {
	case "proprio", "ao_redor", "direcao":
		return j.ID, ""
	case "inimigo", "area_inimigo":
		mob := m.mobs[alvo]
		if alvo >= 0 || mob == nil || mob.Morto {
			return 0, "escolha um inimigo como alvo"
		}
		d := distBorda(&j.Ator, &mob.Ator)
		if d > s.Alcance+jogo.ToleranciaAlc {
			return 0, "alvo fora de alcance"
		}
		if s.AlcanceMin > 0 && d < s.AlcanceMin {
			return 0, "alvo perto demais"
		}
		if !m.Mapa.visao(j.X, j.Z, mob.X, mob.Z) {
			return 0, "sem linha de visão"
		}
		return alvo, ""
	case "aliado", "area_aliado":
		a := m.jogadores[alvo]
		if alvo <= 0 || a == nil || a.Morto {
			return j.ID, ""
		}
		if dist(j.X, j.Z, a.X, a.Z) > s.Alcance+jogo.ToleranciaAlc {
			return 0, "aliado fora de alcance"
		}
		if !m.Mapa.visao(j.X, j.Z, a.X, a.Z) {
			return 0, "sem linha de visão"
		}
		if s.ID == "escudo_sagrado" && a.tem("imune_escudo") {
			return 0, "este aliado ainda não pode receber outro escudo"
		}
		return alvo, ""
	case "aliado_morto":
		a := m.jogadores[alvo]
		if a == nil || !a.Morto || alvo == j.ID {
			return 0, "escolha um aliado caído"
		}
		if dist(j.X, j.Z, a.X, a.Z) > s.Alcance+jogo.ToleranciaAlc {
			return 0, "aliado fora de alcance"
		}
		return alvo, ""
	}
	return 0, "alvo inválido"
}

// executarSkill aplica o efeito (na hora, ou ao fim da conjuração).
func (m *Mundo) executarSkill(j *Jogador, s *jogo.Skill, alvo int64) string {
	if j.Morto {
		return "você está caído"
	}
	rank := j.Prog.Skills[s.ID]
	// Confere de novo: o alvo pode ter se movido ou morrido durante a conjuração.
	alvo, erro := m.validarAlvo(j, s, alvo)
	if erro != "" {
		return erro
	}
	custo := custoMP(s, rank)
	if j.MP < custo {
		return "mana insuficiente"
	}
	j.MP -= custo
	if s.Recarga > 0 {
		j.recargas[s.ID] = m.agora.Add(seg(s.Recarga))
	}
	fr := jogo.MultRank(rank)
	mult, bonus := s.Mult*fr, s.Bonus*fr
	agora := m.agora

	ex, ez := j.X, j.Z
	if a := m.ator(alvo); a != nil {
		ex, ez = a.X, a.Z
		if alvo != j.ID {
			j.Rot = math.Atan2(a.X-j.X, a.Z-j.Z)
		}
	}
	m.evento(j.X, j.Z, map[string]any{"t": "skill", "id": j.ID, "skill": s.ID, "alvo": alvo, "x": arred(ex), "z": arred(ez)})

	danoMob := func(mob *Mob, mlt, bns float64) {
		poder := j.ataque()
		if s.Magico {
			poder = j.magia()
		}
		v, crit := m.rolarDano(&j.Ator, &mob.Ator, poder, mlt, bns, s.Magico, m.critJogador(j, s.Magico))
		m.causarDano(&j.Ator, &mob.Ator, v, crit, s.ID)
		if mob.Tipo.ID == "boneco" {
			m.boneco(mob)
			m.progressoTreino(j)
		}
	}

	switch s.ID {
	case "golpe_firme", "seta_arcana", "luz_punitiva":
		danoMob(m.mobs[alvo], mult, bonus)

	case "lamina_gelo":
		mob := m.mobs[alvo]
		danoMob(mob, mult, bonus)
		if !mob.Morto {
			mob.aplicarEfeito(Efeito{Tipo: "lento", Fim: agora.Add(4 * time.Second), Valor: 0.4, Fonte: j.ID})
		}

	case "investida":
		mob := m.mobs[alvo]
		// Corre até ficar colado no alvo (para no primeiro obstáculo).
		ang := math.Atan2(mob.X-j.X, mob.Z-j.Z)
		total := dist(j.X, j.Z, mob.X, mob.Z) - mob.Raio - raioJogador - 0.3
		m.deslizar(j, ang, total)
		danoMob(mob, mult, bonus)
		if !mob.Morto && mob.Tipo.Categoria != "chefe" {
			mob.aplicarEfeito(Efeito{Tipo: "atordoado", Fim: agora.Add(1 * time.Second), Fonte: j.ID})
		}

	case "giro_lamina":
		for _, mob := range m.mobsPerto(j.X, j.Z, s.Raio, s.MaxAlvos) {
			danoMob(mob, mult, bonus)
		}

	case "brado_desafio":
		for _, mob := range m.mobsPerto(j.X, j.Z, s.Raio, s.MaxAlvos) {
			if mob.Tipo.Categoria == "treino" {
				continue
			}
			maior := 0.0
			for _, v := range mob.ameaca {
				maior = math.Max(maior, v)
			}
			mob.ameaca[j.ID] = math.Max(mob.ameaca[j.ID], maior*1.1+1)
			mob.alvo = j.ID
			mob.aplicarEfeito(Efeito{Tipo: "provocado", Fim: agora.Add(6 * time.Second), Fonte: j.ID})
		}
		j.aplicarEfeito(Efeito{Tipo: "defesa_pct", Fim: agora.Add(6 * time.Second), Valor: 0.2})
		j.ultimoCombate = agora

	case "muralha_ferro":
		j.aplicarEfeito(Efeito{Tipo: "reducao_dano", Fim: agora.Add(8 * time.Second), Valor: 0.4})

	case "explosao_solar":
		centro := m.mobs[alvo]
		for _, mob := range m.mobsPerto(centro.X, centro.Z, s.Raio, s.MaxAlvos) {
			danoMob(mob, mult, bonus)
		}

	case "passo_etereo":
		m.deslizar(j, j.Rot, s.Alcance)

	case "escudo_mana":
		j.aplicarEfeito(Efeito{Tipo: "escudo_mana", Fim: agora.Add(10 * time.Second)})

	case "prece_restauradora":
		a := m.jogadores[alvo]
		v, crit := m.rolarCura(j, a, mult, bonus)
		m.curar(j, a, v, crit, s.ID)

	case "bencao_aurora":
		a := m.jogadores[alvo]
		a.aplicarEfeito(Efeito{Tipo: "bencao", Fim: agora.Add(10 * time.Minute), Fonte: j.ID})

	case "circulo_renovacao":
		a := m.jogadores[alvo]
		m.areas = append(m.areas, &area{fonte: j.ID, x: a.X, z: a.Z, raio: s.Raio, valor: mult, bonus: bonus,
			proxTick: agora, fim: agora.Add(10 * time.Second), maxAlvos: s.MaxAlvos})
		m.evento(a.X, a.Z, map[string]any{"t": "area", "skill": s.ID, "x": arred(a.X), "z": arred(a.Z), "raio": s.Raio, "dur": 10})

	case "escudo_sagrado":
		a := m.jogadores[alvo]
		v := j.magia()*mult + bonus
		a.aplicarEfeito(Efeito{Tipo: "escudo_sagrado", Fim: agora.Add(8 * time.Second), Valor: math.Round(v), Fonte: j.ID})
		a.aplicarEfeito(Efeito{Tipo: "imune_escudo", Fim: agora.Add(15 * time.Second)})

	case "graca_final":
		a := m.jogadores[alvo]
		m.reviver(a, 0.3)
		m.msg(a, j.Nome+" trouxe você de volta!", "sistema")
	}
	return ""
}

// deslizar move o jogador em linha reta até "total" metros, parando antes
// do primeiro obstáculo (Investida e Passo Etéreo).
func (m *Mundo) deslizar(j *Jogador, ang, total float64) {
	sx, sz := math.Sin(ang), math.Cos(ang)
	for d := 0.25; d <= total; d += 0.25 {
		nx, nz := j.X+sx*0.25, j.Z+sz*0.25
		if !m.Mapa.livre(nx, nz) {
			break
		}
		j.X, j.Z = nx, nz
	}
	m.evento(j.X, j.Z, map[string]any{"t": "teleporte", "id": j.ID, "x": arred(j.X), "z": arred(j.Z)})
}

// mobsPerto: até max mobs vivos a até raio metros, do mais perto ao mais longe.
func (m *Mundo) mobsPerto(x, z, raio float64, maxN int) []*Mob {
	var l []*Mob
	for _, mob := range m.mobs {
		if !mob.Morto && !mob.voltando && dist(x, z, mob.X, mob.Z)-mob.Raio <= raio {
			l = append(l, mob)
		}
	}
	sort.Slice(l, func(a, b int) bool {
		return dist(x, z, l[a].X, l[a].Z) < dist(x, z, l[b].X, l[b].Z)
	})
	if maxN > 0 && len(l) > maxN {
		l = l[:maxN]
	}
	return l
}

func (m *Mundo) passoAreas() {
	agora := m.agora
	n := m.areas[:0]
	for _, a := range m.areas {
		if !agora.Before(a.fim) {
			continue
		}
		n = append(n, a)
		if agora.Before(a.proxTick) {
			continue
		}
		a.proxTick = agora.Add(2 * time.Second)
		fonte := m.jogadores[a.fonte]
		if fonte == nil {
			continue
		}
		var alvos []*Jogador
		for _, j := range m.jogadores {
			if !j.Morto && dist(a.x, a.z, j.X, j.Z) <= a.raio {
				alvos = append(alvos, j)
			}
		}
		sort.Slice(alvos, func(x, y int) bool { return alvos[x].HP/alvos[x].HPMx < alvos[y].HP/alvos[y].HPMx })
		if len(alvos) > a.maxAlvos {
			alvos = alvos[:a.maxAlvos]
		}
		for _, alvo := range alvos {
			v, crit := m.rolarCura(fonte, alvo, a.valor, a.bonus)
			m.curar(fonte, alvo, v, crit, "circulo_renovacao")
		}
	}
	m.areas = n
}

// MelhorarSkill gasta 1 ponto de skill.
func (m *Mundo) MelhorarSkill(id int64, skillID string) string {
	m.mu.Lock()
	defer m.mu.Unlock()
	j := m.jogadores[id]
	if j == nil {
		return "personagem fora do jogo"
	}
	s := jogo.Skills[skillID]
	if s == nil || s.Classe != j.Classe {
		return "skill desconhecida"
	}
	if s.Passiva {
		return "skills passivas não têm graus"
	}
	r := j.Prog.Skills[s.ID]
	if r == 0 {
		return "você ainda não aprendeu esta skill"
	}
	if r >= jogo.RankMaximo {
		return "esta skill já está no grau máximo"
	}
	if j.Prog.Pontos <= 0 {
		return "você não tem pontos de skill"
	}
	j.Prog.Pontos--
	j.Prog.Skills[s.ID] = r + 1
	j.fichaSuja = true
	return ""
}

// boneco de treino nunca morre: volta ao HP cheio quando fica baixo.
func (m *Mundo) boneco(mob *Mob) {
	if mob.HP < mob.HPMx*0.5 {
		mob.HP = mob.HPMx
	}
	mob.ameaca = map[int64]float64{}
	mob.dano = map[int64]float64{}
}
