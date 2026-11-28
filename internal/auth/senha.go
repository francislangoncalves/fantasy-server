// Pacote auth cuida de contas: criar, entrar (login) e sessões.
//
// Este arquivo transforma senhas em "hash" com Argon2id. O hash é uma
// impressão digital da senha: dá para conferir se a senha está certa, mas não
// dá para descobrir a senha a partir dele. Mesmo que alguém roube o banco,
// não terá as senhas dos jogadores.
package auth

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"errors"
	"fmt"
	"strings"

	"golang.org/x/crypto/argon2"
)

// Parâmetros recomendados pela OWASP para Argon2id (memória 64 MiB).
const (
	argonTempo     = 3
	argonMemoriaKB = 64 * 1024
	argonThreads   = 2
	argonTamChave  = 32
	argonTamSal    = 16
)

// Limita quantos hashes rodam ao mesmo tempo, para que uma enxurrada de
// logins não consuma toda a memória do servidor (cada hash usa 64 MiB).
var vagasHash = make(chan struct{}, 4)

func GerarHash(senha string) (string, error) {
	sal := make([]byte, argonTamSal)
	if _, err := rand.Read(sal); err != nil {
		return "", err
	}
	vagasHash <- struct{}{}
	chave := argon2.IDKey([]byte(senha), sal, argonTempo, argonMemoriaKB, argonThreads, argonTamChave)
	<-vagasHash
	b64 := base64.RawStdEncoding
	return fmt.Sprintf("$argon2id$v=%d$m=%d,t=%d,p=%d$%s$%s",
		argon2.Version, argonMemoriaKB, argonTempo, argonThreads,
		b64.EncodeToString(sal), b64.EncodeToString(chave)), nil
}

// ConferirSenha diz se a senha corresponde ao hash guardado.
func ConferirSenha(senha, hash string) (bool, error) {
	partes := strings.Split(hash, "$")
	if len(partes) != 6 || partes[1] != "argon2id" {
		return false, errors.New("formato de hash desconhecido")
	}
	var versao int
	if _, err := fmt.Sscanf(partes[2], "v=%d", &versao); err != nil || versao != argon2.Version {
		return false, errors.New("versão de argon2 incompatível")
	}
	var mem uint32
	var tempo uint32
	var thr uint8
	if _, err := fmt.Sscanf(partes[3], "m=%d,t=%d,p=%d", &mem, &tempo, &thr); err != nil {
		return false, err
	}
	b64 := base64.RawStdEncoding
	sal, err := b64.DecodeString(partes[4])
	if err != nil {
		return false, err
	}
	esperado, err := b64.DecodeString(partes[5])
	if err != nil {
		return false, err
	}
	vagasHash <- struct{}{}
	calculado := argon2.IDKey([]byte(senha), sal, tempo, mem, thr, uint32(len(esperado)))
	<-vagasHash
	// Comparação em tempo constante: não revela "quanto" da senha acertou.
	return subtle.ConstantTimeCompare(calculado, esperado) == 1, nil
}
