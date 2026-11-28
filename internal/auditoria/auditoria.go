// Pacote auditoria anota eventos importantes (logins, falhas, abusos) no
// banco e no terminal. É a base para detectar trapaças e ataques depois.
package auditoria

import (
	"context"
	"encoding/json"
	"log/slog"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

type Registro struct {
	db *pgxpool.Pool
}

func Novo(db *pgxpool.Pool) *Registro { return &Registro{db: db} }

// Anotar grava um evento. contaID = 0 quando não há conta envolvida.
func (r *Registro) Anotar(evento string, contaID int64, ip string, detalhes map[string]any) {
	slog.Info("auditoria", "evento", evento, "conta", contaID, "ip", ip, "detalhes", detalhes)
	if detalhes == nil {
		detalhes = map[string]any{}
	}
	js, _ := json.Marshal(detalhes)
	var conta any
	if contaID > 0 {
		conta = contaID
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	if _, err := r.db.Exec(ctx,
		`INSERT INTO auditoria (evento, conta_id, ip, detalhes) VALUES ($1, $2, $3, $4)`,
		evento, conta, ip, js); err != nil {
		slog.Error("falha ao gravar auditoria", "erro", err)
	}
}
