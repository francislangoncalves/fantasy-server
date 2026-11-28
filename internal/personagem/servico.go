// Pacote personagem cria, lista e escolhe personagens de uma conta.
// Toda regra (nome válido, classe existente, limite por conta, atributos
// iniciais) é conferida aqui no servidor.
package personagem

import (
	"context"
	"errors"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"fantasy/servidor/internal/jogo"
)

const MaxPorConta = 3

var (
	ErrNomeInvalido   = errors.New("nome deve ter de 3 a 16 letras ou números e começar com letra")
	ErrNomeReservado  = errors.New("este nome não é permitido")
	ErrNomeEmUso      = errors.New("já existe um personagem com este nome")
	ErrClasseInvalida = errors.New("classe indisponível")
	ErrLimite         = errors.New("você já tem o máximo de 3 personagens")
	ErrNaoEncontrado  = errors.New("personagem não encontrado")
)

// Letras (inclusive acentuadas) e números; precisa começar com letra.
var padraoNome = regexp.MustCompile(`^\p{L}[\p{L}\p{N}]{2,15}$`)

// Pedaços proibidos em nomes, para ninguém se passar pela equipe.
var reservados = []string{"admin", "gm", "moderador", "suporte", "staff", "sistema", "servidor"}

// Personagem é o que o servidor envia ao cliente.
type Personagem struct {
	ID     int64   `json:"id"`
	Nome   string  `json:"nome"`
	Classe string  `json:"classe"`
	Nivel  int     `json:"nivel"`
	XP     int64   `json:"xp"`
	HP     int     `json:"hp"`
	HPMax  int     `json:"hp_max"`
	MP     int     `json:"mp"`
	MPMax  int     `json:"mp_max"`
	Ouro   int64   `json:"ouro"`
	Mapa   string  `json:"mapa"`
	X      float64 `json:"x"`
	Y      float64 `json:"y"`
	Z      float64 `json:"z"`
}

type Servico struct{ db *pgxpool.Pool }

func NovoServico(db *pgxpool.Pool) *Servico { return &Servico{db: db} }

func validarNome(nome string) error {
	if !padraoNome.MatchString(nome) {
		return ErrNomeInvalido
	}
	n := strings.ToLower(nome)
	for _, r := range reservados {
		if strings.Contains(n, r) {
			return ErrNomeReservado
		}
	}
	return nil
}

const colunas = `id, nome, classe, nivel, xp, hp, hp_max, mp, mp_max, ouro, mapa, pos_x, pos_y, pos_z`

func ler(l pgx.Row) (Personagem, error) {
	var p Personagem
	err := l.Scan(&p.ID, &p.Nome, &p.Classe, &p.Nivel, &p.XP, &p.HP, &p.HPMax,
		&p.MP, &p.MPMax, &p.Ouro, &p.Mapa, &p.X, &p.Y, &p.Z)
	return p, err
}

func (s *Servico) Listar(ctx context.Context, contaID int64) ([]Personagem, error) {
	linhas, err := s.db.Query(ctx,
		`SELECT `+colunas+` FROM personagens WHERE conta_id = $1 ORDER BY id`, contaID)
	if err != nil {
		return nil, err
	}
	defer linhas.Close()
	lista := []Personagem{}
	for linhas.Next() {
		p, err := ler(linhas)
		if err != nil {
			return nil, err
		}
		lista = append(lista, p)
	}
	return lista, linhas.Err()
}

func (s *Servico) Criar(ctx context.Context, contaID int64, nome, classeID string) (Personagem, error) {
	if err := validarNome(nome); err != nil {
		return Personagem{}, err
	}
	c, ok := jogo.Classes[classeID]
	if !ok {
		return Personagem{}, ErrClasseInvalida
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return Personagem{}, err
	}
	defer tx.Rollback(ctx)
	// Trava a linha da conta: dois pedidos ao mesmo tempo não conseguem
	// passar do limite de 3 personagens.
	if _, err := tx.Exec(ctx, `SELECT 1 FROM contas WHERE id = $1 FOR UPDATE`, contaID); err != nil {
		return Personagem{}, err
	}
	var qtd int
	if err := tx.QueryRow(ctx, `SELECT count(*) FROM personagens WHERE conta_id = $1`, contaID).Scan(&qtd); err != nil {
		return Personagem{}, err
	}
	if qtd >= MaxPorConta {
		return Personagem{}, ErrLimite
	}
	p, err := ler(tx.QueryRow(ctx, `
		INSERT INTO personagens (conta_id, nome, classe, hp, hp_max, mp, mp_max, mapa, pos_x, pos_y, pos_z)
		VALUES ($1, $2, $3, $4, $4, $5, $5, $6, $7, $8, $9)
		RETURNING `+colunas,
		contaID, nome, c.ID, c.HPBase, c.MPBase, jogo.MapaInicial, jogo.NascerX, jogo.NascerY, jogo.NascerZ))
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "23505" {
		return Personagem{}, ErrNomeEmUso
	}
	if err != nil {
		return Personagem{}, err
	}
	return p, tx.Commit(ctx)
}

// Escolher confere que o personagem é MESMO da conta antes de entregá-lo.
func (s *Servico) Escolher(ctx context.Context, contaID, personagemID int64) (Personagem, error) {
	p, err := ler(s.db.QueryRow(ctx, `
		UPDATE personagens SET ultimo_uso = $3
		WHERE id = $1 AND conta_id = $2
		RETURNING `+colunas, personagemID, contaID, time.Now()))
	if errors.Is(err, pgx.ErrNoRows) {
		return Personagem{}, ErrNaoEncontrado
	}
	return p, err
}

// SalvarPosicao grava onde o personagem estava ao sair do jogo.
func (s *Servico) SalvarPosicao(ctx context.Context, id int64, x, z float64) error {
	_, err := s.db.Exec(ctx, `UPDATE personagens SET pos_x = $2, pos_z = $3 WHERE id = $1`, id, x, z)
	return err
}

// ErroConhecido diz se o erro pode ser mostrado ao jogador.
func ErroConhecido(err error) bool {
	for _, e := range []error{ErrNomeInvalido, ErrNomeReservado, ErrNomeEmUso, ErrClasseInvalida, ErrLimite, ErrNaoEncontrado} {
		if errors.Is(err, e) {
			return true
		}
	}
	return false
}
