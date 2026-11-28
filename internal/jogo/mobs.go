package jogo

// Bestiário dos arredores de Aurora (documento de design). HP, Ataque,
// Defesa e XP saem da fórmula por nível × multiplicador da categoria; só
// nome, comportamento e drops são escritos à mão.

type Drop struct {
	Item    string
	Chance  float64
	Missao  int     // >0: só cai para quem tem esta missão ativa
	ChanceM float64 // chance maior enquanto a missão Missao está ativa
}

type TipoMob struct {
	ID         string
	Nome       string
	Nivel      int
	Categoria  string // normal | elite | chefe | treino
	Agressivo  bool
	RaioAggro  float64
	Velocidade float64
	Alcance    float64 // alcance do ataque
	Raio       float64 // tamanho do corpo
	Drops      []Drop
	// Ajustes manuais (0 = usar a fórmula)
	HPFixo, XPFixo int
	Temporario     bool // não reaparece (ex.: gotinhas, brotos invocados)
}

type MultCategoria struct{ HP, Ataque, Defesa, XP, Renasce float64 }

var Categorias = map[string]MultCategoria{
	"normal": {HP: 1, Ataque: 1, Defesa: 1, XP: 1, Renasce: 30},
	"elite":  {HP: 3, Ataque: 1.3, Defesa: 1.2, XP: 3, Renasce: 180},
	"chefe":  {HP: 12, Ataque: 1.6, Defesa: 1.3, XP: 15, Renasce: 1800},
	"treino": {HP: 100, Ataque: 0, Defesa: 0, XP: 0, Renasce: 5},
}

const (
	IntervaloAtaqueMob = 2.0
	DistanciaCorrente  = 20.0 // persegue até 20 m do ponto onde nasceu
)

// Atributos de um mob pela fórmula: HP = 40 + 18n, Ataque = 8 + 2,5n,
// Defesa = 2 + 1,5n, XP = 10 + 6n.
func (t *TipoMob) Atributos() (hp, ataque, defesa float64, xp int64) {
	n := float64(t.Nivel)
	c := Categorias[t.Categoria]
	hp = float64(int((40 + 18*n) * c.HP))
	ataque = float64(int((8 + 2.5*n) * c.Ataque))
	defesa = float64(int((2 + 1.5*n) * c.Defesa))
	xp = int64((10 + 6*n) * c.XP)
	if t.HPFixo > 0 {
		hp = float64(t.HPFixo)
	}
	if t.XPFixo > 0 {
		xp = int64(t.XPFixo)
	}
	return
}

var listaMobs = []TipoMob{
	{ID: "coelho", Nome: "Coelho-de-Musgo", Nivel: 1, Categoria: "normal", Velocidade: 4, Alcance: 1.5, Raio: 0.4,
		Drops: []Drop{{Item: "tufo_musgo", Chance: 0.5}, {Item: "carne_macia", Chance: 0.25}}},
	{ID: "broto", Nome: "Broto Saltitante", Nivel: 2, Categoria: "normal", Velocidade: 3.5, Alcance: 1.5, Raio: 0.4,
		Drops: []Drop{{Item: "folha_broto", Chance: 0.6}, {Item: "semente_brilhante", Chance: 0.05}}},
	{ID: "javali", Nome: "Javali Cinzento", Nivel: 3, Categoria: "normal", Agressivo: true, RaioAggro: 6, Velocidade: 5, Alcance: 1.8, Raio: 0.6,
		Drops: []Drop{{Item: "presa_javali", Chance: 0.4}, {Item: "couro_grosso", Chance: 0.3}}},
	{ID: "gosma", Nome: "Gosma de Orvalho", Nivel: 4, Categoria: "normal", Velocidade: 3, Alcance: 1.5, Raio: 0.5,
		Drops: []Drop{{Item: "nucleo_orvalho", Chance: 0.35}, {Item: "gel_azul", Chance: 0.45}}},
	{ID: "gotinha", Nome: "Gotinha", Nivel: 2, Categoria: "normal", Agressivo: true, RaioAggro: 8, Velocidade: 3.5, Alcance: 1.3, Raio: 0.3,
		HPFixo: 25, XPFixo: 5, Temporario: true, Drops: []Drop{{Item: "gel_azul", Chance: 0.2}}},
	{ID: "corvo", Nome: "Corvo Gatuno", Nivel: 5, Categoria: "normal", Agressivo: true, RaioAggro: 8, Velocidade: 6, Alcance: 1.5, Raio: 0.4,
		Drops: []Drop{{Item: "pena_negra", Chance: 0.5}, {Item: "bugiganga", Chance: 0.1, Missao: 7, ChanceM: 0.35}}},
	{ID: "lobo", Nome: "Lobo da Névoa", Nivel: 7, Categoria: "normal", Agressivo: true, RaioAggro: 8, Velocidade: 5.5, Alcance: 1.8, Raio: 0.6,
		Drops: []Drop{{Item: "pelo_cinza", Chance: 0.45}, {Item: "presa_afiada", Chance: 0.2}}},
	{ID: "alfa", Nome: "Alfa da Matilha", Nivel: 8, Categoria: "elite", Agressivo: true, RaioAggro: 10, Velocidade: 5.5, Alcance: 2, Raio: 0.8,
		Drops: []Drop{{Item: "pelo_cinza", Chance: 1}, {Item: "presa_afiada", Chance: 0.6}}},
	{ID: "duende", Nome: "Duende Ferrugento", Nivel: 9, Categoria: "normal", Agressivo: true, RaioAggro: 9, Velocidade: 4, Alcance: 10, Raio: 0.5,
		Drops: []Drop{{Item: "engrenagem_torta", Chance: 0.4}, {Item: "sucata", Chance: 0.5}, {Item: "mapa_rasgado", Missao: 9, ChanceM: 0.3}}},
	{ID: "golem", Nome: "Golem de Barro", Nivel: 11, Categoria: "elite", Agressivo: true, RaioAggro: 8, Velocidade: 3, Alcance: 2.5, Raio: 1.0,
		Drops: []Drop{{Item: "coracao_argila", Chance: 0.25}}},
	{ID: "rainha", Nome: "Rainha Espinhosa", Nivel: 12, Categoria: "chefe", Agressivo: true, RaioAggro: 12, Velocidade: 2.5, Alcance: 3, Raio: 1.5,
		Drops: []Drop{{Item: "coroa_espinhos", Chance: 1}}},
	{ID: "broto_invocado", Nome: "Broto Espinhoso", Nivel: 10, Categoria: "normal", Agressivo: true, RaioAggro: 15, Velocidade: 3.5, Alcance: 1.5, Raio: 0.4,
		HPFixo: 120, XPFixo: 20, Temporario: true},
	{ID: "boneco", Nome: "Boneco de Treino", Nivel: 1, Categoria: "treino", Velocidade: 0, Alcance: 0, Raio: 0.5},
}

var Mobs = map[string]*TipoMob{}

func init() {
	for i := range listaMobs {
		Mobs[listaMobs[i].ID] = &listaMobs[i]
	}
}

// ChanceEquip: chance de equipamento por raridade (Comum, Incomum, Raro,
// Épico), por categoria de mob. 1 = garantido.
var ChanceEquip = map[string][4]float64{
	"normal": {0.04, 0.01, 0.0005, 0},
	"elite":  {0.20, 0.08, 0.01, 0},
	"chefe":  {1, 1, 0.15, 0.005},
}

// Moedas por kill: 2 + 1,5 × nível, ±30% (elite ×3, chefe ×15).
func MoedasMob(t *TipoMob) int64 {
	if t.Categoria == "treino" {
		return 0
	}
	base := (2 + 1.5*float64(t.Nivel)) * Categorias[t.Categoria].XP
	return int64(base*Entre(0.7, 1.3) + 0.5)
}
