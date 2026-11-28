package mundo

import (
	"math"
	"math/rand/v2"

	"fantasy/servidor/internal/jogo"
)

// Obstaculo é um retângulo no chão (casa, muro, pedra) onde ninguém pode
// entrar. O servidor usa isso para validar o movimento e a linha de visão,
// e envia a mesma lista ao cliente para ele desenhar.
type Obstaculo struct {
	Tipo string  `json:"tipo"` // casa, poco, pedra, arvore, cerca, ruina, altar
	X    float64 `json:"x"`    // centro
	Z    float64 `json:"z"`
	L    float64 `json:"l"` // largura (eixo X)
	P    float64 `json:"p"` // profundidade (eixo Z)
}

// Zona é uma região do mapa (cor do chão e nome mostrado ao jogador).
type Zona struct {
	ID   string  `json:"id"`
	Nome string  `json:"nome"`
	X    float64 `json:"x"`
	Z    float64 `json:"z"`
	L    float64 `json:"l"`
	P    float64 `json:"p"`
	Cor  string  `json:"cor"`
}

type NPCMapa struct {
	ID    string  `json:"id"`
	Nome  string  `json:"nome"`
	Papel string  `json:"papel"`
	X     float64 `json:"x"`
	Z     float64 `json:"z"`
}

type Ponto struct {
	X float64 `json:"x"`
	Z float64 `json:"z"`
}

// Spawn: um ponto fixo onde um mob nasce e renasce (não vai ao cliente).
type Spawn struct {
	Tipo string
	X, Z float64
}

type Mapa struct {
	ID         string      `json:"id"`
	Nome       string      `json:"nome"`
	Limite     float64     `json:"limite"` // o mapa vai de -Limite a +Limite
	Obstaculos []Obstaculo `json:"obstaculos"`
	Zonas      []Zona      `json:"zonas"`
	NPCs       []NPCMapa   `json:"npcs"`
	Altar      Ponto       `json:"altar"`
	Spawns     []Spawn     `json:"-"`
}

const (
	raioJogador = 0.4
	limiteVila  = 36.0
	portao      = 3.0 // metade da largura do portão
)

// VilaInicial: a vila cercada no centro e as quatro zonas de caça.
var VilaInicial = construirVila()

func construirVila() Mapa {
	m := Mapa{ID: "vila_inicial", Nome: "Vila de Aurora", Limite: 120, Altar: Ponto{0, -15.5}}
	m.Zonas = []Zona{
		{"vila", "Vila de Aurora", 0, 0, 72, 72, "#7fb069"},
		{"campos", "Campos do Sol", 78, 0, 76, 100, "#b5c96a"},
		{"riacho", "Margem do Riacho", 0, 78, 100, 76, "#6fae8f"},
		{"bosque", "Bosque Enevoado", 0, -78, 100, 76, "#4f7a55"},
		{"ruinas", "Ruínas do Bosque", -88, -88, 56, 56, "#7d7a6a"},
	}
	m.Obstaculos = []Obstaculo{
		{"casa", -12, -10, 6, 5}, {"casa", 12, -10, 6, 5}, {"casa", -12, 12, 5, 6}, {"casa", 14, 14, 7, 5},
		{"poco", 0, 6, 2, 2}, {"altar", 0, -18, 2, 2},
		{"pedra", -25, 0, 3, 3}, {"pedra", 27, -4, 4, 2.5},
		{"arvore", -20, -25, 1.5, 1.5}, {"arvore", -5, -28, 1.5, 1.5}, {"arvore", 8, -26, 1.5, 1.5},
		{"arvore", 25, 25, 1.5, 1.5}, {"arvore", -28, 22, 1.5, 1.5}, {"arvore", 30, 10, 1.5, 1.5},
	}
	// Cerca da vila, com um portão em cada lado.
	seg := limiteVila - portao
	meio := (limiteVila + portao) / 2
	for _, s := range []float64{-1, 1} {
		m.Obstaculos = append(m.Obstaculos,
			Obstaculo{"cerca", -meio, s * limiteVila, seg, 0.6}, Obstaculo{"cerca", meio, s * limiteVila, seg, 0.6},
			Obstaculo{"cerca", s * limiteVila, -meio, 0.6, seg}, Obstaculo{"cerca", s * limiteVila, meio, 0.6, seg})
	}
	for _, n := range npcsDoJogo() {
		m.NPCs = append(m.NPCs, n)
	}

	r := rand.New(rand.NewPCG(2026, 11)) // semente fixa: o mapa é sempre igual
	// Bosque Enevoado: muitas árvores. Ruínas: blocos de pedra.
	for i := 0; i < 70; i++ {
		x, z := -48+r.Float64()*96, -116+r.Float64()*74
		if math.Abs(x) < 4 { // deixa a trilha central livre
			continue
		}
		m.Obstaculos = append(m.Obstaculos, Obstaculo{"arvore", x, z, 1.5, 1.5})
	}
	for i := 0; i < 25; i++ {
		x, z := -114+r.Float64()*50, -114+r.Float64()*50
		m.Obstaculos = append(m.Obstaculos, Obstaculo{"arvore", x, z, 1.5, 1.5})
	}
	for _, b := range [][4]float64{{-80, -80, 6, 1.2}, {-96, -74, 1.2, 8}, {-74, -98, 8, 1.2}, {-100, -100, 3, 3}, {-70, -70, 2, 2}} {
		m.Obstaculos = append(m.Obstaculos, Obstaculo{"ruina", b[0], b[1], b[2], b[3]})
	}
	// Árvores e pedras soltas nas outras zonas.
	for i := 0; i < 18; i++ {
		x, z := 42+r.Float64()*72, -48+r.Float64()*96
		m.Obstaculos = append(m.Obstaculos, Obstaculo{"arvore", x, z, 1.5, 1.5})
		x, z = -48+r.Float64()*96, 42+r.Float64()*72
		m.Obstaculos = append(m.Obstaculos, Obstaculo{"pedra", x, z, 1.5 + r.Float64()*1.5, 1.5 + r.Float64()*1.5})
	}

	// Pontos de nascimento dos mobs.
	ponto := func(x0, z0, x1, z1 float64) (float64, float64) {
		for {
			x, z := x0+r.Float64()*(x1-x0), z0+r.Float64()*(z1-z0)
			if m.livreR(x, z, 1.5) {
				return x, z
			}
		}
	}
	add := func(tipo string, qtd int, x0, z0, x1, z1 float64) {
		for i := 0; i < qtd; i++ {
			x, z := ponto(x0, z0, x1, z1)
			m.Spawns = append(m.Spawns, Spawn{tipo, x, z})
		}
	}
	add("coelho", 9, 42, -45, 72, 45)
	add("broto", 8, 50, -45, 85, 45)
	add("javali", 8, 80, -45, 114, 45)
	add("gosma", 9, -45, 42, 45, 75)
	add("corvo", 8, -45, 75, 45, 114)
	// Lobos em bandos de 3.
	for i := 0; i < 4; i++ {
		cx, cz := ponto(-45, -75, 45, -44)
		for k := 0; k < 3; k++ {
			x, z := ponto(cx-4, cz-4, cx+4, cz+4)
			m.Spawns = append(m.Spawns, Spawn{"lobo", x, z})
		}
	}
	add("alfa", 1, -10, -70, 10, -60)
	add("duende", 8, -45, -114, 45, -80)
	add("golem", 2, -110, -110, -66, -66)
	m.Spawns = append(m.Spawns, Spawn{"rainha", -88, -88})
	m.Spawns = append(m.Spawns, Spawn{"boneco", 4, -11}, Spawn{"boneco", 6.5, -11})
	return m
}

func npcsDoJogo() []NPCMapa {
	var l []NPCMapa
	for _, n := range jogo.NPCs {
		l = append(l, NPCMapa{ID: n.ID, Nome: n.Nome, Papel: n.Papel, X: n.X, Z: n.Z})
	}
	return l
}

// livre diz se um jogador pode ficar no ponto (x, z).
func (m *Mapa) livre(x, z float64) bool { return m.livreR(x, z, raioJogador) }

func (m *Mapa) livreR(x, z, r float64) bool {
	lim := m.Limite - r
	if x < -lim || x > lim || z < -lim || z > lim {
		return false
	}
	for _, o := range m.Obstaculos {
		if x > o.X-o.L/2-r && x < o.X+o.L/2+r && z > o.Z-o.P/2-r && z < o.Z+o.P/2+r {
			return false
		}
	}
	return true
}

// visao diz se a linha entre dois pontos não atravessa nenhum obstáculo
// alto (árvores, casas, muros). Pedras baixas e o poço não bloqueiam.
func (m *Mapa) visao(x1, z1, x2, z2 float64) bool {
	for _, o := range m.Obstaculos {
		if o.Tipo == "poco" || o.Tipo == "pedra" || o.Tipo == "altar" {
			continue
		}
		if segmentoCruza(x1, z1, x2, z2, o.X-o.L/2, o.Z-o.P/2, o.X+o.L/2, o.Z+o.P/2) {
			return false
		}
	}
	return true
}

// segmentoCruza: teste de "fatias" (Liang–Barsky) entre segmento e retângulo.
func segmentoCruza(x1, z1, x2, z2, minX, minZ, maxX, maxZ float64) bool {
	t0, t1 := 0.0, 1.0
	dx, dz := x2-x1, z2-z1
	for _, e := range [4][2]float64{{-dx, x1 - minX}, {dx, maxX - x1}, {-dz, z1 - minZ}, {dz, maxZ - z1}} {
		p, q := e[0], e[1]
		if p == 0 {
			if q < 0 {
				return false
			}
			continue
		}
		t := q / p
		if p < 0 {
			if t > t1 {
				return false
			}
			if t > t0 {
				t0 = t
			}
		} else {
			if t < t0 {
				return false
			}
			if t < t1 {
				t1 = t
			}
		}
	}
	return true
}
