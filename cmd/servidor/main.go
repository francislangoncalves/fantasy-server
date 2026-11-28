// Programa principal do servidor: lê a configuração, conecta ao banco,
// cria as tabelas e começa a aceitar jogadores. Ctrl+C desliga com calma.
package main

import (
	"context"
	"log/slog"
	"os"
	"os/signal"
	"syscall"
	"time"

	"fantasy/servidor/internal/auditoria"
	"fantasy/servidor/internal/auth"
	"fantasy/servidor/internal/banco"
	"fantasy/servidor/internal/config"
	"fantasy/servidor/internal/mundo"
	"fantasy/servidor/internal/personagem"
	"fantasy/servidor/internal/rede"
)

func main() {
	slog.SetDefault(slog.New(slog.NewTextHandler(os.Stdout, nil)))
	if err := rodar(); err != nil {
		slog.Error("o servidor parou com erro", "erro", err)
		os.Exit(1)
	}
}

func rodar() error {
	cfg, err := config.Carregar()
	if err != nil {
		return err
	}
	ctx, parar := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer parar()

	db, err := banco.Conectar(ctx, cfg.BancoURL)
	if err != nil {
		return err
	}
	defer db.Close()
	if err := banco.Migrar(ctx, db); err != nil {
		return err
	}
	slog.Info("banco de dados pronto")

	servicoAuth, err := auth.NovoServico(db)
	if err != nil {
		return err
	}
	audit := auditoria.Novo(db)
	pers := personagem.NovoServico(db)
	vila := mundo.Novo(&mundo.VilaInicial)
	vila.Anotar = func(evento string, personagemID int64, detalhes map[string]any) {
		if detalhes == nil {
			detalhes = map[string]any{}
		}
		detalhes["personagem"] = personagemID
		go audit.Anotar(evento, 0, "servidor", detalhes) // fora da trava do mundo
	}
	go vila.Rodar(ctx)
	go salvarPeriodicamente(ctx, vila, pers)
	srv, err := rede.NovoServidor(servicoAuth, pers, vila, audit, cfg.CertArquivo, cfg.ChaveArquivo, cfg.MaxConexoesPorIP)
	if err != nil {
		return err
	}
	err = srv.Escutar(ctx, cfg.Endereco)
	slog.Info("servidor desligado")
	return err
}

// salvarPeriodicamente grava todos os personagens no jogo a cada minuto,
// para que uma queda do servidor perca no máximo 1 minuto de progresso.
func salvarPeriodicamente(ctx context.Context, m *mundo.Mundo, p *personagem.Servico) {
	t := time.NewTicker(time.Minute)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
			c, cancel := context.WithTimeout(context.Background(), 20*time.Second)
			if err := p.SalvarVarios(c, m.Fichas()); err != nil {
				slog.Error("falha no salvamento periódico", "erro", err)
			}
			cancel()
		}
	}
}
