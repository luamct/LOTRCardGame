# LOTRCardGame

Implementação digital de **The Lord of the Rings: The Card Game** (LCG cooperativo da Fantasy Flight) em **Godot 4.8**, Forward Plus. A engine fica em `~/GameDev/GodotEngine/current` (symlink para a versão em uso). Jogo em 3D com cartas arrastáveis pelo mouse. Atualmente só modo solo (`n_players = 1`).

Cena principal: `res://scenes/scenarios/scenario.tscn`.

**Plano de desenvolvimento em [PLAN.md](PLAN.md)**: milestones, critérios de pronto, princípios de arquitetura e bugs conhecidos. Consulte antes de começar um trabalho e marque os checkboxes ao concluir.

## Autoloads

| Nome | Caminho | Função |
|---|---|---|
| `Debug` | `scenes/global/debug.tscn` | `draw_line` / `draw_sphere` via `ImmediateMesh` |
| `Enums` | `scenes/global/enums.gd` | `Enums.TurnPhase` |
| `CardDatabase` | `scenes/global/card_database.tscn` | Carrega todos os `.tres` de `assets/resources/cards/` no boot; busca por `card_by_name()` |

## Arquitetura

O projeto está no meio da reestruturação do M0 (ver PLAN.md). Existem duas camadas lado a lado:

- **`core/` + `cards/`** — o núcleo de regras novo, testado, sem nós de cena. É onde regra nova entra
- **`scenes/`** — a apresentação antiga, que ainda carrega as próprias regras. Vai virar consumidora de eventos do núcleo, fase por fase

### Núcleo de regras: `core/` e `cards/`

- **`GameState`** (`core/state/`) — o jogo inteiro como dado: jogadores, cartas (`CardState`, com id, zona, exaustão, dano, recursos, progresso), zonas, modificadores, RNG com seed, rodada e fase. `zone(Zone.HAND, 0)` devolve os ids na ordem (índice 0 = topo)
- **`GameEngine`** (`core/engine/`) — aplica as regras. O trabalho é uma fila de tarefas (`Callable`) que roda de forma síncrona até alguma pedir uma `Decision` a um jogador; `submit(player, answer)` valida, grava em `history` e retoma. Cada mudança emite `event_emitted` (`card_moved`, `phase_started`, `threat_changed`…), que a apresentação escuta pra animar
- **`Decision`** (`core/decisions/`) — `ACTION_WINDOW` (passar, jogar carta, ativar habilidade; as opções legais vêm prontas), `SELECT_CARDS`, `CHOOSE_PLAYER`. `ScriptedPlayer` responde em testes
- **Atributos** — sempre `engine.stat(card, &"willpower")`: valor impresso + `Modifier`s ativos (até o fim da fase, da rodada, enquanto em jogo). Nunca ler `definition.willpower` pra regra
- **Salvar/carregar = replay** — `engine.to_save()` guarda seed, cenário, decklists e respostas; `GameEngine.from_save()` reconstrói a partida rodando tudo de novo. Toda aleatoriedade tem que passar por `state.rng`, senão o replay diverge
- **Texto de carta** — um script por carta em `cards/scripts/<nome>.gd` (`CardScripts.file_name("Don't Leave the Path!")` → `dont_leave_the_path.gd`), estendendo `CardScript` e sobrescrevendo só os ganchos usados (`setup`, `get_actions`, `activate`). Prontos: Beravor, Faramir e o setup de Flies and Spiders

### Dados: `scripts/resources/`

Resources tipados, todos editáveis no inspetor:

- **`CardData`** — nome, set, id, tipo, quantidade, encounter set, esfera, traits, único, keywords (`{"doomed": 1, "surge": true}`), custo (-1 = X), `threat_cost` (herói), `threat` e `engagement_cost` (encontro), `quest_points`, vontade, ataque, defesa, `hit_points`, pontos de vitória, texto, sombra
- **`QuestCardData : CardData`** — estágio, `text_a`/`text_b`; os quest points ficam em `quest_points`. `effects_a` só existe pra apresentação antiga
- **`AbilityData`** (modelo antigo, só usado pela apresentação; sai no fim do M0) — tipo (ACTIVATED/RESPONSE/FORCED), fase, `costs`, `targets`, `effects`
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

**Rig da câmera (`player.tscn`)** — `Player/View` é um `Node3D` inclinado +15° em X que contém `Camera3D`, `CardsContainer` (a mão), `DraggingSurface` e `ReadingViewport`. Mover só a `Camera3D` desalinha a mão, que fica parada entre a câmera e o tabuleiro. Para reenquadrar a mesa, mova o `View` e tudo vai junto. A câmera de referência, relativa ao `View`, fica em position `(0, 14.561, -9)` e rotation `(-90, 0, 0)`: enquadra heróis, staging, quest, os dois decks e a mão.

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

Os `.tres` de `assets/resources/cards/` são **gerados, não editados à mão**:

```
~/GameDev/GodotEngine/current/Contents/MacOS/Godot --headless --path . -s tools/generate_cards.gd
```

Fontes: `jsons/Revised Core Set.json` (scrapeado) mais `jsons/Revised Core Set - extras.json` (curado à mão: pontos de vitória, que o scraper não pega, e as 4 cartas de missão, que não estão no JSON). Dado faltando ou errado se corrige no extras, nunca no `.tres`. O gerador preserva os UIDs e é idempotente: rodar duas vezes não muda nada.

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

Não implementado ainda: dano e morte de personagens; avanço de estágio da missão (o progresso é contado em `current_quest_progress` até os quest points do lado B, mas o estágio não avança, a carta não vira pro lado B e não há tokens visuais; `120.tres` ainda tem `type` e `set_` vazios); a maioria dos efeitos no `AbilityController` e em `Card.apply_stats_effect()` é `pass` — só `QUEST_STAT` funciona.

Pontos a conferir quando mexer nessas partes:
- `AbilityController.resolve_ability()` — monta as mensagens de custo não pago, imprime, mas paga e resolve a habilidade mesmo assim
- `Player.remove_resources()` — `paid` decrementa (`paid -= to_pay`) e nunca alcança `cost`, então o `break` não dispara
- `Player.set_threat_level()` soma ao valor existente em vez de atribuir

## Convenções

- Scripts com `class_name` quando são tipo reutilizável; `extends Node` puro nos autoloads
- `@onready` + `%UniqueName` para nós de UI
- Movimento de carta sempre por tween (~0.1s em interação, ~0.3-0.5s em compra/reposição)
- O código escreve **"exaust"** onde o termo oficial do jogo é "exhaust" — mantenha a grafia existente para não quebrar referências, ou renomeie tudo de uma vez
- Mensagens de commit em português, curtas e no presente ("Resolvendo questing", "Física melhor das chips")

## Testes

```
./tools/test.sh            # todos
./tools/test.sh quest      # só arquivos cujo caminho contém "quest"
```

Runner próprio (`tests/runner.gd`), sem GUT/gdUnit4: cada `tests/**/test_*.gd` estende `TestCase`, e cada método `test_*` é um teste, com `before_each()` rodando antes. Um teste falha por assert ou por **qualquer erro da engine** durante ele (capturado por um `Logger`), e um arquivo que não carrega conta como falha. Código de saída diferente de zero quando algo falha.

`GameFixture` (`tests/helpers/`) monta uma partida solo com seed fixa e avança com `advance_to_phase()` / `advance_until()`, respondendo com `ScriptedPlayer` (passa e não compromete ninguém por padrão; enfileire respostas em `game.players[0].answers`). Pra montar uma situação, mexa direto pelo engine (`move_card`, `add_resources`, `add_modifier`).

Antes de dar uma regra como pronta, quebre-a de propósito e confira que algum teste falha.

## Editando cenas e validando sem o editor

Lições de erros reais neste projeto:

- **`Transform3D` no `.tscn` é gravado por linhas**: `Transform3D(linha0, linha1, linha2, origem)`. Já `basis.x/.y/.z` no GDScript são **colunas**. Montar a string à mão a partir das colunas grava a matriz transposta, que é a rotação inversa: foi assim que a câmera passou a olhar pro céu. **Nunca monte transform à mão**: calcule num script e gere a string com `var_to_str()`.
- **Teste o passo que escreve no arquivo, não só a conta.** Um transform certo em runtime pode virar errado na serialização. Leia de volta com `str_to_var()` e avalie num script (`is_position_behind()`, `unproject_position()`) antes de editar a cena.
- **Validação visual**: `~/GameDev/GodotEngine/current/Contents/MacOS/Godot --path . --write-movie <dir>/f.png --fixed-fps 10 --quit-after 60` grava frames. No frame ~58 o jogo já está em Planning, com a mão completa.
- **Inspecionar estado em runtime**: registre um autoload temporário (sonda) no `project.godot` e imprima o que precisar. `--check-only --script` acusa `Identifier not found` falso para autoloads. Depois reverta o `project.godot` e apague o `.gd` e o `.gd.uid` da sonda.
- **Valor estranho numa cena?** `git log -L <linha>,<linha>:<arquivo>` mostra qual commit mexeu nele. Foi assim que o x = -15 da câmera apareceu dentro de um commit sobre física das chips.
- **Câmera e layout**: confirme com render antes de dar como resolvido. Depois de duas tentativas falhas, pare de ajustar valores e isole a etapa que está quebrando.
- macOS não tem `timeout`.
