// Pacote jogo guarda as regras do jogo que SÓ o servidor conhece e decide.
// O cliente nunca diz "meu HP é 9999": ele só pede "quero criar um Mago", e
// é o servidor que define quanto HP, MP e ataque um Mago começa tendo.
package jogo

type Classe struct {
	ID        string  `json:"id"`   // nome interno, usado nas mensagens: "guerreiro"
	Nome      string  `json:"nome"` // nome mostrado ao jogador
	Descricao string  `json:"descricao"`
	HPBase    int     `json:"hp_base"` // vida inicial
	MPBase    int     `json:"mp_base"` // mana inicial
	Ataque    int     `json:"ataque"`  // dano físico
	Magia     int     `json:"magia"`   // dano/cura mágicos
	Defesa    int     `json:"defesa"`
	Alcance   float64 `json:"alcance"` // distância de ataque, em metros
}

// Classes liberadas no protótipo. Arqueiro e Canhoneiro entram depois:
// basta adicionar aqui (e a regra no banco aceita sozinha).
var Classes = map[string]Classe{
	"guerreiro": {
		ID: "guerreiro", Nome: "Guerreiro",
		Descricao: "Luta corpo a corpo, aguenta muito dano e protege o grupo.",
		HPBase:    150, MPBase: 30, Ataque: 14, Magia: 2, Defesa: 12, Alcance: 2,
	},
	"mago": {
		ID: "mago", Nome: "Mago",
		Descricao: "Ataca de longe com magias fortes, mas tem pouca vida.",
		HPBase:    80, MPBase: 120, Ataque: 4, Magia: 16, Defesa: 4, Alcance: 18,
	},
	"sacerdote": {
		ID: "sacerdote", Nome: "Sacerdote",
		Descricao: "Cura e fortalece os aliados; ataca com magia sagrada.",
		HPBase:    100, MPBase: 100, Ataque: 6, Magia: 12, Defesa: 7, Alcance: 15,
	},
}

// Posição onde todo personagem novo nasce (centro do mapa inicial).
const (
	MapaInicial = "vila_inicial"
	NascerX     = 0.0
	NascerY     = 0.0
	NascerZ     = 0.0
)
