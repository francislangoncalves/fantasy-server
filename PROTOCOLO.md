# Protocolo do jogo (v4: combate, mobs, itens, missões e grupo)

Cada mensagem é uma linha JSON sobre TLS 1.3. Toda mensagem do cliente tem
`seq` crescente. Pedidos recebem uma `Resposta` com o mesmo `seq` e `tipo`,
`ok` e, se der errado, `erro` (texto para mostrar ao jogador).

IDs: jogadores têm id **positivo** (id do personagem); mobs têm id **negativo**.

## Cliente → servidor (depois de `escolher_personagem`)

| tipo | campos | o que faz |
|---|---|---|
| `mover` | `dx`, `dz` | igual a antes; andar cancela conjuração |
| `atacar` | `alvo` (int; 0 = parar) | liga o ataque básico automático no alvo |
| `usar_skill` | `skill` (string), `alvo` (int; 0 = sem alvo / em si) | usa skill; skills de aliado sem alvo válido vão em você |
| `melhorar_skill` | `skill` | gasta 1 ponto de skill (grau até 5) |
| `usar_item` | `slot` (0–29) | usa poção |
| `equipar` | `slot` (0–29) | equipa item do inventário |
| `desequipar` | `equip` (`arma`,`elmo`,`tronco`,`botas`,`anel`,`amuleto`) | volta para o inventário |
| `descartar` | `slot` | joga o item fora |
| `falar_npc` | `npc` (id) | precisa estar a até 4 m; resposta traz `dados` (abaixo) |
| `aceitar_missao` | `missao` (int), `npc` | |
| `entregar_missao` | `missao` (int), `npc` | |
| `abandonar_missao` | `missao` (int) | |
| `comprar` | `npc`, `item` (id da base), `qtd` | só na loja do NPC |
| `reparar` | `npc` (`borin`) | conserta todo o equipamento |
| `renascer` | — | só morto; volta no Altar de Aurora com 50% |
| `grupo_convidar` | `nome` | convida jogador pelo nome |
| `grupo_aceitar` | — | aceita o último convite |
| `grupo_sair` | — | sai do grupo |
| `ficha` | — | pede a ficha completa de novo |

Resposta de `falar_npc`, campo `dados`:
```json
{"npc":{"id":"tessa","nome":"Guarda Tessa","fala":"..."},
 "disponiveis":[{"id":2,"nome":"Primeiro Golpe","texto":"...","nivel":1,"objetivos":["Derrotar 5 Coelho-de-Musgo"],"xp":60,"ouro":20,"itens":["..."]}],
 "entregaveis":[{"id":1,"nome":"Despertar em Aurora"}],
 "loja":[{"item":"pocao_vida","nome":"Poção Menor de Vida","preco":10}],
 "repara":false}
```

## Servidor → cliente

### `estado` (10 vezes por segundo; só o que está a até 60 m)
```json
{"tipo":"estado","tick":120,
 "jogadores":[{"id":7,"nome":"Aldric","classe":"guerreiro","nivel":3,"x":1.2,"z":-3,"r":0.5,
               "hp":180,"hp_max":180,"morto":false}],
 "mobs":[{"id":-12,"t":"coelho","n":"Coelho-de-Musgo","nv":1,"cat":"normal",
          "x":50.1,"z":3.2,"r":1.1,"hp":40,"hp_max":58,"morto":false}],
 "ev":[ ...eventos... ],
 "eu":{"hp":150,"hp_max":150,"mp":30,"mp_max":30,"nivel":1,"xp":10,"xp_prox":100,
       "ouro":0,"morto":false,"alvo":-12,"pontos":0,
       "conj":{"skill":"seta_arcana","resta":0.6,"dur":1.2},
       "rec":{"golpe_firme":2.4},"gcd":0.3,"pocao":0,
       "efeitos":[{"t":"lento","resta":2.1}]}}
```
`conj` só aparece conjurando. `rec` só traz skills em recarga (segundos restantes).
Mob morto continua na lista com `morto:true` por ~2 s (para animar a morte) e depois some.

### Eventos (`ev`)
| `t` | campos | uso no cliente |
|---|---|---|
| `dano` | `de`, `para`, `v`, `crit`, `skill` (vazio = ataque básico) | número flutuante, animação de golpe |
| `cura` | `de`, `para`, `v`, `crit`, `skill` | número verde |
| `absorve` | `para`, `v` | número cinza (escudo) |
| `conj` | `id`, `skill`, `dur` | começa animação de conjurar |
| `cancela` | `id` | conjuração interrompida |
| `skill` | `id`, `skill`, `alvo`, `x`, `z` | skill executada (efeito visual em x,z) |
| `teleporte` | `id`, `x`, `z` | Investida / Passo Etéreo: pule a interpolação |
| `aviso` | `forma` (`circulo`/`linha`), `x`, `z`, `raio`, `x2`, `z2`, `largura`, `dur` | marca vermelha no chão antes do golpe de elite/chefe |
| `area` | `skill`, `x`, `z`, `raio`, `dur` | círculo de cura no chão |
| `morte` | `id` | jogador ou mob morreu |
| `renasce` | `id` | |
| `nivel` | `id`, `nivel` | efeito de subir de nível |

### `ficha` (ao entrar e sempre que algo muda)
```json
{"tipo":"ficha",
 "atributos":{"hp_max":150,"mp_max":30,"ataque":14,"magia":2,"defesa":12,"critico":5},
 "pontos":0,"titulo":"",
 "skills":[{"id":"golpe_firme","nome":"Golpe Firme","nivel":1,"rank":1,"passiva":false,
            "mp":6,"recarga":4,"conj":0,"alcance":2.5,"desc":"...","liberada":true}],
 "inventario":[null,{"b":"pocao_vida","nome":"Poção Menor de Vida","tipo":"consumivel","q":5}, ...30 posições],
 "equip":{"arma":{"b":"arma_guerreiro","nome":"Espada Incomum","tipo":"equip","slot":"arma",
                  "n":2,"r":1,"bo":{"ataque":4.5},"d":100,"atq":6.4}},
 "missoes":[{"id":2,"nome":"Primeiro Golpe","npc_entrega":"tessa","completa":false,
             "obj":[{"texto":"Derrotar Coelho-de-Musgo","atual":3,"qtd":5}]}],
 "concluidas":[1]}
```
Raridade `r`: 0 Comum (branco), 1 Incomum (verde), 2 Raro (azul), 3 Épico (roxo).
Durabilidade `d`: 0–100; com 0 o item não dá atributos.

### Outras
- `{"tipo":"msg","texto":"+16 XP","cor":"xp"}` — cores: `xp`, `item`, `ouro`, `erro`, `sistema`, `missao`.
- `{"tipo":"grupo","lider":7,"membros":[{"id":7,"nome":"Aldric","classe":"guerreiro","nivel":3,"hp":150,"hp_max":150}]}` (lista vazia = sem grupo).
- `{"tipo":"convite_grupo","de":"Aldric"}`

## Mapa (na resposta de `escolher_personagem`)
Agora `limite` = 120 e o objeto traz também:
```json
"zonas":[{"id":"vila","nome":"Vila de Aurora","x":0,"z":0,"l":72,"p":72,"cor":"#7fb069"}],
"npcs":[{"id":"mirela","nome":"Anciã Mirela","x":-3,"z":2,"papel":"Líder da vila"}],
"altar":{"x":0,"z":-18}
```
Novos tipos de obstáculo: `cerca` (muro da vila, com portões), `ruina`, `altar`, `boneco` não é obstáculo (é mob).
