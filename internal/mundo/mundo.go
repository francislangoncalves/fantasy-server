// Pacote mundo é o coração do servidor autoritativo: guarda onde cada
// jogador e cada mob está, roda o combate e move todos 20 vezes por segundo.
//
// O cliente NUNCA diz "estou na posição X" nem "causei 500 de dano". Ele só
// diz o que QUER fazer ("andar para a frente", "usar Seta Arcana no mob 12").
// O servidor confere custo, recarga, alcance e linha de visão, calcula tudo
// com as fórmulas do pacote jogo e conta o resultado a todos.
package mundo

import (
	"context"
	"encoding/json"
	"errors"
	"math"
	"sync"
	"time"

	"fantasy/servidor/internal/jogo"
)

const (
	TicksPorSegundo = 20
	Velocidade      = 5.0 // metros por segundo
	// Se o cliente parar de mandar intenções por este tempo, o personagem
	// para (evita "andar sozinho" quando a conexão engasga).
	expiracaoIntencao = 1500 * time.Millisecond
	ticksPorEstado    = 2 // "estado" vai 10 vezes por segundo
	tempoCorpo        = 2 * time.Second
)

var ErrJaNoMundo = errors.New("este personagem já está no jogo")

// Efeito temporário em um jogador ou mob (lentidão, escudo, bênção...).
type Efeito struct {
	Tipo  string
	Fim   time.Time
	Valor float64
	Fonte int64
}

// Ator é o que jogadores e mobs têm em comum no combate.
type Ator struct {
	ID       int64
	Nome     string
	Nivel    int
	X, Z     float64
	Rot      float64
	HP, HPMx float64
	MP, MPMx float64
	Atq, Mag float64
	Def      float64
	Raio     float64
	Morto    bool
	MorreuEm time.Time
	Efeitos  []Efeito
}

func (a *Ator) efeito(tipo string) *Efeito {
	for i := range a.Efeitos {
		if a.Efeitos[i].Tipo == tipo {
			return &a.Efeitos[i]
		}
	}
	return nil
}

func (a *Ator) tem(tipo string) bool { return a.efeito(tipo) != nil }

func (a *Ator) aplicarEfeito(e Efeito) {
	if atual := a.efeito(e.Tipo); atual != nil {
		*atual = e
		return
	}
	a.Efeitos = append(a.Efeitos, e)
}

func (a *Ator) tirarEfeito(tipo string) {
	for i := range a.Efeitos {
		if a.Efeitos[i].Tipo == tipo {
			a.Efeitos = append(a.Efeitos[:i], a.Efeitos[i+1:]...)
			return
		}
	}
}

func (a *Ator) limparEfeitos(agora time.Time) {
	n := a.Efeitos[:0]
	for _, e := range a.Efeitos {
		if agora.Before(e.Fim) {
			n = append(n, e)
		}
	}
	a.Efeitos = n
}

type conjuracao struct {
	skill  *jogo.Skill
	alvo   int64
	inicio time.Time
	fim    time.Time
}

type Jogador struct {
	Ator
	Classe string
	XP     int64
	Ouro   int64
	Prog   jogo.Progresso

	dx, dz      float64
	ultimoInput time.Time
	enviar      func([]byte) bool

	alvoAuto      int64
	proxAtaque    time.Time
	recargas      map[string]time.Time
	gcd           time.Time
	conj          *conjuracao
	ultimoCombate time.Time
	proxRegenMP   time.Time
	proxRegenHP   time.Time
	pocaoPronta   time.Time
	grupo         *Grupo
	conviteDe     int64

	critExtra float64 // dos bônus de equipamento (pontos percentuais)
	fichaSuja bool
}

type Mob struct {
	Ator
	Tipo           *jogo.TipoMob
	SpawnX, SpawnZ float64
	XPBase         int64
	voltando       bool
	alvo           int64
	ameaca         map[int64]float64
	dano           map[int64]float64
	proxAtaque     time.Time
	proxEspecial   time.Time
	renasceEm      time.Time
	fugiu          bool
	fugaAte        time.Time
	fase           int
	proxVagar      time.Time
	destX, destZ   float64
	removido       bool
}

// Aviso: golpe de elite/chefe marcado no chão antes de acontecer.
type aviso struct {
	mob      int64
	forma    string // circulo | linha
	x, z     float64
	x2, z2   float64
	raio     float64
	largura  float64
	quando   time.Time
	mult     float64
	enraizar float64
}

// area: Círculo de Renovação (cura periódica no chão).
type area struct {
	fonte    int64
	x, z     float64
	raio     float64
	valor    float64
	bonus    float64
	proxTick time.Time
	fim      time.Time
	maxAlvos int
}

// Evento de combate (vai a quem está a até 60 m de x,z).
type Evento struct {
	x, z  float64
	dados map[string]any
}

type Mundo struct {
	Mapa      *Mapa
	mu        sync.Mutex
	jogadores map[int64]*Jogador
	mobs      map[int64]*Mob
	proxMob   int64
	avisos    []*aviso
	areas     []*area
	eventos   []Evento
	tick      uint64
	agora     time.Time
	// Relogio pode ser trocado nos testes.
	Relogio func() time.Time
	// Anotar grava eventos importantes na auditoria (drop raro, nível...).
	Anotar func(evento string, personagem int64, detalhes map[string]any)
}

func Novo(m *Mapa) *Mundo {
	mu := &Mundo{Mapa: m, jogadores: make(map[int64]*Jogador), mobs: make(map[int64]*Mob),
		Relogio: time.Now, Anotar: func(string, int64, map[string]any) {}}
	mu.agora = mu.Relogio()
	for _, s := range m.Spawns {
		mu.criarMob(jogo.Mobs[s.Tipo], s.X, s.Z)
	}
	return mu
}

func (m *Mundo) criarMob(t *jogo.TipoMob, x, z float64) *Mob {
	m.proxMob--
	hp, atq, def, xp := t.Atributos()
	mob := &Mob{Ator: Ator{ID: m.proxMob, Nome: t.Nome, Nivel: t.Nivel, X: x, Z: z, HP: hp, HPMx: hp,
		Atq: atq, Def: def, Raio: t.Raio}, Tipo: t, SpawnX: x, SpawnZ: z, XPBase: xp,
		ameaca: map[int64]float64{}, dano: map[int64]float64{}}
	m.mobs[mob.ID] = mob
	return mob
}

// Ficha é o que o servidor salva no banco.
type Ficha struct {
	ID        int64
	Nivel     int
	XP        int64
	HP, HPMax int
	MP, MPMax int
	Ouro      int64
	X, Z      float64
	// Progresso já em JSON (cópia feita sob a trava do mundo).
	Progresso []byte
}

// DadosEntrada: o personagem como veio do banco.
type DadosEntrada struct {
	ID        int64
	Nome      string
	Classe    string
	Nivel     int
	XP        int64
	HP, MP    int
	Ouro      int64
	X, Z      float64
	Progresso jogo.Progresso
}

// Entrar coloca um personagem no mundo. enviar é usado para mandar a ele
// as atualizações; se devolver false, a conexão está lenta/caída.
func (m *Mundo) Entrar(d DadosEntrada, enviar func([]byte) bool) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if _, existe := m.jogadores[d.ID]; existe {
		return ErrJaNoMundo
	}
	if !m.Mapa.livre(d.X, d.Z) {
		d.X, d.Z = 0, 0 // posição salva inválida: volta para o centro
	}
	d.Progresso.Normalizar()
	j := &Jogador{Ator: Ator{ID: d.ID, Nome: d.Nome, Nivel: max(1, d.Nivel), X: d.X, Z: d.Z, Raio: raioJogador},
		Classe: d.Classe, XP: d.XP, Ouro: d.Ouro, Prog: d.Progresso, enviar: enviar,
		recargas: map[string]time.Time{}}
	m.liberarSkills(j)
	m.recalcular(j)
	j.HP = math.Min(float64(d.HP), j.HPMx)
	j.MP = math.Min(float64(d.MP), j.MPMx)
	if j.HP <= 0 {
		j.HP = j.HPMx * 0.5 // saiu morto: volta vivo no lugar seguro
		j.X, j.Z = m.Mapa.Altar.X, m.Mapa.Altar.Z
	}
	m.jogadores[d.ID] = j
	j.fichaSuja = true // vai no próximo tick, depois da resposta de "escolher"
	return nil
}

// Sair tira o personagem do mundo e devolve a ficha para salvar.
func (m *Mundo) Sair(id int64) (Ficha, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()
	j, ok := m.jogadores[id]
	if !ok {
		return Ficha{}, false
	}
	m.sairDoGrupo(j)
	for _, mob := range m.mobs {
		delete(mob.ameaca, id)
	}
	delete(m.jogadores, id)
	return m.ficha(j), true
}

// Fichas devolve a ficha de todos (para o salvamento periódico).
func (m *Mundo) Fichas() []Ficha {
	m.mu.Lock()
	defer m.mu.Unlock()
	l := make([]Ficha, 0, len(m.jogadores))
	for _, j := range m.jogadores {
		l = append(l, m.ficha(j))
	}
	return l
}

func (m *Mundo) ficha(j *Jogador) Ficha {
	hp := int(math.Ceil(j.HP))
	if j.Morto {
		hp = 0
	}
	p, _ := json.Marshal(j.Prog)
	return Ficha{ID: j.ID, Nivel: j.Nivel, XP: j.XP, HP: hp, HPMax: int(j.HPMx), MP: int(j.MP), MPMax: int(j.MPMx),
		Ouro: j.Ouro, X: j.X, Z: j.Z, Progresso: p}
}

// DefinirIntencao registra para onde o jogador QUER andar.
// Devolve false se os números forem absurdos (sinal de cliente adulterado).
func (m *Mundo) DefinirIntencao(id int64, dx, dz float64) bool {
	if math.IsNaN(dx) || math.IsNaN(dz) || math.IsInf(dx, 0) || math.IsInf(dz, 0) {
		return false
	}
	tam := math.Hypot(dx, dz)
	if tam > 1.0001 {
		if tam > 1.5 {
			return false // ninguém aperta "mais que tudo" para frente
		}
		dx, dz = dx/tam, dz/tam
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if j, ok := m.jogadores[id]; ok {
		j.dx, j.dz = dx, dz
		j.ultimoInput = m.Relogio()
		if (dx != 0 || dz != 0) && j.conj != nil {
			m.cancelarConj(j)
		}
	}
	return true
}

// Rodar é o "relógio" do mundo. Fica rodando até o servidor desligar.
func (m *Mundo) Rodar(ctx context.Context) {
	t := time.NewTicker(time.Second / TicksPorSegundo)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
			m.Passo(1.0 / TicksPorSegundo)
		}
	}
}

// Passo avança o mundo um tick (público para os testes).
func (m *Mundo) Passo(dt float64) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.tick++
	m.agora = m.Relogio()
	agora := m.agora

	for _, j := range m.jogadores {
		m.passoJogador(j, dt)
	}
	for _, mob := range m.mobs {
		m.passoMob(mob, dt)
	}
	m.passoAvisos()
	m.passoAreas()
	for id, mob := range m.mobs {
		if mob.removido && agora.Sub(mob.MorreuEm) > tempoCorpo {
			delete(m.mobs, id)
		}
	}
	for _, j := range m.jogadores {
		if j.fichaSuja {
			j.fichaSuja = false
			m.enviarFicha(j)
		}
	}
	if m.tick%ticksPorEstado == 0 {
		m.enviarEstados()
	}
}

func (m *Mundo) passoJogador(j *Jogador, dt float64) {
	agora := m.agora
	j.limparEfeitos(agora)
	if j.Morto {
		return
	}
	if agora.Sub(j.ultimoInput) > expiracaoIntencao {
		j.dx, j.dz = 0, 0
	}
	parado := j.tem("atordoado") || j.tem("enraizado")
	if (j.dx != 0 || j.dz != 0) && !parado {
		vel := Velocidade
		nx := j.X + j.dx*vel*dt
		nz := j.Z + j.dz*vel*dt
		switch {
		case m.Mapa.livre(nx, nz):
			j.X, j.Z = nx, nz
		case m.Mapa.livre(nx, j.Z):
			j.X = nx
		case m.Mapa.livre(j.X, nz):
			j.Z = nz
		}
		j.Rot = math.Atan2(j.dx, j.dz)
	}
	// Conjuração terminou?
	if j.conj != nil && !agora.Before(j.conj.fim) {
		c := j.conj
		j.conj = nil
		if erro := m.executarSkill(j, c.skill, c.alvo); erro != "" {
			m.msg(j, erro, "erro")
			m.evento(j.X, j.Z, map[string]any{"t": "cancela", "id": j.ID})
		}
	}
	m.ataqueAutomatico(j)
	m.regenerar(j, dt)
}

func (m *Mundo) emCombate(j *Jogador) bool {
	return m.agora.Sub(j.ultimoCombate) < time.Duration(jogo.SegundosForaCombat*float64(time.Second))
}

func (m *Mundo) regenerar(j *Jogador, dt float64) {
	agora := m.agora
	fatorMP := 1.0
	if m.temPassiva(j, "mente_clara") {
		fatorMP = 1.15
	}
	if !m.emCombate(j) {
		j.HP = math.Min(j.HPMx, j.HP+j.HPMx*jogo.RegenForaCombate*dt)
		j.MP = math.Min(j.MPMx, j.MP+j.MPMx*jogo.RegenForaCombate*fatorMP*dt)
		return
	}
	if !agora.Before(j.proxRegenMP) {
		j.proxRegenMP = agora.Add(3 * time.Second)
		j.MP = math.Min(j.MPMx, j.MP+j.MPMx*jogo.RegenMPEmCombate*fatorMP)
	}
	if m.temPassiva(j, "couraca_viva") && !agora.Before(j.proxRegenHP) {
		j.proxRegenHP = agora.Add(5 * time.Second)
		j.HP = math.Min(j.HPMx, j.HP+j.HPMx*0.01)
	}
}

// ---------- envio ----------

func (m *Mundo) evento(x, z float64, dados map[string]any) {
	m.eventos = append(m.eventos, Evento{x: x, z: z, dados: dados})
}

func (m *Mundo) enviarJSON(j *Jogador, v any) {
	b, _ := json.Marshal(v)
	j.enviar(append(b, '\n'))
}

func (m *Mundo) msg(j *Jogador, texto, cor string) {
	m.enviarJSON(j, map[string]any{"tipo": "msg", "texto": texto, "cor": cor})
}

type vistaJogador struct {
	ID     int64   `json:"id"`
	Nome   string  `json:"nome"`
	Classe string  `json:"classe"`
	Nivel  int     `json:"nivel"`
	X      float64 `json:"x"`
	Z      float64 `json:"z"`
	Rot    float64 `json:"r"`
	HP     int     `json:"hp"`
	HPMax  int     `json:"hp_max"`
	Morto  bool    `json:"morto"`
}

type vistaMob struct {
	ID    int64   `json:"id"`
	Tipo  string  `json:"t"`
	Nome  string  `json:"n"`
	Nivel int     `json:"nv"`
	Cat   string  `json:"cat"`
	X     float64 `json:"x"`
	Z     float64 `json:"z"`
	Rot   float64 `json:"r"`
	HP    int     `json:"hp"`
	HPMax int     `json:"hp_max"`
	Morto bool    `json:"morto"`
}

func perto(x1, z1, x2, z2 float64) bool {
	dx, dz := x1-x2, z1-z2
	return dx*dx+dz*dz <= jogo.DistanciaVisao*jogo.DistanciaVisao
}

func hpInt(v float64) int { return int(math.Ceil(v)) }

func (m *Mundo) enviarEstados() {
	agora := m.agora
	vj := make([]vistaJogador, 0, len(m.jogadores))
	for _, j := range m.jogadores {
		vj = append(vj, vistaJogador{j.ID, j.Nome, j.Classe, j.Nivel, arred(j.X), arred(j.Z), arred(j.Rot),
			hpInt(j.HP), int(j.HPMx), j.Morto})
	}
	vm := make([]vistaMob, 0, len(m.mobs))
	for _, mob := range m.mobs {
		if mob.Morto && agora.Sub(mob.MorreuEm) > tempoCorpo {
			continue // corpo some depois de 2 s
		}
		vm = append(vm, vistaMob{mob.ID, mob.Tipo.ID, mob.Nome, mob.Nivel, mob.Tipo.Categoria,
			arred(mob.X), arred(mob.Z), arred(mob.Rot), hpInt(mob.HP), int(mob.HPMx), mob.Morto})
	}
	for _, j := range m.jogadores {
		js := make([]vistaJogador, 0, 8)
		for _, v := range vj {
			if perto(j.X, j.Z, v.X, v.Z) {
				js = append(js, v)
			}
		}
		ms := make([]vistaMob, 0, 16)
		for _, v := range vm {
			if perto(j.X, j.Z, v.X, v.Z) {
				ms = append(ms, v)
			}
		}
		ev := make([]map[string]any, 0, 4)
		for _, e := range m.eventos {
			if perto(j.X, j.Z, e.x, e.z) {
				ev = append(ev, e.dados)
			}
		}
		m.enviarJSON(j, map[string]any{"tipo": "estado", "tick": m.tick, "jogadores": js, "mobs": ms,
			"ev": ev, "eu": m.vistaEu(j)})
	}
	m.eventos = m.eventos[:0]
}

func resta(fim, agora time.Time) float64 {
	return math.Round(fim.Sub(agora).Seconds()*10) / 10
}

func (m *Mundo) vistaEu(j *Jogador) map[string]any {
	agora := m.agora
	eu := map[string]any{"hp": hpInt(j.HP), "hp_max": int(j.HPMx), "mp": int(j.MP), "mp_max": int(j.MPMx),
		"nivel": j.Nivel, "xp": j.XP, "xp_prox": jogo.XPProximo(j.Nivel), "ouro": j.Ouro, "morto": j.Morto,
		"alvo": j.alvoAuto, "pontos": j.Prog.Pontos}
	if j.conj != nil {
		eu["conj"] = map[string]any{"skill": j.conj.skill.ID, "resta": resta(j.conj.fim, agora),
			"dur": j.conj.skill.Conjuracao}
	}
	rec := map[string]float64{}
	for s, fim := range j.recargas {
		if fim.After(agora) {
			rec[s] = resta(fim, agora)
		}
	}
	eu["rec"] = rec
	if j.gcd.After(agora) {
		eu["gcd"] = resta(j.gcd, agora)
	}
	if j.pocaoPronta.After(agora) {
		eu["pocao"] = resta(j.pocaoPronta, agora)
	}
	ef := make([]map[string]any, 0, len(j.Efeitos))
	for _, e := range j.Efeitos {
		ef = append(ef, map[string]any{"t": e.Tipo, "resta": resta(e.Fim, agora)})
	}
	eu["efeitos"] = ef
	return eu
}

func arred(v float64) float64 { return math.Round(v*100) / 100 }

func dist(x1, z1, x2, z2 float64) float64 { return math.Hypot(x1-x2, z1-z2) }
