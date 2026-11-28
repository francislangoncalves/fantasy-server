package jogo

import "fmt"

// NPCs e missões da Vila de Aurora (documento de design, "Missões iniciais").

type NPC struct {
	ID     string   `json:"id"`
	Nome   string   `json:"nome"`
	Papel  string   `json:"papel"`
	X      float64  `json:"x"`
	Z      float64  `json:"z"`
	Fala   string   `json:"-"`
	Loja   []string `json:"-"`
	Repara bool     `json:"-"`
}

var NPCs = []NPC{
	{ID: "mirela", Nome: "Anciã Mirela", Papel: "Líder da vila", X: -3, Z: 2,
		Fala: "A névoa que desce das Ruínas do Bosque está deixando as criaturas inquietas. Aurora precisa de você."},
	{ID: "tessa", Nome: "Guarda Tessa", Papel: "Combate", X: 6, Z: -6,
		Fala: "Quer proteger a vila? Então treine, e treine de novo."},
	{ID: "ilo", Nome: "Herbalista Ilo", Papel: "Poções", X: -7, Z: -5,
		Fala: "Ervas frescas, poções fresquinhas. Precisa de alguma coisa?", Loja: []string{"pocao_vida", "pocao_mana"}},
	{ID: "borin", Nome: "Ferreiro Borin", Papel: "Equipamento e reparo", X: 8, Z: 10,
		Fala: "Armadura amassada? Deixe comigo.", Repara: true},
}

func NPCPorID(id string) *NPC {
	for i := range NPCs {
		if NPCs[i].ID == id {
			return &NPCs[i]
		}
	}
	return nil
}

type Objetivo struct {
	Tipo string // falar | matar | coletar | treino | patrulha
	Alvo string // npc, tipo de mob ou item
	Qtd  int
}

func (o Objetivo) Texto() string {
	switch o.Tipo {
	case "falar":
		if n := NPCPorID(o.Alvo); n != nil {
			return "Falar com " + n.Nome
		}
	case "matar":
		if m := Mobs[o.Alvo]; m != nil {
			return "Derrotar " + m.Nome
		}
	case "coletar":
		if b := Bases[o.Alvo]; b != nil {
			return "Coletar " + b.Nome
		}
	case "treino":
		return "Acertar uma skill no Boneco de Treino"
	case "patrulha":
		return "Derrotar mobs de até 3 níveis abaixo do seu"
	}
	return o.Alvo
}

type Recompensa struct {
	Base     string // "arma_classe" = arma da classe do jogador
	Qtd      int
	Nivel    int
	Raridade int
}

type Missao struct {
	ID         int
	Nome       string
	Nivel      int
	NPC        string // quem dá
	Entrega    string // para quem entrega
	Texto      string
	Objetivos  []Objetivo
	XP         int64
	Ouro       int64
	Itens      []Recompensa
	PontoSkill int
	Titulo     string
	Requer     int // missão que precisa estar concluída
	Diaria     bool
}

func (m *Missao) TextoItens(classe string) []string {
	var s []string
	for _, r := range m.Itens {
		base := r.Base
		if base == "arma_classe" {
			base = "arma_" + classe
		}
		b := Bases[base]
		if b == nil {
			continue
		}
		if b.Tipo == "equip" {
			s = append(s, fmt.Sprintf("%s %s (nv %d)", b.Nome, NomesRaridade[r.Raridade], r.Nivel))
		} else {
			s = append(s, fmt.Sprintf("%d× %s", r.Qtd, b.Nome))
		}
	}
	return s
}

const MissaoDiaria = 100

var listaMissoes = []Missao{
	{ID: 1, Nome: "Despertar em Aurora", Nivel: 1, NPC: "mirela", Entrega: "mirela",
		Texto:     "Conheça quem mantém Aurora de pé: a Guarda Tessa, o Herbalista Ilo e o Ferreiro Borin.",
		Objetivos: []Objetivo{{"falar", "tessa", 1}, {"falar", "ilo", 1}, {"falar", "borin", 1}},
		XP:        40, Itens: []Recompensa{{Base: "pocao_vida", Qtd: 5}}},
	{ID: 2, Nome: "Primeiro Golpe", Nivel: 1, NPC: "tessa", Entrega: "tessa", Requer: 1,
		Texto:     "Os Coelhos-de-Musgo dos Campos do Sol estão comendo as hortas. Mostre do que é capaz.",
		Objetivos: []Objetivo{{"matar", "coelho", 5}}, XP: 60, Ouro: 20},
	{ID: 3, Nome: "Escolha seu Caminho", Nivel: 2, NPC: "tessa", Entrega: "tessa", Requer: 2,
		Texto:     "Use sua técnica de classe no Boneco de Treino até pegar o jeito.",
		Objetivos: []Objetivo{{"treino", "boneco", 3}}, XP: 90,
		Itens: []Recompensa{{Base: "arma_classe", Nivel: 2, Raridade: Incomum}}},
	{ID: 4, Nome: "Ervas para Ilo", Nivel: 2, NPC: "ilo", Entrega: "ilo", Requer: 3,
		Texto:     "Preciso de Folhas de Broto para as poções. Os Brotos Saltitantes ficam nos Campos do Sol.",
		Objetivos: []Objetivo{{"coletar", "folha_broto", 6}}, XP: 90,
		Itens: []Recompensa{{Base: "pocao_mana", Qtd: 5}}},
	{ID: 5, Nome: "Javalis na Plantação", Nivel: 3, NPC: "tessa", Entrega: "tessa", Requer: 4,
		Texto:     "Javalis Cinzentos estão destruindo a plantação a leste. Afaste-os.",
		Objetivos: []Objetivo{{"matar", "javali", 8}}, XP: 175, Ouro: 40,
		Itens: []Recompensa{{Base: "botas", Nivel: 3, Raridade: Comum}}},
	{ID: 6, Nome: "O Poço Turvo", Nivel: 4, NPC: "mirela", Entrega: "mirela", Requer: 5,
		Texto:     "A água do poço ficou turva. As Gosmas de Orvalho da Margem do Riacho são a causa.",
		Objetivos: []Objetivo{{"matar", "gosma", 10}, {"coletar", "nucleo_orvalho", 3}}, XP: 275,
		Itens: []Recompensa{{Base: "anel", Nivel: 4, Raridade: Incomum}}},
	{ID: 7, Nome: "Penas Roubadas", Nivel: 5, NPC: "borin", Entrega: "borin", Requer: 6,
		Texto:     "Os Corvos Gatunos levaram minhas peças! Recupere as Bugigangas Brilhantes.",
		Objetivos: []Objetivo{{"coletar", "bugiganga", 8}}, XP: 400,
		Itens: []Recompensa{{Base: "tronco", Nivel: 5, Raridade: Incomum}}},
	{ID: 8, Nome: "O Uivo na Névoa", Nivel: 7, NPC: "tessa", Entrega: "tessa", Requer: 7,
		Texto:     "Lobos da Névoa rondam o Bosque Enevoado, guiados por um Alfa. Acabe com a matilha.",
		Objetivos: []Objetivo{{"matar", "lobo", 12}, {"matar", "alfa", 1}}, XP: 675, Ouro: 120, PontoSkill: 1},
	{ID: 9, Nome: "Sucata e Segredos", Nivel: 9, NPC: "borin", Entrega: "borin", Requer: 8,
		Texto:     "Os Duendes Ferrugentos estão tramando algo. Derrote-os e traga o mapa que carregam.",
		Objetivos: []Objetivo{{"matar", "duende", 10}, {"coletar", "mapa_rasgado", 1}}, XP: 1000,
		Itens: []Recompensa{{Base: "elmo", Nivel: 9, Raridade: Incomum}}},
	{ID: 10, Nome: "O Guardião de Barro", Nivel: 11, NPC: "mirela", Entrega: "mirela", Requer: 9,
		Texto:     "O mapa leva às Ruínas do Bosque, guardadas por Golems de Barro. Vá em grupo.",
		Objetivos: []Objetivo{{"matar", "golem", 1}}, XP: 1400,
		Itens: []Recompensa{{Base: "amuleto", Nivel: 11, Raridade: Incomum}}},
	{ID: 11, Nome: "Espinhos da Rainha", Nivel: 12, NPC: "mirela", Entrega: "mirela", Requer: 10,
		Texto:     "A Rainha Espinhosa é a origem da névoa. Derrote-a com um grupo e traga a Coroa de Espinhos.",
		Objetivos: []Objetivo{{"matar", "rainha", 1}, {"coletar", "coroa_espinhos", 1}}, XP: 2000, Ouro: 300,
		Itens: []Recompensa{{Base: "arma_classe", Nivel: 12, Raridade: Raro}}, Titulo: "Defensor de Aurora"},
	{ID: MissaoDiaria, Nome: "Patrulha de Aurora", Nivel: 5, NPC: "tessa", Entrega: "tessa", Diaria: true,
		Texto:     "Patrulhe os arredores: derrote 15 criaturas de até 3 níveis abaixo do seu. Volte amanhã para outra.",
		Objetivos: []Objetivo{{"patrulha", "", 15}}, Ouro: 50},
}

var Missoes = map[int]*Missao{}

// OrdemMissoes mantém a ordem da lista (para mostrar ao jogador).
var OrdemMissoes []int

func init() {
	for i := range listaMissoes {
		Missoes[listaMissoes[i].ID] = &listaMissoes[i]
		OrdemMissoes = append(OrdemMissoes, listaMissoes[i].ID)
	}
}

// XPDiaria: 15% do XP do nível atual.
func XPDiaria(nivel int) int64 { return XPProximo(nivel) * 15 / 100 }

// Progresso é tudo que o jogador acumula além dos números básicos.
// É salvo como JSON na coluna personagens.progresso.
type Progresso struct {
	Skills     map[string]int        `json:"skills"`
	Pontos     int                   `json:"pontos"`
	Inventario []*Item               `json:"inv"`
	Equip      map[string]*Item      `json:"equip"`
	Missoes    map[int]*EstadoMissao `json:"missoes"`
	Concluidas []int                 `json:"concluidas"`
	Titulo     string                `json:"titulo,omitempty"`
	DiariaDia  string                `json:"diaria,omitempty"`
}

type EstadoMissao struct {
	Contagem []int `json:"c"`
}

// Normalizar completa campos vazios (personagens antigos vêm com "{}").
func (p *Progresso) Normalizar() {
	if p.Skills == nil {
		p.Skills = map[string]int{}
	}
	if len(p.Inventario) < MaxInventario {
		inv := make([]*Item, MaxInventario)
		copy(inv, p.Inventario)
		p.Inventario = inv
	}
	if p.Equip == nil {
		p.Equip = map[string]*Item{}
	}
	if p.Missoes == nil {
		p.Missoes = map[int]*EstadoMissao{}
	}
}

func (p *Progresso) Concluiu(id int) bool {
	for _, c := range p.Concluidas {
		if c == id {
			return true
		}
	}
	return false
}
