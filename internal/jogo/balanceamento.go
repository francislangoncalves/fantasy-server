package jogo

// Fórmulas de balanceamento (documento de design, seção "Atributos e
// fórmulas"). Todos os números ajustáveis ficam neste arquivo, para que o
// balanceamento mude sem mexer na lógica do combate.

import (
	crand "crypto/rand"
	"math"
	"math/rand/v2"
	"sync"
)

const (
	NivelMaximo = 20

	CriticoFisico = 0.05
	CriticoMagico = 0.03
	CriticoCura   = 0.05
	MultCritico   = 1.5

	ReducaoMaxima = 0.75
	RecargaGlobal = 1.0 // segundos entre skills
	ToleranciaAlc = 0.5 // metros a mais no alcance (latência)

	// Regeneração
	RegenForaCombate   = 0.05 // fração de HP e MP por segundo
	RegenMPEmCombate   = 0.01 // fração do MP a cada 3 s
	SegundosForaCombat = 5.0
	MPGuerreiroPorHit  = 3

	// Morte
	PerdaXPMorte        = 0.05
	NivelSemPerdaXP     = 5
	DurabilidadePerdida = 10

	MaxInventario  = 30
	MaxPilha       = 99
	MaxMissoes     = 15
	RaioGrupo      = 40.0
	MaxGrupo       = 5
	RecargaPocao   = 15.0
	DistanciaNPC   = 4.0
	DistanciaVisao = 60.0
)

// Crescimento é quanto cada atributo sobe por nível.
type Crescimento struct{ HP, MP, Ataque, Magia, Defesa float64 }

var CrescimentoPorNivel = map[string]Crescimento{
	"guerreiro":  {HP: 15, MP: 3, Ataque: 1.4, Magia: 0.2, Defesa: 1.2},
	"mago":       {HP: 7, MP: 12, Ataque: 0.3, Magia: 1.6, Defesa: 0.4},
	"sacerdote":  {HP: 10, MP: 10, Ataque: 0.5, Magia: 1.2, Defesa: 0.7},
	"arqueiro":   {HP: 9, MP: 6, Ataque: 1.5, Magia: 0.2, Defesa: 0.6},
	"canhoneiro": {HP: 11, MP: 5, Ataque: 1.4, Magia: 0.3, Defesa: 0.8},
}

// AtaqueBasico: ataque automático de cada classe, sem custo.
type AtaqueBasico struct {
	Magico    bool
	Mult      float64
	Intervalo float64 // segundos
}

var AtaquesBasicos = map[string]AtaqueBasico{
	"guerreiro":  {Magico: false, Mult: 1.0, Intervalo: 1.5},
	"mago":       {Magico: true, Mult: 0.6, Intervalo: 2.0},
	"sacerdote":  {Magico: true, Mult: 0.6, Intervalo: 2.0},
	"arqueiro":   {Magico: false, Mult: 0.9, Intervalo: 1.4},
	"canhoneiro": {Magico: false, Mult: 1.1, Intervalo: 2.2},
}

type Atributos struct {
	HPMax, MPMax          float64
	Ataque, Magia, Defesa float64
}

// AtributosBase = base da classe + crescimento × (nível − 1).
func AtributosBase(classe string, nivel int) Atributos {
	c := Classes[classe]
	g := CrescimentoPorNivel[classe]
	n := float64(nivel - 1)
	return Atributos{
		HPMax:  float64(c.HPBase) + g.HP*n,
		MPMax:  float64(c.MPBase) + g.MP*n,
		Ataque: float64(c.Ataque) + g.Ataque*n,
		Magia:  float64(c.Magia) + g.Magia*n,
		Defesa: float64(c.Defesa) + g.Defesa*n,
	}
}

// XPProximo é o XP necessário para sair do nível n: 100 × n^1,6.
func XPProximo(n int) int64 {
	return int64(math.Round(100 * math.Pow(float64(n), 1.6)))
}

// Reducao da defesa, com retorno decrescente e teto de 75%.
func Reducao(defesa float64, nivelAtacante int) float64 {
	if defesa <= 0 {
		return 0
	}
	r := defesa / (defesa + 40 + 5*float64(nivelAtacante))
	return math.Min(ReducaoMaxima, r)
}

// NivelMod: diferença de nível muda o dano em 5% por nível, de 0,5 a 1,25.
func NivelMod(nivelAtacante, nivelAlvo int) float64 {
	v := 1 + 0.05*float64(nivelAtacante-nivelAlvo)
	return math.Max(0.5, math.Min(1.25, v))
}

// ModXP: XP por kill conforme o nível do mob em relação ao jogador.
func ModXP(nivelMob, nivelJogador int) float64 {
	d := nivelMob - nivelJogador
	switch {
	case d >= 3:
		return 1.2
	case d >= -2:
		return 1.0
	case d >= -5:
		return 0.6
	default:
		return 0.1
	}
}

// MultRank: cada grau acima do 1º soma +12% ao efeito; custo +8%.
func MultRank(rank int) float64  { return 1 + 0.12*float64(rank-1) }
func CustoRank(rank int) float64 { return 1 + 0.08*float64(rank-1) }

// Gerador aleatório do servidor: ChaCha8 com semente do crypto/rand.
var (
	sorteioMu sync.Mutex
	sorteio   *rand.Rand
)

func init() {
	var semente [32]byte
	if _, err := crand.Read(semente[:]); err != nil {
		panic(err)
	}
	sorteio = rand.New(rand.NewChaCha8(semente))
}

// Sorte devolve um número em [0, 1).
func Sorte() float64 {
	sorteioMu.Lock()
	defer sorteioMu.Unlock()
	return sorteio.Float64()
}

// Entre devolve um número em [a, b).
func Entre(a, b float64) float64 { return a + (b-a)*Sorte() }

// Variacao do dano: 0,95 a 1,05.
func Variacao() float64 { return Entre(0.95, 1.05) }
