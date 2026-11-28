// Cliente de teste: faz o papel do jogo para testarmos o servidor sem o Godot.
//
// Uso:
//
//	go run ./cmd/cliente-teste registrar  <usuario> <senha>
//	go run ./cmd/cliente-teste entrar     <usuario> <senha>
//	go run ./cmd/cliente-teste classes
//	go run ./cmd/cliente-teste personagens <usuario> <senha>
//	go run ./cmd/cliente-teste criar-personagem <usuario> <senha> <nome> <classe>
//	go run ./cmd/cliente-teste jogar <usuario> <senha> <id-do-personagem>
package main

import (
	"bufio"
	"bytes"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"fmt"
	"os"
	"strconv"
)

const ajuda = `uso:
  go run ./cmd/cliente-teste registrar  <usuario> <senha>
  go run ./cmd/cliente-teste entrar     <usuario> <senha>
  go run ./cmd/cliente-teste classes
  go run ./cmd/cliente-teste personagens <usuario> <senha>
  go run ./cmd/cliente-teste criar-personagem <usuario> <senha> <nome> <guerreiro|mago|sacerdote>
  go run ./cmd/cliente-teste jogar <usuario> <senha> <id-do-personagem>`

type conexao struct {
	c   *tls.Conn
	r   *bufio.Reader
	seq int
}

func main() {
	a := os.Args[1:]
	if len(a) == 0 {
		sair(ajuda)
	}
	precisa := map[string]int{"registrar": 3, "entrar": 3, "classes": 1,
		"personagens": 3, "criar-personagem": 5, "jogar": 4}
	n, ok := precisa[a[0]]
	if !ok || len(a) != n {
		sair(ajuda)
	}

	cx := conectar()
	defer cx.c.Close()

	switch a[0] {
	case "registrar":
		cx.enviar(map[string]any{"tipo": "registrar", "usuario": a[1], "senha": a[2]})
	case "entrar":
		cx.entrar(a[1], a[2])
	case "classes":
		cx.enviar(map[string]any{"tipo": "classes"})
	case "personagens":
		cx.entrar(a[1], a[2])
		cx.enviar(map[string]any{"tipo": "listar_personagens"})
	case "criar-personagem":
		cx.entrar(a[1], a[2])
		cx.enviar(map[string]any{"tipo": "criar_personagem", "nome": a[3], "classe": a[4]})
	case "jogar":
		id, err := strconv.ParseInt(a[3], 10, 64)
		if err != nil {
			sair("o id do personagem precisa ser um número")
		}
		cx.entrar(a[1], a[2])
		cx.enviar(map[string]any{"tipo": "escolher_personagem", "personagem_id": id})
	}
}

func conectar() *conexao {
	endereco := os.Getenv("FANTASY_SERVIDOR")
	if endereco == "" {
		endereco = "localhost:7443"
	}
	// Confia só no NOSSO certificado (certs/servidor.crt), nada de
	// "aceitar qualquer um": é isso que impede alguém de se passar pelo servidor.
	pem, err := os.ReadFile("certs/servidor.crt")
	if err != nil {
		sair("não achei certs/servidor.crt (rode este comando dentro de ~/fantasy-server)")
	}
	confiaveis := x509.NewCertPool()
	confiaveis.AppendCertsFromPEM(pem)
	c, err := tls.Dial("tcp", endereco, &tls.Config{RootCAs: confiaveis, ServerName: "localhost", MinVersion: tls.VersionTLS13})
	if err != nil {
		sair("não consegui conectar (o servidor está ligado?): " + err.Error())
	}
	fmt.Println("conectado com TLS 1.3")
	return &conexao{c: c, r: bufio.NewReader(c)}
}

// enviar manda uma mensagem (com seq crescente) e mostra a resposta.
func (cx *conexao) enviar(msg map[string]any) map[string]any {
	cx.seq++
	msg["seq"] = cx.seq
	if err := json.NewEncoder(cx.c).Encode(msg); err != nil {
		sair("erro ao enviar: " + err.Error())
	}
	linha, err := cx.r.ReadBytes('\n')
	if err != nil {
		sair("sem resposta do servidor: " + err.Error())
	}
	var bonito bytes.Buffer
	json.Indent(&bonito, linha, "", "  ")
	fmt.Printf("[%v] resposta: %s", msg["tipo"], bonito.String())
	var r map[string]any
	json.Unmarshal(linha, &r)
	return r
}

func (cx *conexao) entrar(usuario, senha string) {
	r := cx.enviar(map[string]any{"tipo": "entrar", "usuario": usuario, "senha": senha})
	if r["ok"] != true {
		sair("login falhou, parando aqui")
	}
}

func sair(msg string) {
	fmt.Println(msg)
	os.Exit(1)
}
