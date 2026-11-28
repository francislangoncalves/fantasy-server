// Pacote rede cuida das conexões dos jogadores.
//
// Protocolo (por enquanto): cada mensagem é uma linha de texto em JSON,
// dentro de uma conexão TCP protegida por TLS 1.3 (o mesmo cadeado dos sites).
//
// Exemplo enviado pelo cliente:
//
//	{"seq":1,"tipo":"registrar","usuario":"heroi","senha":"minhasenha123"}
//
// Resposta do servidor:
//
//	{"seq":1,"tipo":"registrar","ok":true}
//
// Mensagens disponíveis:
//
//	ping                                  -> testa a conexão
//	classes                               -> lista as classes liberadas
//	registrar  (usuario, senha)           -> cria conta
//	entrar     (usuario, senha)           -> login
//	listar_personagens                    -> (após login) seus personagens
//	criar_personagem (nome, classe)       -> (após login) cria personagem
//	escolher_personagem (personagem_id)   -> (após login) entra no jogo com ele
//	mover, atacar, usar_skill, ...        -> no jogo (lista completa em PROTOCOLO.md)
//
// "seq" é um número que precisa SEMPRE aumentar a cada mensagem. Se alguém
// tentar reenviar (replay) uma mensagem antiga, o servidor percebe e recusa.
package rede

import (
	"fantasy/servidor/internal/jogo"
	"fantasy/servidor/internal/mundo"
	"fantasy/servidor/internal/personagem"
)

type Pedido struct {
	Seq     uint64 `json:"seq"`
	Tipo    string `json:"tipo"`
	Usuario string `json:"usuario,omitempty"`
	Senha   string `json:"senha,omitempty"`
	Token   string `json:"token,omitempty"`

	// Personagens
	Nome         string `json:"nome,omitempty"`
	Classe       string `json:"classe,omitempty"`
	PersonagemID int64  `json:"personagem_id,omitempty"`

	// Movimento: direção desejada (cada eixo de -1 a 1)
	DX float64 `json:"dx,omitempty"`
	DZ float64 `json:"dz,omitempty"`

	// Combate, itens, NPCs e grupo (veja PROTOCOLO.md)
	Alvo   int64  `json:"alvo,omitempty"`
	Skill  string `json:"skill,omitempty"`
	Slot   int    `json:"slot,omitempty"`
	Equip  string `json:"equip,omitempty"`
	NPC    string `json:"npc,omitempty"`
	Missao int    `json:"missao,omitempty"`
	Item   string `json:"item,omitempty"`
	Qtd    int    `json:"qtd,omitempty"`
}

type Resposta struct {
	Seq     uint64 `json:"seq"`
	Tipo    string `json:"tipo"`
	OK      bool   `json:"ok"`
	Erro    string `json:"erro,omitempty"`
	Token   string `json:"token,omitempty"`
	ContaID int64  `json:"conta_id,omitempty"`

	Classes     []jogo.Classe           `json:"classes,omitempty"`
	Personagens []personagem.Personagem `json:"personagens,omitempty"`
	Personagem  *personagem.Personagem  `json:"personagem,omitempty"`
	Mapa        *mundo.Mapa             `json:"mapa,omitempty"`
	Dados       any                     `json:"dados,omitempty"`
}

const (
	TamanhoMaxMensagem = 4 * 1024 // mensagens maiores derrubam a conexão
)
