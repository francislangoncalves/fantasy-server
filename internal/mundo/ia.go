package mundo

import (
	"math"
	"time"

	"fantasy/servidor/internal/jogo"
)

// IA dos mobs: parado/vagando, perseguindo o jogador com mais ameaça,
// voltando para casa quando se afasta demais. Elites e chefe têm golpes
// especiais avisados no chão.

func (m *Mundo) somarAmeaca(mob *Mob, jogador int64, v float64) {
	if mob.Tipo.Categoria == "treino" || mob.voltando {
		return
	}
	novo := len(mob.ameaca) == 0
	mob.ameaca[jogador] += v
	if novo {
		m.chamarBando(mob, jogador)
	}
}

// chamarBando: lobos chamam os lobos a até 12 m quando entram em combate.
func (m *Mundo) chamarBando(mob *Mob, jogador int64) {
	if mob.Tipo.ID != "lobo" && mob.Tipo.ID != "alfa" {
		return
	}
	for _, o := range m.mobs {
		if o != mob && !o.Morto && !o.voltando && (o.Tipo.ID == "lobo" || o.Tipo.ID == "alfa") &&
			len(o.ameaca) == 0 && dist(o.X, o.Z, mob.X, mob.Z) <= 12 {
			o.ameaca[jogador] = 1
		}
	}
}

func (m *Mundo) jogadorValido(id int64) *Jogador {
	j := m.jogadores[id]
	if j == nil || j.Morto {
		return nil
	}
	return j
}

// escolherAlvo: maior ameaça; só troca se alguém passar de 110% do atual.
func (m *Mundo) escolherAlvo(mob *Mob) *Jogador {
	if e := mob.efeito("provocado"); e != nil {
		if j := m.jogadorValido(e.Fonte); j != nil {
			mob.alvo = j.ID
			return j
		}
	}
	for id := range mob.ameaca {
		if m.jogadorValido(id) == nil {
			delete(mob.ameaca, id)
		}
	}
	atual := m.jogadorValido(mob.alvo)
	if atual == nil || mob.ameaca[mob.alvo] == 0 {
		atual = nil
	}
	var melhor *Jogador
	maior := -1.0
	for id, v := range mob.ameaca {
		if v > maior {
			maior, melhor = v, m.jogadores[id]
		}
	}
	if melhor == nil {
		return nil
	}
	if atual != nil && melhor.ID != atual.ID && maior <= mob.ameaca[atual.ID]*1.1 {
		return atual
	}
	mob.alvo = melhor.ID
	return melhor
}

func (m *Mundo) passoMob(mob *Mob, dt float64) {
	agora := m.agora
	t := mob.Tipo
	if mob.Morto {
		if !mob.removido && !agora.Before(mob.renasceEm) {
			m.renascerMob(mob)
		}
		return
	}
	mob.limparEfeitos(agora)
	if t.Categoria == "treino" {
		return
	}
	if mob.voltando {
		if m.andarMob(mob, mob.SpawnX, mob.SpawnZ, t.Velocidade*1.5, dt, 0.3) {
			mob.voltando = false
			mob.HP = mob.HPMx
			mob.Efeitos = nil
		}
		return
	}
	if len(mob.ameaca) == 0 {
		if t.Agressivo {
			if j := m.jogadorPerto(mob, t.RaioAggro); j != nil {
				m.somarAmeaca(mob, j.ID, 1)
			}
		}
		if len(mob.ameaca) == 0 {
			m.vagar(mob, dt)
			return
		}
	}
	alvo := m.escolherAlvo(mob)
	if alvo == nil || dist(mob.X, mob.Z, mob.SpawnX, mob.SpawnZ) > jogo.DistanciaCorrente {
		m.mandarParaCasa(mob)
		return
	}
	if mob.tem("atordoado") {
		return
	}
	vel := t.Velocidade
	if e := mob.efeito("lento"); e != nil {
		vel *= 1 - e.Valor
	}
	// Corvo foge com 20% de HP e volta 5 s depois.
	if t.ID == "corvo" && !mob.fugiu && mob.HP < mob.HPMx*0.2 {
		mob.fugiu = true
		mob.fugaAte = agora.Add(5 * time.Second)
	}
	if agora.Before(mob.fugaAte) {
		ang := math.Atan2(mob.X-alvo.X, mob.Z-alvo.Z)
		m.andarMob(mob, mob.X+math.Sin(ang)*5, mob.Z+math.Cos(ang)*5, vel, dt, 0)
		return
	}
	m.especiais(mob, alvo)
	d := dist(mob.X, mob.Z, alvo.X, alvo.Z) - raioJogador
	alcance := t.Alcance
	if d > alcance || !m.Mapa.visao(mob.X, mob.Z, alvo.X, alvo.Z) {
		m.andarMob(mob, alvo.X, alvo.Z, vel, dt, alcance*0.8+raioJogador)
		return
	}
	mob.Rot = math.Atan2(alvo.X-mob.X, alvo.Z-mob.Z)
	if agora.Before(mob.proxAtaque) {
		return
	}
	mob.proxAtaque = agora.Add(seg(jogo.IntervaloAtaqueMob))
	mult := 1.0
	// Javali: investida de 120% a cada 10 s.
	if t.ID == "javali" && !agora.Before(mob.proxEspecial) {
		mult = 1.2
		mob.proxEspecial = agora.Add(10 * time.Second)
	}
	v, crit := m.rolarDano(&mob.Ator, &alvo.Ator, mob.Atq, mult, 0, false, 0)
	m.causarDano(&mob.Ator, &alvo.Ator, v, crit, "")
}

func (m *Mundo) jogadorPerto(mob *Mob, raio float64) *Jogador {
	var melhor *Jogador
	menor := raio
	for _, j := range m.jogadores {
		if j.Morto {
			continue
		}
		if d := dist(mob.X, mob.Z, j.X, j.Z); d <= menor && m.Mapa.visao(mob.X, mob.Z, j.X, j.Z) {
			menor, melhor = d, j
		}
	}
	return melhor
}

func (m *Mundo) mandarParaCasa(mob *Mob) {
	mob.voltando = true
	mob.ameaca = map[int64]float64{}
	mob.dano = map[int64]float64{}
	mob.alvo = 0
	mob.fugiu = false
	mob.fase = 0
	for _, j := range m.jogadores {
		if j.alvoAuto == mob.ID {
			j.alvoAuto = 0
		}
	}
}

// andarMob move em direção a (x, z) e devolve true se chegou (a "parar" m).
func (m *Mundo) andarMob(mob *Mob, x, z, vel, dt, parar float64) bool {
	d := dist(mob.X, mob.Z, x, z)
	if d <= parar+0.05 {
		return true
	}
	passo := math.Min(vel*dt, d-parar)
	ang := math.Atan2(x-mob.X, z-mob.Z)
	mob.Rot = ang
	nx, nz := mob.X+math.Sin(ang)*passo, mob.Z+math.Cos(ang)*passo
	r := math.Min(mob.Raio, 0.6)
	switch {
	case m.Mapa.livreR(nx, nz, r):
		mob.X, mob.Z = nx, nz
	case m.Mapa.livreR(nx, mob.Z, r):
		mob.X = nx
	case m.Mapa.livreR(mob.X, nz, r):
		mob.Z = nz
	default:
		if mob.voltando { // preso voltando para casa: teleporta
			mob.X, mob.Z = x, z
			return true
		}
	}
	return false
}

func (m *Mundo) vagar(mob *Mob, dt float64) {
	if mob.Tipo.Velocidade == 0 || mob.Tipo.Categoria == "chefe" {
		return
	}
	agora := m.agora
	if !agora.Before(mob.proxVagar) {
		mob.proxVagar = agora.Add(seg(jogo.Entre(4, 9)))
		ang := jogo.Entre(0, 2*math.Pi)
		raio := jogo.Entre(0, 4)
		mob.destX, mob.destZ = mob.SpawnX+math.Sin(ang)*raio, mob.SpawnZ+math.Cos(ang)*raio
	}
	if mob.destX != 0 || mob.destZ != 0 {
		m.andarMob(mob, mob.destX, mob.destZ, mob.Tipo.Velocidade*0.4, dt, 0.1)
	}
}

func (m *Mundo) renascerMob(mob *Mob) {
	mob.Morto = false
	mob.X, mob.Z = mob.SpawnX, mob.SpawnZ
	mob.HP = mob.HPMx
	mob.Efeitos = nil
	mob.ameaca = map[int64]float64{}
	mob.dano = map[int64]float64{}
	mob.alvo = 0
	mob.fugiu = false
	mob.fase = 0
	mob.voltando = false
}

// ---------- golpes especiais (avisados no chão) ----------

func (m *Mundo) especiais(mob *Mob, alvo *Jogador) {
	agora := m.agora
	switch mob.Tipo.ID {
	case "golem":
		// Pisada em área de 4 m a cada 12 s, com aviso 1,5 s antes.
		if mob.proxEspecial.IsZero() {
			mob.proxEspecial = agora.Add(6 * time.Second)
		}
		if !agora.Before(mob.proxEspecial) {
			mob.proxEspecial = agora.Add(12 * time.Second)
			m.novoAviso(&aviso{mob: mob.ID, forma: "circulo", x: mob.X, z: mob.Z, raio: 4,
				quando: agora.Add(1500 * time.Millisecond), mult: 1.5})
		}
	case "rainha":
		fase := 1
		if mob.HP < mob.HPMx*0.66 {
			fase = 2
		}
		if mob.HP < mob.HPMx*0.33 {
			fase = 3
		}
		if fase != mob.fase {
			mob.fase = fase
			mob.proxEspecial = agora.Add(3 * time.Second)
			if fase == 2 { // invoca 4 brotos
				for i := 0; i < 4; i++ {
					ang := float64(i) * math.Pi / 2
					x, z := mob.X+math.Sin(ang)*3, mob.Z+math.Cos(ang)*3
					if !m.Mapa.livreR(x, z, 0.4) {
						x, z = mob.X, mob.Z
					}
					b := m.criarMob(jogo.Mobs["broto_invocado"], x, z)
					b.ameaca[alvo.ID] = 1
				}
			}
		}
		if agora.Before(mob.proxEspecial) {
			return
		}
		switch fase {
		case 1, 2: // espinhos em linha na direção do alvo
			mob.proxEspecial = agora.Add(8 * time.Second)
			ang := math.Atan2(alvo.X-mob.X, alvo.Z-mob.Z)
			m.novoAviso(&aviso{mob: mob.ID, forma: "linha", x: mob.X, z: mob.Z,
				x2: mob.X + math.Sin(ang)*12, z2: mob.Z + math.Cos(ang)*12, largura: 3,
				quando: agora.Add(1 * time.Second), mult: 1.3})
		case 3: // enraíza quem estiver a 6 m
			mob.proxEspecial = agora.Add(10 * time.Second)
			m.novoAviso(&aviso{mob: mob.ID, forma: "circulo", x: mob.X, z: mob.Z, raio: 6,
				quando: agora.Add(1 * time.Second), mult: 0.8, enraizar: 2})
		}
	}
}

func (m *Mundo) novoAviso(a *aviso) {
	m.avisos = append(m.avisos, a)
	m.evento(a.x, a.z, map[string]any{"t": "aviso", "forma": a.forma, "x": arred(a.x), "z": arred(a.z),
		"raio": a.raio, "x2": arred(a.x2), "z2": arred(a.z2), "largura": a.largura,
		"dur": a.quando.Sub(m.agora).Seconds()})
}

func (m *Mundo) passoAvisos() {
	n := m.avisos[:0]
	for _, a := range m.avisos {
		if m.agora.Before(a.quando) {
			n = append(n, a)
			continue
		}
		mob := m.mobs[a.mob]
		if mob == nil || mob.Morto || mob.voltando {
			continue
		}
		for _, j := range m.jogadores {
			if j.Morto || !dentroAviso(a, j.X, j.Z) {
				continue
			}
			v, crit := m.rolarDano(&mob.Ator, &j.Ator, mob.Atq, a.mult, 0, false, 0)
			m.causarDano(&mob.Ator, &j.Ator, v, crit, "especial")
			if a.enraizar > 0 && !j.Morto {
				j.aplicarEfeito(Efeito{Tipo: "enraizado", Fim: m.agora.Add(seg(a.enraizar)), Fonte: mob.ID})
			}
		}
	}
	m.avisos = n
}

func dentroAviso(a *aviso, x, z float64) bool {
	if a.forma == "circulo" {
		return dist(a.x, a.z, x, z) <= a.raio+raioJogador
	}
	// linha: distância do ponto ao segmento
	dx, dz := a.x2-a.x, a.z2-a.z
	l2 := dx*dx + dz*dz
	t := math.Max(0, math.Min(1, ((x-a.x)*dx+(z-a.z)*dz)/l2))
	px, pz := a.x+t*dx, a.z+t*dz
	return dist(px, pz, x, z) <= a.largura/2+raioJogador
}

// ---------- morte do mob: XP, moedas, drops e missões ----------

func (m *Mundo) matarMob(mob *Mob) {
	agora := m.agora
	t := mob.Tipo
	mob.Morto = true
	mob.MorreuEm = agora
	cat := jogo.Categorias[t.Categoria]
	respawn := seg(cat.Renasce)
	if t.Categoria == "normal" && len(m.jogadores) > 6 {
		respawn = max(10*time.Second, respawn*6/time.Duration(len(m.jogadores)))
	}
	mob.renasceEm = agora.Add(respawn)
	mob.removido = t.Temporario
	m.evento(mob.X, mob.Z, map[string]any{"t": "morte", "id": mob.ID})
	for _, j := range m.jogadores {
		if j.alvoAuto == mob.ID {
			j.alvoAuto = 0
		}
	}
	// Gosma vira duas gotinhas.
	if t.ID == "gosma" {
		for _, s := range []float64{-1, 1} {
			g := m.criarMob(jogo.Mobs["gotinha"], mob.X+s*0.8, mob.Z)
			if !m.Mapa.livreR(g.X, g.Z, 0.3) {
				g.X, g.Z = mob.X, mob.Z
			}
			for id := range mob.ameaca {
				g.ameaca[id] = 1
			}
		}
	}
	if t.Categoria == "treino" {
		return
	}

	// Dano por "equipe" (grupo, ou o jogador sozinho).
	total := 0.0
	porEquipe := map[*Jogador]float64{} // chave = líder da equipe
	for id, v := range mob.dano {
		j := m.jogadores[id]
		if j == nil {
			continue
		}
		total += v
		porEquipe[m.lider(j)] += v
	}
	if total <= 0 {
		return
	}
	var vencedor *Jogador
	maior := 0.0
	for l, v := range porEquipe {
		if v > maior {
			maior, vencedor = v, l
		}
	}
	// Missões: toda equipe com 20% do dano ganha a kill.
	for l, v := range porEquipe {
		if v/total >= 0.2 {
			for _, j := range m.membrosPerto(l, mob.X, mob.Z) {
				m.progressoKill(j, mob)
			}
		}
	}
	membros := m.membrosPerto(vencedor, mob.X, mob.Z)
	if len(membros) == 0 {
		return
	}
	m.darXP(membros, mob)
	// Moedas divididas.
	if moedas := jogo.MoedasMob(t); moedas > 0 {
		parte := max(1, moedas/int64(len(membros)))
		for _, j := range membros {
			j.Ouro += parte
			m.msg(j, "+"+itoa(parte)+" moedas", "ouro")
			j.fichaSuja = true
		}
	}
	m.rolarDrops(mob, membros)
}

func (m *Mundo) darXP(membros []*Jogador, mob *Mob) {
	n := len(membros)
	somaNiveis := 0
	for _, j := range membros {
		somaNiveis += j.Nivel
	}
	bonusGrupo := 1 + 0.1*float64(n-1)
	for _, j := range membros {
		parte := float64(mob.XPBase) * bonusGrupo * float64(j.Nivel) / float64(somaNiveis)
		xp := int64(math.Round(parte * jogo.ModXP(mob.Nivel, j.Nivel)))
		m.ganharXP(j, max(1, xp))
	}
}

func (m *Mundo) rolarDrops(mob *Mob, membros []*Jogador) {
	t := mob.Tipo
	sortear := func() *Jogador { return membros[int(jogo.Sorte()*float64(len(membros)))] }
	for _, d := range t.Drops {
		if d.Missao > 0 {
			// Quem tem a missão ativa rola a chance maior, cada um a sua.
			for _, j := range membros {
				if _, ativa := j.Prog.Missoes[d.Missao]; ativa && jogo.Sorte() < d.ChanceM {
					m.darItem(j, jogo.NovoItem(d.Item, 1))
				}
			}
			if d.Chance > 0 && jogo.Sorte() < d.Chance {
				m.darItem(sortear(), jogo.NovoItem(d.Item, 1))
			}
			continue
		}
		if jogo.Bases[d.Item].Tipo == "missao" {
			for _, j := range membros { // ex.: Coroa de Espinhos, para todos
				if jogo.Sorte() < d.Chance {
					m.darItem(j, jogo.NovoItem(d.Item, 1))
				}
			}
			continue
		}
		if jogo.Sorte() < d.Chance {
			m.darItem(sortear(), jogo.NovoItem(d.Item, 1))
		}
	}
	chances := jogo.ChanceEquip[t.Categoria]
	for rar := jogo.Epico; rar >= jogo.Comum; rar-- {
		if jogo.Sorte() < chances[rar] {
			j := sortear()
			it := jogo.EquipAleatorio(mob.Nivel, rar, j.Classe)
			m.darItem(j, it)
			if rar >= jogo.Raro {
				m.Anotar("drop_raro", j.ID, map[string]any{"item": it.Base, "raridade": rar, "nivel": it.Nivel, "mob": t.ID})
			}
		}
	}
}

func itoa(v int64) string {
	if v == 0 {
		return "0"
	}
	neg := v < 0
	if neg {
		v = -v
	}
	var b [20]byte
	i := len(b)
	for v > 0 {
		i--
		b[i] = byte('0' + v%10)
		v /= 10
	}
	if neg {
		i--
		b[i] = '-'
	}
	return string(b[i:])
}
