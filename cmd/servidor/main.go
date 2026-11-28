// Programa principal do servidor: lê a configuração, conecta ao banco,
// cria as tabelas e começa a aceitar jogadores. Ctrl+C desliga com calma.
package main

import (
	"context"
	"log/slog"
	"os"
	"os/signal"
	"syscall"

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
	vila := mundo.Novo(&mundo.VilaInicial)
	go vila.Rodar(ctx)
	srv, err := rede.NovoServidor(servicoAuth, personagem.NovoServico(db), vila, auditoria.Novo(db), cfg.CertArquivo, cfg.ChaveArquivo, cfg.MaxConexoesPorIP)
	if err != nil {
		return err
	}
	err = srv.Escutar(ctx, cfg.Endereco)
	slog.Info("servidor desligado")
	return err
}
