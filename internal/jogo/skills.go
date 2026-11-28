package jogo

// Skills das classes do protótipo (documento de design, "Skills por
// classe"). Os números são do grau 1; cada grau a mais soma +12% ao efeito
// e +8% ao custo (MultRank / CustoRank). O efeito de cada skill é aplicado
// pelo pacote mundo, a partir do ID.

type Skill struct {
	ID         string  `json:"id"`
	Nome       string  `json:"nome"`
	Classe     string  `json:"-"`
	Nivel      int     `json:"nivel"`
	Passiva    bool    `json:"passiva"`
	MP         int     `json:"mp"`
	Recarga    float64 `json:"recarga"`
	Conjuracao float64 `json:"conj"`
	Alcance    float64 `json:"alcance"`
	AlcanceMin float64 `json:"-"`
	Raio       float64 `json:"-"`
	// Alvo: inimigo | aliado | proprio | ao_redor | area_inimigo | area_aliado | direcao | aliado_morto
	Alvo      string  `json:"-"`
	Magico    bool    `json:"-"`
	Mult      float64 `json:"-"`
	Bonus     float64 `json:"-"`
	MaxAlvos  int     `json:"-"`
	Descricao string  `json:"desc"`
}

var listaSkills = []Skill{
	// ---------- Guerreiro ----------
	{ID: "golpe_firme", Nome: "Golpe Firme", Classe: "guerreiro", Nivel: 1, MP: 6, Recarga: 4, Alcance: 2.5,
		Alvo: "inimigo", Mult: 1.6, Bonus: 10, Descricao: "160% do Ataque + 10 de dano físico."},
	{ID: "brado_desafio", Nome: "Brado de Desafio", Classe: "guerreiro", Nivel: 3, MP: 10, Recarga: 12, Raio: 8,
		Alvo: "ao_redor", MaxAlvos: 5, Descricao: "Provoca até 5 mobs a 8 m por 6 s e dá +20% de Defesa por 6 s."},
	{ID: "investida", Nome: "Investida", Classe: "guerreiro", Nivel: 5, MP: 12, Recarga: 15, Alcance: 15, AlcanceMin: 4,
		Alvo: "inimigo", Mult: 1.1, Descricao: "Corre até o alvo, causa 110% do Ataque e atordoa por 1 s."},
	{ID: "giro_lamina", Nome: "Giro de Lâmina", Classe: "guerreiro", Nivel: 8, MP: 18, Recarga: 10, Raio: 4,
		Alvo: "ao_redor", Mult: 0.9, MaxAlvos: 6, Descricao: "90% do Ataque em até 6 inimigos a 4 m."},
	{ID: "couraca_viva", Nome: "Couraça Viva", Classe: "guerreiro", Nivel: 10, Passiva: true,
		Descricao: "+10% de HP máximo; em combate, recupera 1% do HP a cada 5 s."},
	{ID: "muralha_ferro", Nome: "Muralha de Ferro", Classe: "guerreiro", Nivel: 12, MP: 20, Recarga: 60,
		Alvo: "proprio", Descricao: "−40% de dano recebido por 8 s."},

	// ---------- Mago ----------
	{ID: "seta_arcana", Nome: "Seta Arcana", Classe: "mago", Nivel: 1, MP: 8, Conjuracao: 1.2, Alcance: 18,
		Alvo: "inimigo", Magico: true, Mult: 1.3, Bonus: 8, Descricao: "130% da Magia + 8 de dano mágico."},
	{ID: "lamina_gelo", Nome: "Lâmina de Gelo", Classe: "mago", Nivel: 3, MP: 14, Recarga: 8, Conjuracao: 1.5, Alcance: 18,
		Alvo: "inimigo", Magico: true, Mult: 1.5, Descricao: "150% da Magia e deixa o alvo 40% mais lento por 4 s."},
	{ID: "explosao_solar", Nome: "Explosão Solar", Classe: "mago", Nivel: 5, MP: 22, Recarga: 12, Conjuracao: 2, Alcance: 18, Raio: 4,
		Alvo: "area_inimigo", Magico: true, Mult: 1.2, MaxAlvos: 6, Descricao: "120% da Magia em até 6 inimigos a 4 m do alvo."},
	{ID: "passo_etereo", Nome: "Passo Etéreo", Classe: "mago", Nivel: 8, MP: 15, Recarga: 20, Alcance: 10,
		Alvo: "direcao", Descricao: "Teletransporte de até 10 m para a frente."},
	{ID: "mente_clara", Nome: "Mente Clara", Classe: "mago", Nivel: 10, Passiva: true,
		Descricao: "+15% de regeneração de MP e +5% de crítico mágico."},
	{ID: "escudo_mana", Nome: "Escudo de Mana", Classe: "mago", Nivel: 12, MP: 20, Recarga: 45,
		Alvo: "proprio", Descricao: "Por 10 s, 50% do dano recebido sai do MP (1 MP para cada 2 de dano)."},

	// ---------- Sacerdote ----------
	{ID: "luz_punitiva", Nome: "Luz Punitiva", Classe: "sacerdote", Nivel: 1, MP: 7, Conjuracao: 1.5, Alcance: 15,
		Alvo: "inimigo", Magico: true, Mult: 1.0, Bonus: 4, Descricao: "100% da Magia + 4 de dano sagrado."},
	{ID: "prece_restauradora", Nome: "Prece Restauradora", Classe: "sacerdote", Nivel: 1, MP: 12, Conjuracao: 1.5, Alcance: 15,
		Alvo: "aliado", Magico: true, Mult: 1.8, Bonus: 20, Descricao: "Cura 180% da Magia + 20 em um aliado."},
	{ID: "bencao_aurora", Nome: "Bênção da Aurora", Classe: "sacerdote", Nivel: 5, MP: 15, Recarga: 5, Conjuracao: 1, Alcance: 15,
		Alvo: "aliado", Descricao: "+8% de Ataque e Magia e +5 de Defesa por 10 min."},
	{ID: "circulo_renovacao", Nome: "Círculo de Renovação", Classe: "sacerdote", Nivel: 8, MP: 25, Recarga: 20, Conjuracao: 1, Alcance: 15, Raio: 6,
		Alvo: "area_aliado", Magico: true, Mult: 0.4, Bonus: 8, MaxAlvos: 8, Descricao: "Cura 40% da Magia + 8 a cada 2 s por 10 s, em até 8 aliados a 6 m."},
	{ID: "fe_serena", Nome: "Fé Serena", Classe: "sacerdote", Nivel: 10, Passiva: true,
		Descricao: "+5% de crítico em curas; curas em aliados abaixo de 30% de HP curam +15%."},
	{ID: "escudo_sagrado", Nome: "Escudo Sagrado", Classe: "sacerdote", Nivel: 12, MP: 18, Recarga: 15, Alcance: 15,
		Alvo: "aliado", Magico: true, Mult: 2.0, Bonus: 30, Descricao: "Absorve 200% da Magia + 30 de dano por 8 s (mesmo alvo só após 15 s)."},
	{ID: "graca_final", Nome: "Graça Final", Classe: "sacerdote", Nivel: 16, MP: 40, Recarga: 600, Conjuracao: 3, Alcance: 10,
		Alvo: "aliado_morto", Descricao: "Revive um aliado caído com 30% de HP e MP."},
}

// Skills por ID e a lista ordenada de cada classe.
var (
	Skills         = map[string]*Skill{}
	SkillsDaClasse = map[string][]*Skill{}
)

func init() {
	for i := range listaSkills {
		s := &listaSkills[i]
		Skills[s.ID] = s
		SkillsDaClasse[s.Classe] = append(SkillsDaClasse[s.Classe], s)
	}
}

const RankMaximo = 5
