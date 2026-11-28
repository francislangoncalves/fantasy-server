# Servidor do Fantasy (protótipo)

Servidor do jogo, escrito em Go. Nesta primeira etapa ele já faz:
- conexão criptografada (TLS 1.3, o mesmo cadeado dos sites de banco);
- criação de conta e login com senha protegida por Argon2id;
- limite de tentativas por IP (rate limit) e bloqueio da conta por 15 min após 5 senhas erradas;
- proteção contra replay (cada mensagem tem um número "seq" que precisa sempre aumentar);
- criação de personagem: Guerreiro, Mago e Sacerdote, com atributos definidos só pelo servidor;
- mundo com vários jogadores: o cliente manda só a direção desejada, e o servidor move todos 20x por segundo, validando velocidade, bordas e colisão com casas;
- registro de auditoria no banco (tabela `auditoria`);
- combate autoritativo (v4): ataque básico, 19 skills de Guerreiro, Mago e Sacerdote com mana, recarga,
  conjuração, alcance e linha de visão conferidos no servidor;
- 13 tipos de mob com IA (passivos, agressivos, bandos de lobos, elites e a chefe Rainha Espinhosa com
  golpes avisados no chão), XP, subida de nível até o 20, morte e renascimento no Altar;
- drops, moedas, inventário de 30 espaços, 6 peças de equipamento com raridade e bônus, poções, loja e reparo;
- 4 NPCs, 11 missões em corrente + a diária "Patrulha de Aurora", e grupo de até 5 jogadores;
- tudo salvo no banco ao sair e a cada minuto. Mensagens novas: veja `PROTOCOLO.md`.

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
| `internal/jogo/` | Regras e números do jogo: classes, fórmulas (`balanceamento.go`), skills, mobs, itens e missões. |
| `internal/personagem/` | Criar, listar e escolher personagens (até 3 por conta). |
| `internal/mundo/` | O mapa, o movimento, o combate, a IA dos mobs, itens, missões e grupo. |
| `cliente/` | O jogo em Godot 4 (login, personagens e mapa 3D). |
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

## Testes automáticos

```bash
cd ~/fantasy-server
go test ./...                                   # inclui o simulador de balanceamento
go test -v -run Simulador ./internal/mundo/     # mostra quanto tempo cada classe leva para matar um mob
```

## Nunca compartilhe
`.env` (senha do banco) e a pasta `certs/` (chave do certificado). O `.gitignore` já impede que eles vão para o GitHub.

## Cliente (o jogo)

O executável `FantasyCliente.exe` precisa do arquivo `servidor.crt` na mesma pasta
(é ele que garante que o jogo está falando com o SEU servidor). Para copiá-lo, rode no Ubuntu:

```bash
WINHOME=$(wslpath "$(cmd.exe /c 'echo %USERPROFILE%' 2>/dev/null | tr -d '\r')")
cp ~/fantasy-server/certs/servidor.crt "$WINHOME/Downloads/FantasyCliente/"
```

Controles: WASD ou setas para andar; botão direito + arrastar (ou Q/E) gira a câmera; roda do mouse = zoom;
clique para selecionar (clicar de novo no monstro = atacar); Tab = próximo monstro; F = atacar; 1–6 = skills;
Z/X = poções; T = falar com NPC; I = inventário; K = skills; L = missões; G = grupo; O = opções; Esc = fechar/limpar alvo.
Modelos de personagens: pacote KayKit Adventurers (CC0) — ver cliente/modelos/LICENCAS.md.

Para gerar o .exe de novo (feito pelo Claude): Godot 4.7.2 com os modelos de exportação,
`godot --headless --path cliente --export-release "Windows" ../build/FantasyCliente.exe`.
