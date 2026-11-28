package mundo

// Obstaculo é um retângulo no chão (casa, muro, pedra) onde ninguém pode
// entrar. O servidor usa isso para validar o movimento, e envia a mesma
// lista ao cliente para ele desenhar: uma única fonte de verdade.
type Obstaculo struct {
	Tipo string  `json:"tipo"` // "casa", "pedra", "arvore"...
	X    float64 `json:"x"`    // centro
	Z    float64 `json:"z"`
	L    float64 `json:"l"` // largura (eixo X)
	P    float64 `json:"p"` // profundidade (eixo Z)
}

type Mapa struct {
	ID         string      `json:"id"`
	Nome       string      `json:"nome"`
	Limite     float64     `json:"limite"` // o mapa vai de -Limite a +Limite
	Obstaculos []Obstaculo `json:"obstaculos"`
}

// Mapa pequeno do protótipo: uma vila cercada, com casas, pedras e árvores.
var VilaInicial = Mapa{
	ID: "vila_inicial", Nome: "Vila de Aurora", Limite: 40,
	Obstaculos: []Obstaculo{
		{Tipo: "casa", X: -12, Z: -10, L: 6, P: 5},
		{Tipo: "casa", X: 12, Z: -10, L: 6, P: 5},
		{Tipo: "casa", X: -12, Z: 12, L: 5, P: 6},
		{Tipo: "casa", X: 14, Z: 14, L: 7, P: 5},
		{Tipo: "poco", X: 0, Z: 6, L: 2, P: 2},
		{Tipo: "pedra", X: -25, Z: 0, L: 3, P: 3},
		{Tipo: "pedra", X: 27, Z: -4, L: 4, P: 2.5},
		{Tipo: "arvore", X: -20, Z: -25, L: 1.5, P: 1.5},
		{Tipo: "arvore", X: -5, Z: -28, L: 1.5, P: 1.5},
		{Tipo: "arvore", X: 8, Z: -26, L: 1.5, P: 1.5},
		{Tipo: "arvore", X: 25, Z: 25, L: 1.5, P: 1.5},
		{Tipo: "arvore", X: -28, Z: 22, L: 1.5, P: 1.5},
		{Tipo: "arvore", X: 30, Z: 10, L: 1.5, P: 1.5},
	},
}

const raioJogador = 0.4

// livre diz se um jogador pode ficar no ponto (x, z).
func (m *Mapa) livre(x, z float64) bool {
	lim := m.Limite - raioJogador
	if x < -lim || x > lim || z < -lim || z > lim {
		return false
	}
	for _, o := range m.Obstaculos {
		if x > o.X-o.L/2-raioJogador && x < o.X+o.L/2+raioJogador &&
			z > o.Z-o.P/2-raioJogador && z < o.Z+o.P/2+raioJogador {
			return false
		}
	}
	return true
}
