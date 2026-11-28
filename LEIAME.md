# Servidor do Fantasy (protótipo)

Servidor do jogo, escrito em Go. Nesta primeira etapa ele já faz:
- conexão criptografada (TLS 1.3, o mesmo cadeado dos sites de banco);
- criação de conta e login com senha protegida por Argon2id;
- limite de tentativas por IP (rate limit) e bloqueio da conta por 15 min após 5 senhas erradas;
- proteção contra replay (cada mensagem tem um número "seq" que precisa sempre aumentar);
- criação de personagem: Guerreiro, Mago e Sacerdote, com atributos definidos só pelo servidor;
- registro de auditoria no banco (tabela `auditoria`).

## O que é cada pasta

| Caminho | O que faz |
|---|---|
| `cmd/servidor/` | O programa principal: liga tudo e espera os jogadores. |
| `cmd/cliente-teste/` | Um "jogo de mentira" para testar login sem precisar do Godot. |
| `internal/config/` | Lê as configurações do arquivo `.env`. |
| `internal/auth/` | Contas: criar, conferir senha (Argon2id), sessões e bloqueio. |
| `internal/banco/` | Conecta no PostgreSQL e cria as tabelas sozinho. |
| `internal/banco/migracoes/` | Os comandos SQL que criam as tabelas. |
| `internal/rede/` | Recebe as conexões TLS e entende as mensagens dos jogadores. |
| `internal/jogo/` | Regras do jogo, como as classes e os atributos iniciais. |
| `internal/personagem/` | Criar, listar e escolher personagens (até 3 por conta). |
| `internal/limite/` | O rate limit ("balde de fichas" por IP). |
| `internal/auditoria/` | Anota eventos importantes (logins, abusos). |
| `scripts/` | Atalhos: gerar certificado, configurar banco, ligar o servidor. |

## Primeira vez

```bash
cd ~/fantasy-server
bash scripts/gerar_certificado.sh
bash scripts/configurar_banco.sh
```

## Ligar o servidor

```bash
cd ~/fantasy-server
bash scripts/rodar.sh
```
Para desligar: `Ctrl+C`.

## Testar (em outra janela do Ubuntu)

```bash
cd ~/fantasy-server
go run ./cmd/cliente-teste registrar heroi senhaforte123
go run ./cmd/cliente-teste entrar heroi senhaforte123
go run ./cmd/cliente-teste classes
go run ./cmd/cliente-teste criar-personagem heroi senhaforte123 Aldric guerreiro
go run ./cmd/cliente-teste personagens heroi senhaforte123
go run ./cmd/cliente-teste jogar heroi senhaforte123 <id>
```

## Nunca compartilhe
`.env` (senha do banco) e a pasta `certs/` (chave do certificado). O `.gitignore` já impede que eles vão para o GitHub.
