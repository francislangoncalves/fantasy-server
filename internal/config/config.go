// Pacote config lê as configurações do servidor a partir de variáveis de
// ambiente (definidas no arquivo .env). Assim nenhuma senha fica no código.
package config

import (
	"fmt"
	"os"
	"strconv"
)

type Config struct {
	Endereco         string // onde o servidor escuta, ex: "0.0.0.0:7443"
	BancoURL         string // endereço do PostgreSQL com usuário e senha
	CertArquivo      string // certificado TLS (cadeado da conexão)
	ChaveArquivo     string // chave privada do certificado
	MaxConexoesPorIP int    // limite de conexões simultâneas vindas do mesmo IP
}

func Carregar() (Config, error) {
	c := Config{
		Endereco:         lerOuPadrao("FANTASY_ENDERECO", "0.0.0.0:7443"),
		BancoURL:         os.Getenv("FANTASY_BANCO_URL"),
		CertArquivo:      lerOuPadrao("FANTASY_CERT", "certs/servidor.crt"),
		ChaveArquivo:     lerOuPadrao("FANTASY_CHAVE", "certs/servidor.key"),
		MaxConexoesPorIP: 5,
	}
	if v := os.Getenv("FANTASY_MAX_CONEXOES_POR_IP"); v != "" {
		n, err := strconv.Atoi(v)
		if err != nil || n < 1 {
			return c, fmt.Errorf("FANTASY_MAX_CONEXOES_POR_IP inválido: %q", v)
		}
		c.MaxConexoesPorIP = n
	}
	if c.BancoURL == "" {
		return c, fmt.Errorf("FANTASY_BANCO_URL não definido (rode scripts/configurar_banco.sh)")
	}
	return c, nil
}

func lerOuPadrao(chave, padrao string) string {
	if v := os.Getenv(chave); v != "" {
		return v
	}
	return padrao
}
