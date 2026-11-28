package jogo

import (
	"fmt"
	"math"
)

// Itens: materiais, consumíveis, itens de missão e equipamentos.

type BaseItem struct {
	ID     string
	Nome   string
	Tipo   string // material | consumivel | missao | equip
	Slot   string // equipamentos: arma, elmo, tronco, botas, anel, amuleto
	Classe string // armas: classe que pode usar
	Preco  int64  // preço na loja (0 = não vende)
}

var listaBases = []BaseItem{
	{ID: "tufo_musgo", Nome: "Tufo de Musgo", Tipo: "material"},
	{ID: "carne_macia", Nome: "Carne Macia", Tipo: "material"},
	{ID: "folha_broto", Nome: "Folha de Broto", Tipo: "material"},
	{ID: "semente_brilhante", Nome: "Semente Brilhante", Tipo: "material"},
	{ID: "presa_javali", Nome: "Presa de Javali", Tipo: "material"},
	{ID: "couro_grosso", Nome: "Couro Grosso", Tipo: "material"},
	{ID: "nucleo_orvalho", Nome: "Núcleo de Orvalho", Tipo: "material"},
	{ID: "gel_azul", Nome: "Gel Azul", Tipo: "material"},
	{ID: "pena_negra", Nome: "Pena Negra", Tipo: "material"},
	{ID: "bugiganga", Nome: "Bugiganga Brilhante", Tipo: "material"},
	{ID: "pelo_cinza", Nome: "Pelo Cinza", Tipo: "material"},
	{ID: "presa_afiada", Nome: "Presa Afiada", Tipo: "material"},
	{ID: "engrenagem_torta", Nome: "Engrenagem Torta", Tipo: "material"},
	{ID: "sucata", Nome: "Sucata", Tipo: "material"},
	{ID: "coracao_argila", Nome: "Coração de Argila", Tipo: "material"},
	{ID: "mapa_rasgado", Nome: "Mapa Rasgado", Tipo: "missao"},
	{ID: "coroa_espinhos", Nome: "Coroa de Espinhos", Tipo: "missao"},

	{ID: "pocao_vida", Nome: "Poção Menor de Vida", Tipo: "consumivel", Preco: 10},
	{ID: "pocao_mana", Nome: "Poção Menor de Mana", Tipo: "consumivel", Preco: 12},

	{ID: "arma_guerreiro", Nome: "Espada", Tipo: "equip", Slot: "arma", Classe: "guerreiro"},
	{ID: "arma_mago", Nome: "Cajado", Tipo: "equip", Slot: "arma", Classe: "mago"},
	{ID: "arma_sacerdote", Nome: "Cetro", Tipo: "equip", Slot: "arma", Classe: "sacerdote"},
	{ID: "elmo", Nome: "Elmo", Tipo: "equip", Slot: "elmo"},
	{ID: "tronco", Nome: "Armadura", Tipo: "equip", Slot: "tronco"},
	{ID: "botas", Nome: "Botas", Tipo: "equip", Slot: "botas"},
	{ID: "anel", Nome: "Anel", Tipo: "equip", Slot: "anel"},
	{ID: "amuleto", Nome: "Amuleto", Tipo: "equip", Slot: "amuleto"},
}

var Bases = map[string]*BaseItem{}

func init() {
	for i := range listaBases {
		Bases[listaBases[i].ID] = &listaBases[i]
	}
}

var SlotsEquip = []string{"arma", "elmo", "tronco", "botas", "anel", "amuleto"}

const (
	Comum = iota
	Incomum
	Raro
	Epico
)

var NomesRaridade = []string{"Comum", "Incomum", "Raro", "Épico"}

// Item é uma instância guardada no inventário/equipamento (JSON no banco).
type Item struct {
	Base  string             `json:"b"`
	Qtd   int                `json:"q,omitempty"`
	Nivel int                `json:"n,omitempty"`
	Rar   int                `json:"r,omitempty"`
	Bonus map[string]float64 `json:"bo,omitempty"`
	Dur   int                `json:"d,omitempty"`
}

func (it *Item) Info() *BaseItem { return Bases[it.Base] }

func (it *Item) Empilha() bool {
	b := it.Info()
	return b != nil && b.Tipo != "equip"
}

func (it *Item) Nome() string {
	b := it.Info()
	if b == nil {
		return it.Base
	}
	if b.Tipo != "equip" {
		return b.Nome
	}
	r := NomesRaridade[it.Rar]
	if it.Rar == Comum {
		return fmt.Sprintf("%s (nv %d)", b.Nome, it.Nivel)
	}
	return fmt.Sprintf("%s %s (nv %d)", b.Nome, r, it.Nivel)
}

// Valores-base do equipamento (documento: arma 4 + 1,2 × nível; armadura
// 1 + 0,6 × nível por peça; anel dá MP e amuleto dá HP).
func (it *Item) AtributoBase() (atributo string, valor float64) {
	b := it.Info()
	if b == nil || b.Tipo != "equip" {
		return "", 0
	}
	n := float64(it.Nivel)
	switch b.Slot {
	case "arma":
		if b.Classe == "guerreiro" {
			return "ataque", 4 + 1.2*n
		}
		return "magia", 4 + 1.2*n
	case "elmo", "tronco", "botas":
		return "defesa", 1 + 0.6*n
	case "anel":
		return "mp", 3 * n
	case "amuleto":
		return "hp", 5 * n
	}
	return "", 0
}

// Bônus possíveis (em %; "critico" em pontos percentuais).
var tiposBonus = []string{"hp", "mp", "ataque", "magia", "defesa", "critico"}

// faixaBonus: quantidade e faixa de cada raridade.
var faixaBonus = [4]struct {
	qtd      int
	min, max float64
}{{0, 0, 0}, {1, 3, 6}, {2, 5, 9}, {3, 8, 12}}

// NovoEquip gera um equipamento com bônus aleatórios.
func NovoEquip(base string, nivel, raridade int) *Item {
	it := &Item{Base: base, Nivel: nivel, Rar: raridade, Dur: 100}
	f := faixaBonus[raridade]
	if f.qtd > 0 {
		it.Bonus = map[string]float64{}
		usados := map[string]bool{}
		for len(it.Bonus) < f.qtd {
			t := tiposBonus[int(Sorte()*float64(len(tiposBonus)))]
			if usados[t] {
				continue
			}
			usados[t] = true
			it.Bonus[t] = math.Round(Entre(f.min, f.max)*10) / 10
		}
	}
	return it
}

// EquipAleatorio sorteia peça e (se for arma) classe.
func EquipAleatorio(nivel, raridade int, classePreferida string) *Item {
	slot := SlotsEquip[int(Sorte()*float64(len(SlotsEquip)))]
	base := slot
	if slot == "arma" {
		classes := []string{"guerreiro", "mago", "sacerdote"}
		c := classes[int(Sorte()*3)]
		if classePreferida != "" && Sorte() < 0.5 {
			c = classePreferida
		}
		base = "arma_" + c
	}
	return NovoEquip(base, nivel, raridade)
}

// NovoItem cria um item empilhável.
func NovoItem(base string, qtd int) *Item { return &Item{Base: base, Qtd: qtd} }

// CustoReparo: 2 moedas × nível do item para cada 10% de durabilidade.
func CustoReparo(it *Item) int64 {
	falta := 100 - it.Dur
	if falta <= 0 {
		return 0
	}
	return int64(math.Ceil(float64(falta)/10)) * int64(it.Nivel) * 2
}
