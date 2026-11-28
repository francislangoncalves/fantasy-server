// Pacote personagem cria, lista e escolhe personagens de uma conta.
// Toda regra (nome válido, classe existente, limite por conta, atributos
// iniciais) é conferida aqui no servidor.
package personagem

import (
	"context"
	"encoding/json"
	"errors"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"fantasy/servidor/internal/jogo"
	"fantasy/servidor/internal/mundo"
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

	Progresso jogo.Progresso `json:"-"`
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

const colunas = `id, nome, classe, nivel, xp, hp, hp_max, mp, mp_max, ouro, mapa, pos_x, pos_y, pos_z, progresso`

func ler(l pgx.Row) (Personagem, error) {
	var p Personagem
	var prog []byte
	err := l.Scan(&p.ID, &p.Nome, &p.Classe, &p.Nivel, &p.XP, &p.HP, &p.HPMax,
		&p.MP, &p.MPMax, &p.Ouro, &p.Mapa, &p.X, &p.Y, &p.Z, &prog)
	if err == nil && len(prog) > 0 {
		err = json.Unmarshal(prog, &p.Progresso)
	}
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

// Salvar grava o estado do personagem (ao sair e a cada minuto).
func (s *Servico) Salvar(ctx context.Context, f mundo.Ficha) error {
	_, err := s.db.Exec(ctx, `UPDATE personagens SET nivel = $2, xp = $3, hp = $4, hp_max = $5, mp = $6, mp_max = $7,
		ouro = $8, pos_x = $9, pos_z = $10, progresso = $11 WHERE id = $1`,
		f.ID, f.Nivel, f.XP, max(0, f.HP), max(1, f.HPMax), max(0, f.MP), max(0, f.MPMax), max(0, f.Ouro), f.X, f.Z, f.Progresso)
	return err
}

// SalvarVarios grava várias fichas de uma vez (salvamento periódico).
func (s *Servico) SalvarVarios(ctx context.Context, fichas []mundo.Ficha) error {
	for _, f := range fichas {
		if err := s.Salvar(ctx, f); err != nil {
			return err
		}
	}
	return nil
}

// Dados converte para o formato que o mundo usa ao entrar.
func (p Personagem) Dados() mundo.DadosEntrada {
	return mundo.DadosEntrada{ID: p.ID, Nome: p.Nome, Classe: p.Classe, Nivel: p.Nivel, XP: p.XP,
		HP: p.HP, MP: p.MP, Ouro: p.Ouro, X: p.X, Z: p.Z, Progresso: p.Progresso}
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
