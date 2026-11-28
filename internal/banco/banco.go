// Pacote banco conecta ao PostgreSQL e cria/atualiza as tabelas
// automaticamente (as "migrações" ficam na pasta migracoes/).
package banco

import (
	"context"
	"embed"
	"fmt"
	"sort"

	"github.com/jackc/pgx/v5/pgxpool"
)

//go:embed migracoes/*.sql
var arquivosMigracao embed.FS

func Conectar(ctx context.Context, url string) (*pgxpool.Pool, error) {
	pool, err := pgxpool.New(ctx, url)
	if err != nil {
		return nil, err
	}
	if err := pool.Ping(ctx); err != nil {
		pool.Close()
		return nil, fmt.Errorf("não consegui falar com o PostgreSQL: %w", err)
	}
	return pool, nil
}

// Migrar aplica, em ordem, cada arquivo .sql que ainda não foi aplicado.
func Migrar(ctx context.Context, pool *pgxpool.Pool) error {
	if _, err := pool.Exec(ctx, `CREATE TABLE IF NOT EXISTS migracoes_aplicadas (
		nome TEXT PRIMARY KEY, aplicada_em TIMESTAMPTZ NOT NULL DEFAULT now())`); err != nil {
		return err
	}
	entradas, err := arquivosMigracao.ReadDir("migracoes")
	if err != nil {
		return err
	}
	nomes := make([]string, 0, len(entradas))
	for _, e := range entradas {
		nomes = append(nomes, e.Name())
	}
	sort.Strings(nomes)
	for _, nome := range nomes {
		var existe bool
		if err := pool.QueryRow(ctx,
			`SELECT EXISTS (SELECT 1 FROM migracoes_aplicadas WHERE nome = $1)`, nome).Scan(&existe); err != nil {
			return err
		}
		if existe {
			continue
		}
		sql, err := arquivosMigracao.ReadFile("migracoes/" + nome)
		if err != nil {
			return err
		}
		tx, err := pool.Begin(ctx)
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, string(sql)); err != nil {
			tx.Rollback(ctx)
			return fmt.Errorf("migração %s: %w", nome, err)
		}
		if _, err := tx.Exec(ctx, `INSERT INTO migracoes_aplicadas (nome) VALUES ($1)`, nome); err != nil {
			tx.Rollback(ctx)
			return err
		}
		if err := tx.Commit(ctx); err != nil {
			return err
		}
	}
	return nil
}
