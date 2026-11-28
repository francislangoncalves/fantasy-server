package mundo

import (
	"encoding/json"
	"strings"
	"sync"
	"testing"
	"time"

	"fantasy/servidor/internal/jogo"
)

// ---------- ajudantes ----------

type teste struct {
	t     *testing.T
	m     *Mundo
	agora time.Time
	mu    sync.Mutex
	msgs  map[int64][]map[string]any
}

func novoTeste(t *testing.T) *teste {
	mapa := &Mapa{ID: "teste", Nome: "Teste", Limite: 80, Altar: Ponto{0, -10}}
	tt := &teste{t: t, agora: time.Date(2026, 11, 28, 12, 0, 0, 0, time.UTC), msgs: map[int64][]map[string]any{}}
	tt.m = Novo(mapa)
	tt.m.Relogio = func() time.Time { return tt.agora }
	return tt
}

func (tt *teste) entrar(id int64, classe string, nivel int, x, z float64) *Jogador {
	d := DadosEntrada{ID: id, Nome: "J" + itoa(id), Classe: classe, Nivel: nivel, HP: 99999, MP: 99999, X: x, Z: z}
	err := tt.m.Entrar(d, func(b []byte) bool {
		var v map[string]any
		json.Unmarshal(b, &v)
		tt.mu.Lock()
		tt.msgs[id] = append(tt.msgs[id], v)
		tt.mu.Unlock()
		return true
	})
	if err != nil {
		tt.t.Fatal(err)
	}
	return tt.m.jogadores[id]
}

func (tt *teste) mob(tipo string, x, z float64) *Mob {
	return tt.m.criarMob(jogo.Mobs[tipo], x, z)
}

// rodar avança o tempo em ticks de 50 ms.
func (tt *teste) rodar(segundos float64) {
	n := int(segundos * TicksPorSegundo)
	for i := 0; i < n; i++ {
		tt.agora = tt.agora.Add(50 * time.Millisecond)
		tt.m.Passo(1.0 / TicksPorSegundo)
	}
}

// rodarAte avança até cond ser verdadeira (ou o limite).
func (tt *teste) rodarAte(limite float64, cond func() bool) float64 {
	for t := 0.0; t < limite; t += 0.05 {
		if cond() {
			return t
		}
		tt.rodar(0.05)
	}
	return -1
}

func (tt *teste) temMsg(id int64, trecho string) bool {
	tt.mu.Lock()
	defer tt.mu.Unlock()
	for _, v := range tt.msgs[id] {
		if s, ok := v["texto"].(string); ok && strings.Contains(s, trecho) {
			return true
		}
	}
	return false
}

// ---------- fórmulas ----------

func TestFormulasDoDocumento(t *testing.T) {
	casos := map[int]int64{1: 100, 5: 1313, 10: 3981, 12: 5330}
	for n, xp := range casos {
		if got := jogo.XPProximo(n); got != xp {
			t.Errorf("XPProximo(%d) = %d, esperado %d", n, got, xp)
		}
	}
	if a := jogo.AtributosBase("mago", 12); a.HPMax != 157 || a.MPMax != 252 {
		t.Errorf("mago nv12: %+v", a)
	}
	if a := jogo.AtributosBase("guerreiro", 12); a.HPMax != 315 {
		t.Errorf("guerreiro nv12: %+v", a)
	}
	hp, atq, def, xp := jogo.Mobs["golem"].Atributos()
	if hp != 714 || atq != 46 || def != 22 || xp != 228 {
		t.Errorf("golem: %v %v %v %v", hp, atq, def, xp)
	}
	hp, _, _, xp = jogo.Mobs["rainha"].Atributos()
	if hp != 3072 || xp != 1230 {
		t.Errorf("rainha: %v %v", hp, xp)
	}
	if r := jogo.Reducao(1000, 1); r != jogo.ReducaoMaxima {
		t.Errorf("redução sem teto: %v", r)
	}
}

// ---------- combate ----------

func TestGuerreiroMataCoelhoComAtaqueBasico(t *testing.T) {
	tt := novoTeste(t)
	j := tt.entrar(1, "guerreiro", 1, 0, 0)
	c := tt.mob("coelho", 1.2, 0)
	if e := tt.m.Atacar(1, c.ID); e != "" {
		t.Fatal(e)
	}
	seg := tt.rodarAte(30, func() bool { return c.Morto })
	if seg < 0 {
		t.Fatal("coelho não morreu em 30 s")
	}
	if seg < 4 || seg > 12 {
		t.Errorf("tempo para matar coelho = %.1fs (meta do documento: ~4-10 s)", seg)
	}
	if j.XP != 16 {
		t.Errorf("XP = %d, esperado 16", j.XP)
	}
	if j.Ouro <= 0 {
		t.Errorf("sem moedas")
	}
}

func TestSkillsValidadasNoServidor(t *testing.T) {
	tt := novoTeste(t)
	j := tt.entrar(1, "mago", 1, 0, 0)
	longe := tt.mob("coelho", 30, 0)
	perto := tt.mob("coelho", 10, 0)
	casos := []struct {
		skill string
		alvo  int64
		erro  string
	}{
		{"golpe_firme", perto.ID, "skill desconhecida"}, // de outra classe
		{"lamina_gelo", perto.ID, "ainda não aprendeu"}, // nível 3
		{"seta_arcana", longe.ID, "fora de alcance"},
		{"seta_arcana", 0, "escolha um inimigo"},
	}
	for _, c := range casos {
		if e := tt.m.UsarSkill(1, c.skill, c.alvo); !strings.Contains(e, c.erro) {
			t.Errorf("%s: erro %q, esperado %q", c.skill, e, c.erro)
		}
	}
	if e := tt.m.UsarSkill(1, "seta_arcana", perto.ID); e != "" {
		t.Fatal(e)
	}
	if e := tt.m.UsarSkill(1, "seta_arcana", perto.ID); e == "" {
		t.Error("deveria recusar: já conjurando / recarga global")
	}
	mp := j.MP
	tt.rodar(1.3)
	if j.MP >= mp || perto.HP >= perto.HPMx {
		t.Errorf("seta não saiu: mp %v→%v, hp mob %v", mp, j.MP, perto.HP)
	}
	// Andar cancela a conjuração.
	tt.rodar(1)
	tt.m.UsarSkill(1, "seta_arcana", perto.ID)
	tt.m.DefinirIntencao(1, 1, 0)
	if j.conj != nil {
		t.Error("andar deveria cancelar a conjuração")
	}
	// Sem mana.
	tt.m.DefinirIntencao(1, 0, 0)
	tt.rodar(1)
	j.MP = 2
	if e := tt.m.UsarSkill(1, "seta_arcana", perto.ID); e != "mana insuficiente" {
		t.Errorf("sem mana: %q", e)
	}
}

func TestRecargaEGraus(t *testing.T) {
	tt := novoTeste(t)
	j := tt.entrar(1, "guerreiro", 2, 0, 0)
	c := tt.mob("javali", 1.5, 0)
	c.HP, c.HPMx = 1e6, 1e6
	if e := tt.m.UsarSkill(1, "golpe_firme", c.ID); e != "" {
		t.Fatal(e)
	}
	tt.rodar(1.1)
	if e := tt.m.UsarSkill(1, "golpe_firme", c.ID); e != "skill em recarga" {
		t.Errorf("recarga: %q", e)
	}
	if j.Prog.Pontos != 0 {
		t.Fatal("nível vindo do banco não dá pontos")
	}
	j.Prog.Pontos = 1
	if e := tt.m.MelhorarSkill(1, "golpe_firme"); e != "" || j.Prog.Skills["golpe_firme"] != 2 {
		t.Errorf("melhorar: %q %v", e, j.Prog.Skills)
	}
	if e := tt.m.MelhorarSkill(1, "golpe_firme"); e != "você não tem pontos de skill" {
		t.Errorf("sem pontos: %q", e)
	}
}

func TestSubirNivelLiberaSkillsEPontos(t *testing.T) {
	tt := novoTeste(t)
	j := tt.entrar(1, "sacerdote", 1, 0, 0)
	tt.m.mu.Lock()
	tt.m.ganharXP(j, jogo.XPProximo(1)+jogo.XPProximo(2)+jogo.XPProximo(3)+jogo.XPProximo(4)+5)
	tt.m.mu.Unlock()
	if j.Nivel != 5 || j.XP != 5 || j.Prog.Pontos != 4 {
		t.Errorf("nível %d xp %d pontos %d", j.Nivel, j.XP, j.Prog.Pontos)
	}
	if j.Prog.Skills["bencao_aurora"] != 1 {
		t.Error("Bênção da Aurora deveria liberar no nível 5")
	}
	if j.HPMx != 140 || j.HP != j.HPMx {
		t.Errorf("hp %v/%v", j.HP, j.HPMx)
	}
}

func TestMobAgressivoPersegueEVoltaParaCasa(t *testing.T) {
	tt := novoTeste(t)
	j := tt.entrar(1, "guerreiro", 3, 0, 0)
	lobo := tt.mob("lobo", 6, 0)
	tt.rodar(3)
	if j.HP >= j.HPMx {
		t.Fatal("lobo agressivo não atacou")
	}
	// Foge para longe: o lobo desiste ao passar de 20 m de casa.
	j.Efeitos = nil
	tt.m.DefinirIntencao(1, -1, 0)
	for i := 0; i < 12; i++ {
		tt.rodar(1)
		tt.m.DefinirIntencao(1, -1, 0)
	}
	tt.m.DefinirIntencao(1, 0, 0)
	tt.rodar(15)
	if lobo.voltando || len(lobo.ameaca) != 0 || dist(lobo.X, lobo.Z, lobo.SpawnX, lobo.SpawnZ) > 4.5 || lobo.HP != lobo.HPMx {
		t.Errorf("lobo não voltou: pos %.1f,%.1f hp %v", lobo.X, lobo.Z, lobo.HP)
	}
}

func TestMorteERenascer(t *testing.T) {
	tt := novoTeste(t)
	j := tt.entrar(1, "mago", 6, 0, 0)
	j.XP = 1000
	j.Prog.Equip["botas"] = jogo.NovoEquip("botas", 5, jogo.Comum)
	tt.m.mu.Lock()
	tt.m.recalcular(j)
	tt.m.causarDano(&Ator{ID: -999, Nivel: 50}, &j.Ator, 1e6, false, "")
	tt.m.mu.Unlock()
	if !j.Morto {
		t.Fatal("não morreu")
	}
	if perda := jogo.XPProximo(6) * 5 / 100; j.XP != 1000-perda {
		t.Errorf("xp %d", j.XP)
	}
	if j.Prog.Equip["botas"].Dur != 90 {
		t.Errorf("durabilidade %d", j.Prog.Equip["botas"].Dur)
	}
	if e := tt.m.UsarSkill(1, "seta_arcana", 0); e != "você está caído" {
		t.Errorf("morto usando skill: %q", e)
	}
	if e := tt.m.Renascer(1); e != "" {
		t.Fatal(e)
	}
	if j.Morto || j.HP != j.HPMx*0.5 && j.HP != float64(int(j.HPMx*0.5+0.5)) || j.Z != -10 {
		t.Errorf("renasceu errado: hp %v/%v pos %v,%v", j.HP, j.HPMx, j.X, j.Z)
	}
}

func TestGrupoDivideXP(t *testing.T) {
	tt := novoTeste(t)
	a := tt.entrar(1, "guerreiro", 3, 0, 0)
	b := tt.entrar(2, "sacerdote", 3, 2, 0)
	if e := tt.m.ConvidarGrupo(1, "J2"); e != "" {
		t.Fatal(e)
	}
	if e := tt.m.AceitarGrupo(2); e != "" {
		t.Fatal(e)
	}
	c := tt.mob("javali", 1.2, 1)
	tt.m.Atacar(1, c.ID)
	if tt.rodarAte(60, func() bool { return c.Morto }) < 0 {
		t.Fatal("javali não morreu")
	}
	// 28 XP × 1,1 (grupo de 2) dividido por nível igual = 15,4 → 15 cada.
	if a.XP != 15 || b.XP != 15 {
		t.Errorf("xp a=%d b=%d", a.XP, b.XP)
	}
}

func TestCuraEEscudo(t *testing.T) {
	tt := novoTeste(t)
	s := tt.entrar(1, "sacerdote", 12, 0, 0)
	g := tt.entrar(2, "guerreiro", 12, 3, 0)
	g.HP = 50
	if e := tt.m.UsarSkill(1, "prece_restauradora", 2); e != "" {
		t.Fatal(e)
	}
	tt.rodar(1.6)
	if g.HP <= 50 {
		t.Error("não curou")
	}
	tt.rodar(1)
	if e := tt.m.UsarSkill(1, "escudo_sagrado", 2); e != "" {
		t.Fatal(e)
	}
	tt.rodar(1.1)
	if e := tt.m.UsarSkill(1, "escudo_sagrado", 2); !strings.Contains(e, "recarga") && !strings.Contains(e, "ainda não pode") {
		t.Errorf("escudo repetido: %q", e)
	}
	ef := g.efeito("escudo_sagrado")
	if ef == nil || ef.Valor < 70 {
		t.Fatalf("escudo: %+v", ef)
	}
	hp := g.HP
	tt.m.mu.Lock()
	tt.m.causarDano(&Ator{ID: -5, Nivel: 12}, &g.Ator, 20, false, "")
	tt.m.mu.Unlock()
	if g.HP != hp {
		t.Error("escudo não absorveu")
	}
	_ = s
}

// ---------- missões ----------

func TestCorrenteDeMissoesInicial(t *testing.T) {
	tt := novoTeste(t)
	j := tt.entrar(1, "guerreiro", 1, -3, 3) // ao lado da Anciã Mirela
	if _, e := tt.m.FalarNPC(1, "tessa"); !strings.Contains(e, "chegue mais perto") {
		t.Errorf("NPC longe: %q", e)
	}
	if e := tt.m.AceitarMissao(1, 2, "tessa"); e == "" {
		t.Error("aceitou missão 2 sem fazer a 1")
	}
	d, e := tt.m.FalarNPC(1, "mirela")
	if e != "" || len(d["disponiveis"].([]map[string]any)) != 1 {
		t.Fatalf("mirela: %v %q", d, e)
	}
	if e := tt.m.AceitarMissao(1, 1, "mirela"); e != "" {
		t.Fatal(e)
	}
	for _, n := range []string{"tessa", "ilo", "borin"} {
		npc := jogo.NPCPorID(n)
		j.X, j.Z = npc.X+1, npc.Z
		if _, e := tt.m.FalarNPC(1, n); e != "" {
			t.Fatal(e)
		}
	}
	j.X, j.Z = -3, 3
	if e := tt.m.EntregarMissao(1, 1, "mirela"); e != "" {
		t.Fatal(e)
	}
	if j.XP != 40 || contarItem(j, "pocao_vida") != 5 {
		t.Errorf("recompensa: xp %d poções %d", j.XP, contarItem(j, "pocao_vida"))
	}
	// Missão 2: 5 coelhos.
	j.X, j.Z = 6, -5
	if e := tt.m.AceitarMissao(1, 2, "tessa"); e != "" {
		t.Fatal(e)
	}
	for i := 0; i < 5; i++ {
		c := tt.mob("coelho", j.X+1.2, j.Z)
		tt.m.Atacar(1, c.ID)
		if tt.rodarAte(40, func() bool { return c.Morto }) < 0 {
			t.Fatal("coelho não morreu")
		}
	}
	if e := tt.m.EntregarMissao(1, 2, "tessa"); e != "" {
		t.Fatal(e)
	}
	if !j.Prog.Concluiu(2) || j.Nivel != 2 {
		t.Errorf("concluídas %v nível %d xp %d", j.Prog.Concluidas, j.Nivel, j.XP)
	}
	// Missão 3: treino com a skill, recompensa arma Incomum da classe.
	if e := tt.m.AceitarMissao(1, 3, "tessa"); e != "" {
		t.Fatal(e)
	}
	b := tt.mob("boneco", j.X+1.5, j.Z)
	for i := 0; i < 3; i++ {
		tt.rodar(4.1)
		if e := tt.m.UsarSkill(1, "golpe_firme", b.ID); e != "" {
			t.Fatal(e)
		}
	}
	if b.Morto {
		t.Error("boneco morreu")
	}
	if e := tt.m.EntregarMissao(1, 3, "tessa"); e != "" {
		t.Fatal(e)
	}
	achou := false
	for i, it := range j.Prog.Inventario {
		if it != nil && it.Base == "arma_guerreiro" && it.Rar == jogo.Incomum {
			achou = true
			atq := j.Atq
			if e := tt.m.Equipar(1, i); e != "" {
				t.Fatal(e)
			}
			if j.Atq <= atq {
				t.Error("arma não somou ataque")
			}
		}
	}
	if !achou {
		t.Error("arma de recompensa não veio")
	}
}

func TestLojaEPocao(t *testing.T) {
	tt := novoTeste(t)
	j := tt.entrar(1, "mago", 3, -7, -4)
	j.Ouro = 25
	if e := tt.m.Comprar(1, "ilo", "pocao_vida", 3); e != "moedas insuficientes" {
		t.Errorf("%q", e)
	}
	if e := tt.m.Comprar(1, "ilo", "pocao_vida", 2); e != "" || j.Ouro != 5 {
		t.Fatalf("%q ouro %d", e, j.Ouro)
	}
	j.HP = 10
	if e := tt.m.UsarItem(1, 0); e != "" || j.HP != 90 {
		t.Errorf("%q hp %v", e, j.HP)
	}
	if e := tt.m.UsarItem(1, 0); e != "poção em recarga" {
		t.Errorf("%q", e)
	}
}

// ---------- simulador de balanceamento ----------

// TestSimuladorBalanceamento roda 1 contra 1 com cada classe contra um mob
// normal do mesmo nível e confere as metas do documento.
func TestSimuladorBalanceamento(t *testing.T) {
	rot := map[string][]string{
		"guerreiro": {"golpe_firme"},
		"mago":      {"seta_arcana"},
		"sacerdote": {"luz_punitiva"},
	}
	for _, classe := range []string{"guerreiro", "mago", "sacerdote"} {
		for _, nivel := range []int{1, 5, 10} {
			// Média de 5 lutas (críticos fazem uma luta isolada variar).
			tempo, hpFinal := 0.0, 0.0
			for rodada := 0; rodada < 5; rodada++ {
				tt := novoTeste(t)
				j := tt.entrar(1, classe, nivel, 0, 0)
				t0 := &jogo.TipoMob{ID: "teste", Nome: "Teste", Nivel: nivel, Categoria: "normal", Velocidade: 0, Alcance: 2, Raio: 0.5}
				alc := jogo.Classes[classe].Alcance
				mob := tt.m.criarMob(t0, alc-0.2+0.5, 0)
				tt.m.Atacar(1, mob.ID)
				tempo += tt.rodarAte(60, func() bool {
					for _, s := range rot[classe] {
						tt.m.UsarSkill(1, s, mob.ID)
					}
					return mob.Morto
				}) / 5
				hpFinal += 100 * j.HP / j.HPMx / 5
			}
			// Meta do documento: 6 a 10 s, aceitando o burst do Mago no nível 1
			// (~3 s) e o Sacerdote mais lento (~60% do dano, compensa curando).
			maximo := 11.0
			if classe == "sacerdote" {
				maximo = 14
			}
			if tempo < 1.5 || tempo > maximo {
				t.Errorf("%s nv%d mata mob em %.1fs (fora de 1,5–%.0f s)", classe, nivel, tempo, maximo)
			}
			t.Logf("%-9s nv%2d: mata mob normal em %4.1fs, HP restante %3.0f%%", classe, nivel, tempo, hpFinal)
		}
	}
}

// BenchmarkPasso: um tick do mapa real com 40 jogadores lutando.
func BenchmarkPasso(b *testing.B) {
	m := Novo(&VilaInicial)
	for i := int64(1); i <= 40; i++ {
		x, z := 50+float64(i%8)*6, -20+float64(i/8)*8
		m.Entrar(DadosEntrada{ID: i, Nome: "B" + itoa(i), Classe: "guerreiro", Nivel: 3, HP: 999, MP: 999, X: x, Z: z},
			func([]byte) bool { return true })
	}
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		m.Passo(0.05)
	}
}
