# LOTRCardGame

Implementação digital de **The Lord of the Rings: The Card Game** (LCG cooperativo da Fantasy Flight) em **Godot 4.8**, Forward Plus. A engine fica em `~/GameDev/GodotEngine/current` (symlink para a versão em uso). Jogo em 3D com cartas arrastáveis pelo mouse. Atualmente só modo solo (`n_players = 1`).

Cena principal: `res://scenes/scenarios/scenario.tscn`.

## Autoloads

| Nome | Caminho | Função |
|---|---|---|
| `Debug` | `scenes/global/debug.tscn` | `draw_line` / `draw_sphere` via `ImmediateMesh` |
| `Enums` | `scenes/global/enums.gd` | `Enums.TurnPhase` |
| `CardDatabase` | `scenes/global/card_database.tscn` | Carrega todos os `.tres` de `assets/resources/cards/` no boot; busca por `card_by_name()` |

## Arquitetura

### Dados: `scripts/resources/`

Resources tipados, todos editáveis no inspetor:

- **`CardData`** — nome, `set_`, id, tipo, esfera, custo, ameaça, vontade, ataque, defesa, vida, texto, sombra, `abilities`
- **`QuestCardData : CardData`** — adiciona os dois lados da missão (`name_a`/`text_a`/`effects_a` e `_b`)
- **`AbilityData`** — tipo (ACTIVATED/RESPONSE/FORCED), fase, `costs`, `targets`, `effects`
- **`AbilityCostData`** — EXAUST_SELF / EXAUST_CHARACTER / EXAUST_HERO / RESOURCE
- **`AbilityEffectData`** — tipo do efeito, a quem se aplica, duração (END_OF_PHASE / END_OF_ROUND / INSTANT), valor
- **`DeckList`** — parse por regex de decklist em texto no formato RingsDB (`"3x Gandalf (Core Set)"`); linhas 2-4 são heróis, o resto é o deck. O `Nx` é respeitado: a carta entra N vezes. Linhas que não casam com o padrão (em branco, por exemplo) são ignoradas
- **`ScenarioData`** — nome, set, `encounter_sets`, `quest_cards`

### Cenas: `scenes/`

**`scenarios/scenario.gd`** — máquina de estados do turno. Percorre as 7 fases via `enter_phase()`; o botão `%PassButton` avança. Emite `end_of_phase` e `end_of_round`, que cada `Card` assina em `Card.create()` para expirar efeitos temporários. Monta o deck de encontro filtrando `CardDatabase` pelos `encounter_sets` do cenário, respeitando `quantity`.

**`card/card.gd`** — o núcleo (~324 linhas). Dois estados paralelos, não confundir:
- `State` — visual: `REST`, `HIGHLIGHT`, `DRAGGING`, `BATTLEFIELD`, `GRAVEYARD`
- `Zone` — mecânico: `DECK`, `HAND`, `BATTLEFIELD`, `DISCARD`

Criadas por `Card.create(data, zone, scenario, player)`, nunca instanciadas direto. Arraste por raycast contra a camada `dragging_surface`. Exaurir = girar 90° em Y. A arte vem do scan PNG carregado direto como `albedo_texture` (surface 2 = frente, surface 1 = verso, só em cartas de missão).

**`player/player.gd`** — mão em leque: `cards_height_curve` e `cards_rotation_curve` posicionam cada carta pela posição relativa; acima de 6 cartas elas se apertam. Também: recursos por esfera, nível de ameaça, seleção para a missão.

**`player/reading_viewport.gd`** — ao passar o mouse, mostra uma cópia ampliada da carta para leitura, com X ajustado por `x_position_curve` para não sair da tela.

**`scenarios/play_area.gd`** — `@tool`, desenha um plano transparente e reposiciona cartas em linha com tween. Usado por heróis, aliados e área de preparação.

**`abilities/ability_controller.gd`** — valida custos, paga, resolve efeitos.

### Camadas de física 3D

1. `board` · 2. `cards` · 3. `tokens` · 4. `drop_to_play` · 5. `dragging_surface`

## Setup local

As texturas 4K do tabuleiro (`assets/textures/floor_tiles_4k/`) ficam **fora do git** por causa do tamanho (~47 MB). Os `.png.import` são versionados, os `.png` não. Para ter o relevo do tabuleiro, copie os dois PNGs de `~/GameDev/Assets/Textures/floor_tiles_4k/`:

```
cp ~/GameDev/Assets/Textures/floor_tiles_4k/floor_tiles_06_{nor_gl,rough}_4k.png assets/textures/floor_tiles_4k/
```

Sem eles o jogo roda, mas o `board.tscn` acusa textura faltando e o tabuleiro fica sem normal/roughness map.

## Regras do jogo

`rules/` tem o rulebook oficial em PDF e **`rules/RULES.md`**, um resumo consultável com as 7 fases, glossário e um mapa de regra → código com as divergências conhecidas. Consulte antes de mexer em lógica de fase, combate ou ameaça.

## Base de cartas: `assets/database/`

Revised Core Set completo (122 cartas): JSONs scrapeados, scans em alta de duas fontes (`raw/CardGame.Tools/`, `raw/RingsDB/`, finalizados em `final/`), `download_scans.py` e `scrapper.py`. O PDF das regras fica em `rules/`.

`scenes/script_runners/create_resources.gd` converte o JSON em `.tres` por carta. É um script runner: roda a cena, grava os arquivos e sai. Pula os ids 12, 14, 119 e 120, editados à mão — **rodar de novo não os sobrescreve, mas cuidado ao mudar essa lista**.

Montados: deck `leadership.tres` (Aragorn/Théodred/Glóin) e cenário `Passage Through Mirkwood`.

Os scans são versionados: ~480 MB em `assets/`, e o `.git` também passa de 480 MB.

## Estado atual

| Fase | Estado |
|---|---|
| Resource | distribui recursos e spawna chips físicas (`RigidBody3D`) |
| Planning | jogar aliados pagando custo por esfera |
| Quest | selecionar personagens, somar vontade, comparar com ameaça, exaurir |
| Travel / Encounter / Combat | `pass` — só avançam de fase |
| Refresh | endireita as cartas; falta reduzir ameaça e comprar carta |

Não implementado ainda: dano e morte de personagens; progresso de missão (é calculado mas não aplicado, e o deck não vira para o lado B); a maioria dos efeitos no `AbilityController` e em `Card.apply_stats_effect()` é `pass` — só `QUEST_STAT` funciona.

Pontos a conferir quando mexer nessas partes:
- `Scenario.resolve_questing()` — os ramos do `if` parecem trocados: progresso positivo cai num `pass`, e o negativo é que soma ameaça
- `AbilityController.resolve_ability()` — monta as mensagens de custo não pago, imprime, mas paga e resolve a habilidade mesmo assim
- `Player.remove_resources()` — `paid` decrementa (`paid -= to_pay`) e nunca alcança `cost`, então o `break` não dispara
- `Player.set_threat_level()` soma ao valor existente em vez de atribuir

## Convenções

- Scripts com `class_name` quando são tipo reutilizável; `extends Node` puro nos autoloads
- `@onready` + `%UniqueName` para nós de UI
- Movimento de carta sempre por tween (~0.1s em interação, ~0.3-0.5s em compra/reposição)
- O código escreve **"exaust"** onde o termo oficial do jogo é "exhaust" — mantenha a grafia existente para não quebrar referências, ou renomeie tudo de uma vez
- `scripts/resources/quest_effect _data.gd` tem um espaço no nome do arquivo
- Mensagens de commit em português, curtas e no presente ("Resolvendo questing", "Física melhor das chips")
