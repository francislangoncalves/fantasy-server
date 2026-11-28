package auth

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"regexp"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Erros que o servidor mostra ao jogador. Note que "usuário não existe" e
// "senha errada" dão a MESMA mensagem: assim ninguém descobre quais contas
// existem testando nomes.
var (
	ErrCredenciais     = errors.New("usuário ou senha incorretos")
	ErrContaBloqueada  = errors.New("conta bloqueada temporariamente por muitas tentativas; tente mais tarde")
	ErrUsuarioInvalido = errors.New("usuário deve ter de 3 a 20 caracteres: letras, números ou _")
	ErrSenhaInvalida   = errors.New("senha deve ter de 8 a 128 caracteres")
	ErrUsuarioEmUso    = errors.New("este nome de usuário já está em uso")
)

const (
	maxFalhasSeguidas = 5                // após 5 senhas erradas...
	tempoBloqueio     = 15 * time.Minute // ...a conta fica bloqueada 15 min
	duracaoSessao     = 24 * time.Hour
)

var padraoUsuario = regexp.MustCompile(`^[A-Za-z0-9_]{3,20}$`)

type Servico struct {
	db *pgxpool.Pool
	// hashFalso é usado quando o usuário não existe, para que o login demore
	// o mesmo tempo nos dois casos (evita descobrir contas pelo relógio).
	hashFalso string
}

func NovoServico(db *pgxpool.Pool) (*Servico, error) {
	h, err := GerarHash("senha-falsa-apenas-para-igualar-o-tempo")
	if err != nil {
		return nil, err
	}
	return &Servico{db: db, hashFalso: h}, nil
}

func validar(usuario, senha string) error {
	if !padraoUsuario.MatchString(usuario) {
		return ErrUsuarioInvalido
	}
	n := utf8.RuneCountInString(senha)
	if n < 8 || n > 128 {
		return ErrSenhaInvalida
	}
	return nil
}

// Registrar cria uma conta nova e devolve o id dela.
func (s *Servico) Registrar(ctx context.Context, usuario, senha string) (int64, error) {
	if err := validar(usuario, senha); err != nil {
		return 0, err
	}
	hash, err := GerarHash(senha)
	if err != nil {
		return 0, err
	}
	var id int64
	err = s.db.QueryRow(ctx,
		`INSERT INTO contas (usuario, hash_senha) VALUES ($1, $2) RETURNING id`,
		usuario, hash).Scan(&id)
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "23505" { // valor duplicado
		return 0, ErrUsuarioEmUso
	}
	return id, err
}

// Entrar confere usuário e senha. Se estiver tudo certo, cria uma sessão e
// devolve o token dela (uma "chave" aleatória que o cliente usa depois).
func (s *Servico) Entrar(ctx context.Context, usuario, senha string) (contaID int64, token string, err error) {
	if validar(usuario, senha) != nil {
		ConferirSenha(senha, s.hashFalso)
		return 0, "", ErrCredenciais
	}
	var hash string
	var falhas int
	var bloqueadaAte *time.Time
	err = s.db.QueryRow(ctx,
		`SELECT id, hash_senha, falhas_login, bloqueada_ate FROM contas WHERE lower(usuario) = lower($1)`,
		usuario).Scan(&contaID, &hash, &falhas, &bloqueadaAte)
	if errors.Is(err, pgx.ErrNoRows) {
		ConferirSenha(senha, s.hashFalso)
		return 0, "", ErrCredenciais
	}
	if err != nil {
		return 0, "", err
	}
	if bloqueadaAte != nil && time.Now().Before(*bloqueadaAte) {
		return contaID, "", ErrContaBloqueada
	}
	ok, err := ConferirSenha(senha, hash)
	if err != nil {
		return contaID, "", err
	}
	if !ok {
		// Conta mais uma falha; ao chegar no limite, bloqueia por um tempo.
		_, err = s.db.Exec(ctx, `
			UPDATE contas SET
			  falhas_login = CASE WHEN falhas_login + 1 >= $2 THEN 0 ELSE falhas_login + 1 END,
			  bloqueada_ate = CASE WHEN falhas_login + 1 >= $2 THEN now() + $3::interval ELSE bloqueada_ate END
			WHERE id = $1`, contaID, maxFalhasSeguidas, tempoBloqueio.String())
		if err != nil {
			return contaID, "", err
		}
		return contaID, "", ErrCredenciais
	}

	token, err = gerarToken()
	if err != nil {
		return contaID, "", err
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return contaID, "", err
	}
	defer tx.Rollback(ctx)
	if _, err = tx.Exec(ctx,
		`UPDATE contas SET falhas_login = 0, bloqueada_ate = NULL, ultimo_login = now() WHERE id = $1`,
		contaID); err != nil {
		return contaID, "", err
	}
	// No banco guardamos só o hash do token: se o banco vazar, os tokens
	// não podem ser usados.
	if _, err = tx.Exec(ctx,
		`INSERT INTO sessoes (hash_token, conta_id, expira_em) VALUES ($1, $2, $3)`,
		hashToken(token), contaID, time.Now().Add(duracaoSessao)); err != nil {
		return contaID, "", err
	}
	return contaID, token, tx.Commit(ctx)
}

// ValidarSessao devolve o id da conta dona do token, se ele ainda vale.
func (s *Servico) ValidarSessao(ctx context.Context, token string) (int64, error) {
	var id int64
	err := s.db.QueryRow(ctx,
		`SELECT conta_id FROM sessoes WHERE hash_token = $1 AND expira_em > now()`,
		hashToken(token)).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, errors.New("sessão inválida ou expirada")
	}
	return id, err
}

func gerarToken() (string, error) {
	b := make([]byte, 32)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	return base64.RawURLEncoding.EncodeToString(b), nil
}

func hashToken(token string) []byte {
	h := sha256.Sum256([]byte(token))
	return h[:]
}
