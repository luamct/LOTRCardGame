# LOTRCardGame

Implementação digital de **The Lord of the Rings: The Card Game** (LCG cooperativo da Fantasy Flight) em **Godot 4.8**, Forward Plus. A engine se chama pelo comando `godot` no PATH, que em cada máquina aponta pra versão em uso. Jogo em 3D com cartas arrastáveis pelo mouse. O núcleo de regras suporta N jogadores; cada jogador tem o próprio board na mesa, lado a lado, e a partida roda em rede (ENet).

Cena principal: `res://scenes/menu/main_menu.tscn`, o menu. A mesa solo é `res://scenes/scenarios/scenario.tscn` (`godot --path . res://scenes/scenarios/scenario.tscn`) e a partida em rede, `res://scenes/lobby/lobby.tscn` (`godot --path . res://scenes/lobby/lobby.tscn`). Opções da mesa ou do lobby depois de `--` pulam o menu (`LaunchArgs`).

**Plano de desenvolvimento em [PLAN.md](PLAN.md)**: milestones, critérios de pronto, princípios de arquitetura e bugs conhecidos. Consulte antes de começar um trabalho e marque os checkboxes ao concluir.

Versões em HTML em `docs/`:
- `docs/plano.html` é **gerado** de PLAN.md: rode `python3 tools/build_plan_html.py` sempre que editar o PLAN.md, e nunca edite o HTML
- A seção **Cartas** do `docs/plano.html` vem de `cards/catalog.json` (editado à mão: dificuldade 0-3, tags e nota de cada carta; cada tag diz se o engine já oferece aquilo) mais `tools/plan_cards.py`, que calcula o status pelos scripts em `cards/scripts/`. Ao implementar uma carta, ou uma peça de engine marcada como `"pronto": false`, atualize o catálogo e rode o gerador
- `docs/arquitetura.html` é escrito à mão (diagramas da conversa núcleo ↔ mesa, pastas, eventos, decisões, dados). Atualize junto quando mudar a forma da arquitetura: eventos, tipos de decisão, pastas, API de `CardScript`

## Como trabalhar neste projeto

Preferências do usuário. As novas, quando forem sobre este projeto, entram aqui, e não na memória da máquina, pra valerem em qualquer lugar.

- **Commit e push sem perguntar**, e sem oferecer no fim: perguntar a cada passo só interrompe. Mas só em marcos (fim de uma sessão de trabalho, feature maior), pra que o histórico marque marcos de verdade; ajuste pequeno acumula até o próximo, e na dúvida também. O push vai direto na `main`, sem PR, porque só o usuário trabalha no repositório. De uma worktree: `git fetch`, conferir que a `main` remota não divergiu e `git push origin HEAD:main`, sem empurrar a branch da worktree. Reescrever histórico, force push e apagar branch continuam pedindo confirmação
- **Evitar abrir a janela do jogo**: no macOS ela rouba o foco e atrapalha quem está digitando, inclusive com `--write-movie ... -- windowed`. Regra, script de carta, bot e replay se validam em headless (`./tools/test.sh`, `tools/bot_games.gd`). Janela só pra mudança visual de verdade (câmera, layout, animação, UI); aí abrir direto, sem perguntar nem avisar, juntando as checagens pra abrir o mínimo de vezes. `open -g`, `WINDOW_FLAG_NO_FOCUS` e `LSBackgroundOnly` não resolvem (testado em 13/12/2026); uma dylib que anula `activateIgnoringOtherApps` funcionou, mas foi descartada por ser complexa demais

## Autoloads

| Nome | Caminho | Função |
|---|---|---|
| `Debug` | `scenes/global/debug.tscn` | `draw_line` / `draw_sphere` via `ImmediateMesh`; liga a tela cheia, a menos que o jogo rode com `-- windowed` |
| `Enums` | `scenes/global/enums.gd` | `Enums.TurnPhase` |
| `CardDatabase` | `scenes/global/card_database.tscn` | Carrega todos os `.tres` de `assets/resources/cards/` no boot; busca por `card_by_name()` |
| `Net` | `net/net_session.gd` | A partida em rede desta máquina (`NetSession`); sobrevive aos recarregamentos da cena. Fora de uma partida em rede, parado |

## Arquitetura

Duas camadas, com fronteira rígida:

- **`core/` + `cards/`** — o núcleo de regras, testado, sem nós de cena. **Toda regra mora aqui**
- **`scenes/`** — a apresentação: escuta os eventos do núcleo e anima; transforma clique e arraste em respostas a decisões. Não decide regra nenhuma
- **`net/`** — a rede: leva respostas e saves entre máquinas. Também não decide regra

### Núcleo de regras: `core/` e `cards/`

- **`GameState`** (`core/state/`) — o jogo inteiro como dado: jogadores, cartas (`CardState`, com id, zona, exaustão, dano, recursos, progresso), zonas, modificadores, RNG com seed, rodada e fase. `zone(Zone.HAND, 0)` devolve os ids na ordem (índice 0 = topo)
- **`GameEngine`** (`core/engine/`) — aplica as regras. O trabalho é uma fila de tarefas (`Callable`) que roda de forma síncrona até alguma pedir uma `Decision` a um jogador; `submit(player, answer)` valida, grava em `history` e retoma. `later(task)` agenda logo depois da tarefa atual, na ordem em que foi chamado; `ask()` também é adiado, então código depois dele roda antes da resposta. **Passos simultâneos** (`in_parallel(tarefa)`: mulligan, comprometer, engajamento opcional, ataques e todas as janelas de ação) dão a cada jogador uma fila própria (`Track`) que para nas decisões dele: várias decisões ficam abertas juntas (`pendings()`, `pending_for(jogador)`; `pending` é a primeira em ordem de turno) e as respostas entram na ordem em que chegam. O que um jogador faz atualiza as opções abertas dos outros (`Decision.refresh`, `version`); uma decisão pedida a outro jogador dentro da fila de alguém (uma resposta) segura as demais até ser respondida. Cada decisão tem um `id`, e o histórico guarda `kind` e o `block` (passo simultâneo) de cada resposta. Cada mudança emite `event_emitted` (`card_moved`, `phase_started`, `damage_changed`…), que a apresentação escuta pra animar. As regras de cada parte do turno ficam em módulos com referência fraca ao engine: `QuestRules` (estágios, comprometer, staging, resolução, viagem), `EncounterRules` (engajamento) e `CombatRules` (sombras, ataques)
- **`Decision`** (`core/decisions/`) — `ACTION_WINDOW` (passar, jogar carta, ativar habilidade; as opções legais vêm prontas), `SELECT_CARDS`, `CHOOSE_PLAYER`, `CHOOSE_OPTION` (uma string entre `options`). Cada decisão tem `kind` (`commit`, `defend`, `travel`, `mulligan`, `response`...) e `context` (ids que a UI pode mostrar). Os helpers `engine.select_cards()` / `choose_option()` respondem sozinhos quando só há uma resposta possível. `ScriptedPlayer` responde em testes; `BotPlayer` joga com heurística (e uma fração aleatória opcional)
- **Zonas em jogo** — `PLAY_AREA`, `ENGAGED`, `STAGING_AREA`, `ACTIVE_LOCATION`, `QUEST`, `ATTACHED` (`attached_to` = hospedeiro) e `SHADOW` (virada pra baixo, presa ao inimigo). Sair delas zera a carta e descarta anexos e sombras. Zonas de jogador usam o `controller` da carta
- **Cartas implementadas** — uma carta entra no baralho se tem script (`is_implemented()`) ou se não tem texto além de keywords. As demais ficam em `engine.excluded_cards`
- **`GameLog`** (`core/log/`) — `GameLog.describe(state, event)` vira uma linha de texto; usado pelo log da mesa e por `tools/bot_games.gd ... log`
- **Combate** — `CombatRules.possible_defenders` (inclui Sentinel de outros jogadores e respeita `prevents(&"defend")`), `possible_attackers`/`attack_targets` (Ranged ataca inimigo engajado com outro; `attacks_into_staging` deixa atacar a staging sozinho), `player_attack` (também usado pelo Quick Strike), `extra_attack` e `deal_extra_shadow` (Wolf Rider, Massing at Night). Com Stand Together (`PlayerState.used_this_phase`) a defesa soma vários defensores. O alvo do ataque fica em `state.attack_target` enquanto a força é contada (Blade of Gondolin, Dúnhere). Uma carta de jogador virada na área de engajados é um inimigo (`CardState.is_orc_guard`, Tower Gate), com `GameEngine.ORC_GUARD`; uma carta de encontro no topo do deck de um jogador é descartada no lugar da compra (Iron Shackles)
- **Atributos** — sempre `engine.stat(card, &"willpower")`: valor impresso + `Modifier`s ativos (até o fim da fase, da rodada, enquanto em jogo). Nunca ler `definition.willpower` pra regra. Traços, do mesmo jeito: `engine.has_trait(card, "Gondor")` soma aos impressos os que cartas em jogo dão (`grants_trait`, Steward of Gondor). Pra um evento proibir algo por um tempo ("esse inimigo não ataca nesta fase"), use `engine.add_prevention(card, &"attack", duração)`: o efeito vira um `Modifier` com prazo, e `engine.prevents()` passa a respeitar
- **Salvar/carregar = replay** — `engine.to_save()` guarda seed, cenário, decklists e respostas; `GameEngine.from_save()` reconstrói a partida rodando tudo de novo. Toda aleatoriedade tem que passar por `state.rng`, senão o replay diverge
- **Desfazer = replay com menos respostas** — `engine.undo_save(player)` tira a última resposta do jogador (pulando as que a mesa deu sozinha, `submit(..., auto = true)`) e o que veio depois, menos as respostas dos outros no mesmo passo simultâneo; `GameEngine.from_save(save, true)` reconstrói tolerante, pulando as que não cabem mais. `phase_start_point(player)` diz quantas respostas manter pra voltar ao início da fase, e `engine.rewound(count)` reconstrói. `UndoStack` guarda o que o refazer devolve, enquanto ninguém escolher nada. `GameState.snapshot()` é o estado inteiro como dado canônico (`snapshot_hash()`). Scripts de carta são instâncias únicas compartilhadas por todas as partidas, então **não podem ter `var`**: memória de carta vai pro `CardState`/`GameState`. Os testes de `tests/core/test_undo.gd` quebram se uma carta violar isso ou sortear fora do `state.rng`
- **Texto de carta** — um script por carta em `cards/scripts/<nome>.gd` (`CardScripts.file_name("Don't Leave the Path!")` → `dont_leave_the_path.gd`), estendendo `CardScript` e sobrescrevendo só os ganchos usados. Ganchos de carta de jogador (`can_play`, `play`, `attach_targets`, `get_actions`, `activate`, `responds_to`/`respond`, `after_enter_play`; ação que qualquer jogador pode usar, como a da Éowyn, sobrescreve `get_actions_for`/`activate_by`, que recebem quem age), de encontro e missão (`setup`, `when_revealed`, `shadow`, `can_travel`, `after_travel`, `after_engaged`, `when_attacks`, `after_attacks`, `on_defeated`) e de qualquer carta em jogo (`modify_stat`, `grants_trait`, `prevents`, `on_trigger`, `end_of_round`, `before_refresh`, `after_card_left_play`). Os ganchos `after_*` são do texto da própria carta. Pra reagir ao que acontece com outras, use **`engine.trigger(nome, contexto)`**: roda as reações obrigatórias (`on_trigger`) das cartas em jogo e depois oferece respostas (`responds_to`/`respond`) da mão e das cartas em jogo de cada jogador. Da mão, a resposta é jogada como evento, pagando o custo, a menos que `enters_play_as_response()` diga que ela entra em jogo de graça (Brok Ironfist). Gatilhos: `damaged`, `defender_declared`, `attack_destroyed` (um ataque dos jogadores destruiu o inimigo, com os atacantes), `quest_failed` (a missão falhou), `destroyed`, `left_play`, `traveled`, `shadow_dealt`, `revealed`, `when_revealed`, `shadow` (lista e contexto em `GameEngine.trigger`). Se nenhuma carta responde, nada é perguntado. Todas as 122 cartas do core set funcionam, inclusive as de encontro dos outros dois cenários (cujas missões ainda não existem). Ganchos de regra própria: `valid_payment` (Thicket of Spears, pagar com 3 heróis), `discard_destination` (vai pra outro lugar em vez do descarte: Banks of the Anduin, objetivos), `must_travel_to` (The East Bight), `attacks_into_staging` (Dúnhere). Ajudantes compartilhados em `cards/attachments.gd`, `cards/encounter.gd` e `cards/objectives.gd` (objetivos: pegar com ação, anexar, voltar pra staging; Guarded fica em `QuestRules._guard`/`is_guarded`)

### Rede: `net/`

Host autoritativo, clientes por replay. Dois caminhos até o host: **online**, pelo relay (o padrão do lobby: o host recebe um código de sala de 4 letras e os outros entram com ele, sem porta aberta nem VPN), ou **direto**, por ENet no IP e porta do host. Só o engine do host decide: ele aceita cada resposta (da própria mesa ou de um cliente) e a manda a todos com o `snapshot_hash()` do estado. O cliente guarda uma **cópia** da partida, montada do save do host e levada adiante repetindo as respostas aceitas; o hash de cada resposta detecta dessincronização (log "Desync (rodada, fase): …") e o cliente pede o save de novo. Não passa evento pela rede: a mesa de cada máquina escuta o próprio engine.

- **`NetHost`** / **`NetClient`** — o protocolo, sem sockets (mensagens saem por um `Callable` `send` e entram por `receive`), testado em memória por `tests/helpers/net_table.gd`. Mensagens: `hello` (com `protocol` e `rules`), `deck`, `ready`, `answer` (com `decision`, o `id` da decisão respondida, pra recusar resposta atrasada sem recusar as simultâneas), `undo` (`undo`/`phase`/`redo`), `resync`, `new_game`; o host manda `seats`, `game` (save + hash + rótulo), `answer`, `refused`, `note`
- **Mesma versão**: as duas máquinas só repetem as respostas no mesmo jogo se tiverem as mesmas regras. `RulesVersion.fingerprint()` é um hash dos `.gd` de `core/`, `cards/`, `net/` (menos o relay) e `scripts/resources/` e dos `.tres` de `assets/resources/`, tirado uma vez por processo, então um processo aberto antes de uma mudança fica com a versão velha. O `hello` leva esse hash, e o host recusa de vez quem chega com outro, dizendo as duas versões; o lobby mostra a local ("Rules version"). Mudou o protocolo, sobe `NetHost.PROTOCOL`
- **Um save pra tudo**: começar, entrar atrasado, reconectar, desfazer/refazer (feitos no host, que reconstrói e manda a todos; o log diz quem), ressincronizar e jogo novo são a mesma mensagem `game`
- **Assento é do nome**: quem cai tenta de novo sozinho a cada `retry_seconds`; quem reinicia o jogo e entra com o mesmo nome toma o assento, mesmo antes de a conexão velha expirar
- **`NetSession`** (autoload `Net`) — o transporte. Direto (`host_game`/`join_game`): o ENet (`ENetMultiplayerPeer`, porta padrão 7777) e duas RPCs (`_to_host`, `_to_client`). Online (`host_online`/`join_online`, sinal `room_opened(code)`): um `RelayLink` ao relay. Nos testes, duas sessões vivem no mesmo processo, cada uma sob um nó com seu próprio `SceneMultiplayer` (`tree.set_multiplayer(api, caminho)`)
- **Relay** (`net/relay/`) — `RelayServer` guarda salas na memória e só repassa mensagens entre o host de cada sala e seus convidados (frames `var_to_bytes` de dicionários com `op`); não sabe nada do jogo, então regra ou carta nova não pede deploy. Um convidado pode entrar antes do host e espera na sala; o host que volta pedindo o mesmo código (o lobby lembra o último em `user://network.cfg`) recebe a sala e os convidados de volta. `RelayLink` é o lado de cada máquina. Está no Fly.io como `lotr-relay` (`wss://lotr-relay.fly.dev`, `NetSession.RELAY_URL`), uma máquina só em `iad` (o Fly não cria mais em São Paulo), dormindo quando ninguém joga. Deploy: `fly deploy net/relay --remote-only --ha=false` (a imagem roda o Godot oficial sobre os dois scripts, sem o jogo). Local: `godot --headless --path . -s net/relay/relay_main.gd -- port=8916`
- **Esconder** é da apresentação: mão e deck dos outros e cartas viradas não aparecem na mesa nem no log (`GameLog.describe(state, evento, viewer)`). A cópia do cliente tem a seed, então um cliente modificado poderia ver tudo; num jogo cooperativo entre amigos, aceito

### Dados: `scripts/resources/`

Resources tipados, todos editáveis no inspetor:

- **`CardData`** — nome, set, id, tipo, quantidade, encounter set, esfera, traits, único, keywords (`{"doomed": 1, "surge": true}`), custo (-1 = X), `threat_cost` (herói), `threat` e `engagement_cost` (encontro), `quest_points`, vontade, ataque, defesa, `hit_points`, pontos de vitória, texto, sombra
- **`QuestCardData : CardData`** — estágio, `text_a`/`text_b`; os quest points ficam em `quest_points`. O que a carta faz fica no script dela
- **`DeckList`** — parse por regex de decklist em texto no formato RingsDB (`"3x Gandalf (Core Set)"`); linhas 2-4 são heróis, o resto é o deck. O `Nx` é respeitado: a carta entra N vezes. Linhas que não casam com o padrão (em branco, por exemplo) são ignoradas
- **`ScenarioData`** — nome, set, `encounter_sets`, `quest_cards`

### Cenas: `scenes/`

**`menu/main_menu.gd`** (`MainMenu`) — a primeira tela: Continue (a última partida solo, com a rodada e a fase), Solo game, Online lobby, Load a save… e Quit. `MainMenu.open(tree)` é a volta da mesa e do lobby: sai também da partida em rede. **`global/launch_args.gd`** (`LaunchArgs`) diz pra que cena vão as opções da linha de comando: `host`/`join`/`name`/`direct`… abrem o lobby; `seed`/`players`/`deck`/`load`, a mesa; `windowed` sozinho, o menu. Elas valem só pro começo: depois de um clique no menu, ou da volta a ele, estão gastas (`spent`), senão "Solo game" abriria de novo o `load=`. **`scenarios/saved_game.gd`** (`SavedGame`) lê, valida e grava os saves; um jogo solo novo pelo menu copia antes `last_game.save` pra `previous_game.save`. Só partida de um jogador se abre pelo menu. A partida em rede também grava em `last_game.save`, por cima da solo.

**`scenarios/scenario.gd`** — raiz fina da apresentação: guarda o `GameEngine` (seed aleatória impressa no console, fixa pelo export `seed` ou por `-- seed=<n>`; `-- players=<n>` senta mais jogadores, respondidos por quem chamar `answer`), os nós da cena e liga três ajudantes. Os pontos de entrada que cartas e ferramentas chamam (`on_card_clicked`, `answer`, `submit`, `undo`, `redo`, `new_game`, `is_settled`, `audit_table`) só repassam. `Scenario.local_player` (estático) é o jogador desta mesa: 0 sozinho, o assento numa partida em rede. Numa partida em rede (`Net.in_game`) o engine é o do `Net`: respostas, desfazer e jogo novo vão pelo `Net`, e quando ele troca o engine (`game_ready`) a cena recarrega e se monta do estado, como no desfazer.

**`scenarios/table_view.gd`** (`TableView`) — enfileira os eventos e os aplica em `_process` no ritmo da animação: cada handler devolve quanto esperar antes do próximo (compra 0.2s, início de fase 0.4s, revelação 0.5s). O ritmo usa o `delta` acumulado, não o relógio, para funcionar com `--write-movie`. Onde cada carta aparece é decidido num lugar só, `spot()`, usado ao reproduzir eventos (`place`), ao remontar a mesa (`rebuild`) e ao auditar (`audit`). Zona ou visual novo entra ali, uma vez.

**Ataques e números** — o atacante avança até o alvo e volta (`Card.lunge`, chamado por `TableView._strike` em `attack_resolved` e `player_attack`; vários atacantes batem um logo depois do outro), e dano, cura e "Blocked" sobem da carta e somem (`Card.pop_text`, um nó da cena, pra sobreviver à carta destruída).

**`scenarios/table_sounds.gd`** (`TableSounds`) — os efeitos sonoros curtos, tocados pela `TableView` ao mostrar cada evento. Os `.wav` de `assets/audio/` são **gerados**: mude a receita em `tools/generate_sounds.py` e rode `python3 tools/generate_sounds.py`. **M** liga e desliga, guardado em `user://settings.cfg`.

**`scenarios/local_controller.gd`** (`LocalController`) — o **controlador local**: mostra a decisão aberta do jogador local (`show_current`, chamado a cada resposta de qualquer um; a mesma decisão continua como está, com as cartas já escolhidas), ou "Waiting for <nomes>: …" na caixa de ação, sem botão. Janelas de ação são passadas sozinhas, menos nas paradas (`STOPS`: Planning, depois do staging, com as sombras na mesa), inclusive as que a Rules Reference acrescenta ao livro (a de abertura da missão, `quest_start`, antes de comprometer, onde o Sneak Attack põe um aliado que ainda pode questar, e a entre engajamento opcional e testes de engajamento); **Ctrl/Cmd** sozinho liga o controle total (`full_control`, que para em todas) e **Shift+Espaço** passa tudo até o fim da fase. Ao chegar em `decision_requested` (só quando a mesa alcançou o engine, `TableView.show_current_decision`: em rede as respostas dos outros adiantam o engine enquanto a mesa ainda anima), mostra o prompt e o botão (PASS/CONFIRM/NONE) na caixa de ação acima das fases (`ui.show_action`). `SELECT_CARDS` com todas as opções na mesa ou na mão se responde clicando nelas onde estão (`on_card_clicked`; na mão, `takes_click` faz o clique numa opção escolher em vez de arrastar); com opções que a mesa não mostra (deck, descarte, baralho de encontro) abre o picker de imagens. Escolha de uma carta só (`max_count` 1) é respondida no próprio clique, na mesa e no picker, sem CONFIRM (o botão só aparece como NONE, se não escolher nada for permitido): com o desfazer, a regra é pedir confirmação só quando a escolha é de várias cartas. `CHOOSE_OPTION` vira botões, e `CHOOSE_PLAYER` também, um por jogador com o nome dele (`player_labels`): a mesa só responde sozinha uma janela de ação, passando (`audit()` acusa qualquer outra resposta `auto`). **Prévia do combate**: enquanto se decide um ataque, o inimigo dele dá um passo à frente na fileira (`Card.set_fighting`) e a caixa de ação diz como acabaria (`ui.show_outcome`), com o defensor sob o mouse (`card_hovered`) ou com os atacantes já escolhidos; a conta é do núcleo (`CombatRules.preview_defense`/`preview_attack`) e não inclui a sombra, que a caixa anuncia como "+ shadow". Clicar numa carta com mais de uma ação pergunta qual. Soltar carta da mão na mesa (`on_card_dropped_to_play`) só envia a jogada se ela estiver nas opções legais. **Pagamento**: enquanto a carta arrastada está sobre a mesa, as fichas que ela gastaria sobem com contorno branco (`ResourceToken.mark`), no pagamento que o engine põe primeiro (`engine.payment_options`: o que deixa mais cartas da mão pagáveis, depois o que menos gasta das esferas que a mão pede); o botão direito mostra o próximo, e a caixa de ação diz qual é. Fichas clicadas antes de arrastar ficam escolhidas (contorno ciano, `LocalController.coin_clicked`) e todo pagamento as gasta. A jogada vai com `payment`, e as fichas marcadas são as que somem (`ResourceComponent.tokens_to_spend`; cada ficha tem uma vaga fixa na fileira, `slot`). Sem `payment`, o engine paga com o primeiro da lista (o bot). Janelas de ação sem nada além de passar são respondidas sozinhas. Cartas que respondem à decisão atual (na mesa, ou jogáveis da mão) ganham um brilho na cor da decisão (`Card.set_selectable`), mais fraco e pulsando; as escolhidas, ciano, forte e firme (`set_selected`). O brilho é o `card/highlight.gdshader`, num plano maior que a carta, logo abaixo da face, no molde do MTG Arena: uma faixa sólida e nítida rente à borda arredondada (com espessura mínima em pixels, pra carta pequena na mesa ainda mostrar) e um clarão curto e pálido por fora, que pulsa na carta clicável; `intensity` e `seed` por instância, pra que uma fileira de escolhas não pulse junta. A cópia ampliada do hover leva o mesmo brilho (`ReadingViewport.show_glow`, que a carta chama de novo quando o brilho muda com a cópia aberta). O contorno é só da decisão em curso e some com ela (`clear_prompt`). Estado permanente nunca usa contorno: carta comprometida na missão avança na fileira (`Card.set_committed`, `PlayArea.COMMIT_ADVANCE`), pra que uma escolha entre comprometidas (Théodred) ainda mostre o clique. Resposta recusada pelo engine aparece no log. O replay é salvo em `user://last_game.save` depois de cada resposta (fora do modo headless, pra que testes e auditoria não sobrescrevam o save) e no ESC, que volta pro menu principal (no menu, o ESC sai do jogo; no lobby, volta pro menu). `-- load` reabre esse save no ponto exato, e `-- load=<caminho>` abre outro: é assim que se reproduz um bug de uma partida de verdade.

**`scenarios/undo_history.gd`** (`UndoHistory`) — **desfazer/refazer** (`undo`, que tira só a resposta do jogador local, `undo_phase`, `redo`) guardam o save cortado em variáveis estáticas e recarregam a cena; a cena nova reconstrói o engine e a `TableView` monta a mesa direto do estado, sem animação (`rebuild`, com `Card.instant_moves`). Tudo o que a mesa mostra precisa passar pelo `spot()` e entrar no `audit()`, que compara os nós com o estado.

**Boards e câmera, com mais de um jogador** — cada jogador tem um board inteiro, do tamanho do local, lado a lado em x (`SeatBoard`, `scenarios/seat_board.gd`; o do jogador local em x = 0, os outros a `SEAT_SPACING` por assento, a largura do tapete, então um encosta no outro: `SeatBoard.offset_of`). O do jogador local embrulha os nós da cena (`SeatBoard.wrap`); os outros são montados em código (`build`) com cópias das áreas de heróis, aliados e engajados, pilha de deck, descarte e um tapete próprio, cada um num tom (`MAT_TINTS`), com o nome e a ameaça escritos na mesa (`set_label`, dourado enquanto ele decide; por ora escondidos, `SeatBoard.SHOW_NAME_PLATES`). O `spot()` manda as cartas dos outros pro board deles (`TableView.board_of`); a mão deles fica escondida. O que não é de ninguém (staging, local ativo, missão, baralho e descarte de encontro, o lugar onde a carta resolve) fica numa `EncounterBand` que segue a câmera de lado, então está sempre na frente de quem olha. A câmera (`TableCamera`, `scenarios/table_camera.gd`) move o rig `View` inteiro: **←/→** vão pro board vizinho, **↑**, **Tab** ou **scroll pra baixo** mostram a visão geral (o rig fica nivelado, olhando reto de cima, alto o bastante pra caber a fileira de boards; a mão desce pra fora da tela, longe o bastante pra sombra dela sair junto, e a faixa de encontro sobe pro alto vazio dos boards, no meio da fileira, `OVERVIEW_BAND_SHIFT`), um clique num board na visão geral, ou **scroll pra cima** com o mouse sobre ele, vai pra ele, e **↓** volta pro seu. O trackpad manda muitos passos pequenos (`InputEventPanGesture`), que contam como um scroll só até pararem ou inverterem o sentido (a inércia de um gesto emenda no seguinte, sem pausa). Também dá pra ir clicando no nome no `PlayersPanel` ou nas abas dos cantos de cima da tela, que dizem quem está de cada lado e acendem na cor da decisão quando há cartas a escolher daquele lado (`TableView.refresh_seat_tabs`, `seat_of`). Quando uma decisão sua abre e as cartas dela não estão no board em vista, a câmera volta pro seu (`follow_decision`). O `PlayersPanel` (sob as fases) mostra de cada um nome, ameaça, mão, deck, estrela do primeiro jogador, quem decide e offline; por ora está desligado (`Scenario.SHOW_PLAYERS_PANEL`), e no lugar dele aparece o contador de ameaça do jogador local, como no solo. Sozinho, nada disso aparece: um board, sem abas nem visão geral.

Mapa de zonas do núcleo para nós: `DECK` → `Player/Deck`, `HAND` → leque, `PLAY_AREA` → `HeroesArea`/`AlliesArea` pelo tipo, `STAGING_AREA` → `StagingArea`, `ENGAGED` → `EngagedArea`, `ACTIVE_LOCATION` → `ActiveLocationArea`, `ATTACHED` → debaixo do hospedeiro, cada um aparecendo na diagonal, tanto acima quanto à direita do anterior, só o alto do título e uma fresta da borda (`Card.add_attachment`, `ATTACHMENT_OFFSET`); anexo e sombra ficam num nó `Under` do hospedeiro, `top_level`, que segue a posição e o tamanho dele mas não o giro (`Card._sync_under_root`, na notificação de transform), então quando o hospedeiro exaure eles nem se mexem, e têm a própria exaustão, `SHADOW` → debaixo do inimigo, deitada e aparecendo à direita, virada (`Card.add_shadow`), `QUEST` → `QuestsArea`, `ENCOUNTER_DECK` → `EncounterDeck`, descartes → pilhas criadas em código: a do jogador à esquerda do deck dele, e a de encontro ao lado do deck de encontro. Deck de missão, separadas, removidas e vitória ficam escondidas, com uma exceção: traição revelada e evento jogado ficam em `SET_ASIDE` enquanto resolvem, e a mesa os mostra ampliados (`RESOLVE_SCALE`), a traição no `_resolve_spot`, à direita do painel central de prompt, e o evento no `_playing_spot`, no canto inferior direito, onde não cobre nenhum alvo, segurando `RESOLVE_HOLD` antes de mandar pro descarte. Assim o jogador vê a carta enquanto decide uma resposta (A Test of Will). Um anexo jogado também espera no `_playing_spot` enquanto o jogador escolhe onde pôr (`TableView.hold_for_choice`): pro núcleo ele ainda está na mão, e a auditoria confere que só a carta da decisão aberta fica ali. A carta do topo que um efeito deixa olhar (Henamarth Riversong, evento `encounter_peeked`) aparece no lugar das traições, aberta, só pra quem olhou, e volta pro deck com a próxima resposta dele (`TableView.release_peek`); o nó é só vista, fora de `cards`, porque a carta não sai do deck. Passar o mouse numa pilha de descarte mostra a carta do topo; clicar nela abre a pilha inteira por cima da mesa escurecida, a mais recente primeiro, como o cemitério de jogos de cartas digitais (`ScenarioUI.show_pile`, montada pelo `TableView.show_pile_of` a partir do estado). O mesmo painel mostra o deck de encontro, ao clicar nele (`TableView.show_encounter_deck`: o que sobra, por tipo e nome, nunca na ordem do deck, que nenhum jogador pode saber), e a missão, ao clicar na carta de missão quando o clique não responde a decisão aberta (`TableView.show_quest_deck`: o estágio atual e os que faltam, na ordem, cada um pelos dois lados, deitados; o 1A, cujo scan veio em pé, é girado por `Card.quest_art_texture`). O clique que abre uma pilha é gasto (`set_input_as_handled`): senão a GUI o recebe em seguida, e o fundo escurecido que acabou de aparecer fecha a pilha. Fecha com ESC, clique fora das cartas ou o X; enquanto está aberta, `ScenarioUI.viewing_pile` faz a mesa e a mão ignorarem mouse e teclas, e o ESC não volta pro menu.

**`deck/deck.gd`** — `Player/Deck` e `EncounterDeck` são uma pilha só de contagem: as cartas do deck existem apenas no `GameState`, sem nó `Card`. A mesa soma `card_created` e `card_moved` nessas zonas (`set_count`) e redesenha a malha: caixa com os cantos arredondados da carta, altura de 0,02 por carta, verso no topo e `assets/textures/deck_side.png` (folhas empilhadas) nas laterais. Uma carta que sai ganha nó na hora, virado no topo da pilha (`Deck.take`); uma que volta voa pro topo e é liberada (`Deck.put`). `zone_shuffled` balança a pilha. A pilha não tem colisão: o clique no deck de encontro é achado pelo `Deck.is_hit` (raio contra o topo da pilha), no `_unhandled_input` da cena, pra que um painel por cima fique com o clique dele.

**`scenarios/ui.gd`** — o overlay 2D: fases, rodada, caixa de ação acima das fases, da mesma largura, com o prompt, os totais da missão na fase de missão (poder × ameaça, `quest_totals`) e o botão principal embaixo (as duas numa coluna que cresce pra cima, então as fases não se mexem), log escondido (**L** mostra), painel de botões (`show_options`), picker de cartas (`show_picker`) e tela de fim de jogo com "New game" e "Main menu". A cor de cada decisão vem do `kind` (`ACTION_STYLES`: azul pra janela de ação opcional, dourado missão, verde viagem, laranja engajamento, vermelho combate, roxo resposta e efeitos de carta) e pinta a caixa (com brilho pulsando), o botão, a borda dos painéis e o contorno das cartas selecionáveis (`ScenarioUI.accent_of`). Os painéis novos são montados em código. Atalhos: **Ctrl/Cmd** sozinho liga e desliga o controle total (aviso "FULL CONTROL" acima da caixa de ação); **Ctrl/Cmd+Z** desfaz e **Ctrl/Cmd+Shift+Z** refaz; **Shift+Espaço** passa até o fim da fase; **←/→/↑/↓/Tab** e o scroll andam entre os boards (ver acima); **M** liga e desliga o som; **A** mostra/esconde as regiões da mesa (começam ocultas, `PlayArea.regions_visible`); **Espaço/Enter** aperta PASS/CONFIRM (ignora CONFIRM sem o mínimo de cartas escolhidas), confirma o picker ou começa um jogo novo; **1–9** apertam o botão de opção ou marcam a carta do picker com aquele número. Os botões têm `focus_mode = FOCUS_NONE`, senão o Espaço apertaria também o último botão clicado.

**`card/card.gd`** — a vista de um `CardState` (`card_id`, `data`). `Card.create(card_id, data, player)`, nunca instanciada direto. `State` é interação (`REST`, `HIGHLIGHT`, `DRAGGING`); `Zone` é onde o nó está e decide como reage ao mouse. Arraste por raycast contra a camada `dragging_surface`. Exausta = girada -90° em Y (`set_exhausted`). Virada pra baixo (`face_down`, espelho de `CardState.face_down`) = girada 180° em Z: mostra o verso de encontro ou de jogador, `get_texture()` devolve esse verso e o hover não amplia a carta, pra não revelar a sombra. A arte vem de `assets/cards/<set>/<id>.webp`, carregada direto como `albedo_texture` (surface 2 = frente, surface 1 = verso, só em cartas de missão); `show_side_b()` troca a frente pelo lado B. Scans em paisagem (lados de missão) são girados 90° pra esquerda ao virar textura (`_portrait`), já que o mesh mapeia retrato. As fichas de recurso (`scenes/tokens/resource.tscn`, moedas `RigidBody3D` com a face desenhada em código por `ResourceToken.face_material()`: cor e normal map, sem arte externa) ficam num `ResourceComponent` top level preso ao lugar da carta na fileira (`Card.anchor_coins`, que a `PlayArea` chama ao arrumar a fileira), não à carta: as fichas não se mexem quando ela exaure, avança pra missão ou é ampliada, só quando a fileira abre espaço. Caem deitadas em fileiras de 5 abaixo da carta, pra contagem ser legível de cima. A física 3D é o Jolt (`physics/3d/physics_engine`): com o motor padrão do Godot e atrito zero, as fichas se escoravam e deslizavam devagar sem nunca dormir. Fichas de dano (vermelha) e progresso (dourada) são discos com `Label3D` criados sob demanda (`set_damage`, `set_progress`). Atributo diferente do impresso (modificador ou habilidade constante de outra carta) é repintado sobre o número da arte: uma mancha oval de borda suave, na cor amostrada da própria arte em volta do número (mediana de um anel de pontos), e o número novo, em EB Garamond com algarismos alinhados, verde se maior e vermelho se menor; na mesa ele sai maior que o impresso (`TABLE_DIGIT_SCALE`), na ampliação no tamanho do impresso (`set_stats`; centro e tamanho de cada mancha em `STAT_SPOTS`, por tipo, medidos em vários scans, que variam ~1% de enquadramento). A ampliação de leitura desenha os mesmos selos (`Card.draw_stat_badges`). A `TableView` recalcula todos depois de cada evento, porque uma habilidade constante muda atributos sem emitir evento nenhum.

**`player/player.gd`** — mão em leque: `cards_height_curve` e `cards_rotation_curve` posicionam cada carta pela posição relativa; acima de 6 cartas elas se apertam. O hover na mão é decidido aqui, não pela colisão de cada carta: as caixas só dizem se o mouse está sobre a mão, e a carta em foco é a da coluna sob o mouse (cada carta é dona da faixa que a vizinha da direita não cobre), pra que a quina de uma carta que sobra por cima da outra não roube o hover (`_hand_card_at`, `Card.set_hand_focus`). Também o export `decklist` que a cena passa pro `GameSetup` e o marcador de ameaça do jogador local (`threat_dial`).

**`player/threat_dial.gd`** (`ThreatDial`) — o marcador de ameaça, no canto superior esquerdo: um medalhão com um olho de fogo e o número na fonte dos títulos das cartas (`assets/fonts/LOTRHeader.ttf`, do [lotr-lcg-set-generator](https://github.com/seastan/lotr-lcg-set-generator), MIT). O olho é todo shader (`player/threat_eye.gdshader`: aro de ferro, amêndoa de fogo por ruído, pupila em fenda, sem textura) e esquenta com a ameaça (`heat`, de 10 a 50: mais claro, chamas mais longas e mais rápidas); a ameaça que sobe dá um clarão (`flare`) e o número rola pra cima, a que desce rola pra baixo. O primeiro valor entra sem animação, então a mesa remontada pelo desfazer não anima. Ruído lido ao longo de um ângulo (`atan`) faz uma emenda à esquerda, onde ele salta de π pra −π: o shader usa a direção (cos, sin).

**`player/reading_viewport.gd`** — ao passar o mouse, mostra uma cópia ampliada da carta para leitura, com X ajustado por `x_position_curve` para não sair da tela (mesa) ou centrado sobre a carta na tela (mão: a cópia fica bem mais perto da câmera que a mão, então o X da própria carta a jogaria pra fora). A rugosidade da cópia (`ROUGHNESS`, 0,9) mantém o brilho da luz sutil e igual no board inteiro: a luz única da mesa vem da esquerda, e com o 0,5 do modelo o reflexo lavava só as cartas daquele lado.

**`scenarios/play_area.gd`** — `@tool`, desenha um plano transparente e reposiciona cartas em linha com tween, separadas por `spacing` (fração da largura da carta: 0,2 nas fileiras; 0,5 nos heróis, pra dois exaustos lado a lado não se encostarem, e nos engajados, pra sombra aparecer). As fileiras começam na borda esquerda da área, menos a dos aliados (`centered`), que cresce do meio pros dois lados. O herói do meio fica na mesma linha (x) do deck, a `BASE_HEIGHT` (0.15) do tabuleiro, pra que anexos e sombras enfiados debaixo da carta (`Card.UNDER_DEPTH` cada) fiquem acima do chão (y = -0.01; o mesh da carta tem 0.02 de espessura, centrado), apertando a fileira quando não cabe em `size.x`. Usado por heróis, aliados, staging, engajados e local ativo.

**Rig da câmera (`player.tscn`)** — `Player/View` é um `Node3D` inclinado +15° em X que contém `Camera3D`, `CardsContainer` (a mão), `DraggingSurface` e `ReadingViewport`. Mover só a `Camera3D` desalinha a mão, que fica parada entre a câmera e o tabuleiro. Para reenquadrar a mesa, mova o `View` e tudo vai junto (é o que a `TableCamera` faz). A câmera de referência, relativa ao `View`, fica em position `(0, 14.561, -9)` e rotation `(-90, 0, 0)`: enquadra heróis, staging, quest, os dois decks e a mão.

### Camadas de física 3D

1. `board` · 2. `cards` · 3. `tokens` · 4. `drop_to_play` · 5. `dragging_surface`

## Setup local

Numa máquina nova: Godot 4.8 com o comando `godot` no PATH (no macOS, `brew install --cask godot` instala o app e o comando; a variável `GODOT` com o caminho do binário passa por cima, pro `tools/test.sh`), e o clone. Tudo o que o jogo precisa está no git. A primeira importação acusa erros de fonte e tema que não voltam.

As texturas do tabuleiro (`assets/textures/floor_tiles/`) são WebP de 2048 px feitos dos PNGs 4K de `~/GameDev/Assets/Textures/floor_tiles_4k/`, que ficam fora do git. A de rugosidade é um PNG de 16 bits linear, que o Godot converte pra sRGB ao importar; a cópia em WebP precisa levar essa conversão já feita, senão a mesa fica brilhante:

```
magick floor_tiles_06_rough_4k.png -strip -set colorspace RGB -filter Box -resize 2048x2048 -colorspace sRGB -depth 8 PNG24:r.png && cwebp -q 90 -sharp_yuv r.png -o floor_tiles_06_rough.webp
magick floor_tiles_06_nor_gl_4k.png -strip -set colorspace sRGB -filter Box -resize 2048x2048 -depth 8 PNG24:n.png && cwebp -q 90 -sharp_yuv n.png -o floor_tiles_06_nor_gl.webp
```

O normal map está ligado ao material do `board.tscn`, mas com `normal_enabled` desligado: hoje só a rugosidade aparece.

## Regras do jogo

`rules/` tem o rulebook oficial em PDF e **`rules/RULES.md`**, um resumo consultável com as 7 fases, glossário e um mapa de regra → código com as divergências conhecidas. Consulte antes de mexer em lógica de fase, combate ou ameaça.

## Base de cartas: `assets/database/`

Revised Core Set completo (122 cartas): JSONs scrapeados, `download_scans.py` e `scrapper.py`. O PDF das regras fica em `rules/`.

Os `.tres` de `assets/resources/cards/` são **gerados, não editados à mão**:

```
godot --headless --path . -s tools/generate_cards.gd
```

Fontes: `jsons/Revised Core Set.json` (scrapeado) mais `jsons/Revised Core Set - extras.json` (curado à mão: pontos de vitória, que o scraper não pega, e as 4 cartas de missão, que não estão no JSON). Dado faltando ou errado se corrige no extras, nunca no `.tres`. O gerador preserva os UIDs e é idempotente: rodar duas vezes não muda nada.

Decks em `assets/resources/decks/`: `decklist_1.tres` (o padrão do bot), `mirkwood_equilibrado`, `mirkwood_missao_rapida` e `mirkwood_muralha` (estes três com Beravor/Éowyn/Théodred, 50 cartas), `mirkwood_tatico` (Legolas/Gimli/Thalin, só Tactics), `mirkwood_vigia` (Beravor/Eleanor/Théodred, com Dark Knowledge, Gandalf's Search e Valiant Sacrifice) `leadership.tres` (Aragorn/Théodred/Glóin) e `leadership_denethor.tres` (Aragorn/Glóin/Denethor, as mesmas cartas). Um herói único não fica em jogo duas vezes, nem em jogadores diferentes: o lobby não começa enquanto dois assentos tiverem o mesmo herói (`NetHost.can_start`, `GameSetup.shared_heroes`, com o aviso na lista de assentos), e o setup deixa de fora a cópia do assento posterior. Partidas de vários assentos em testes e ferramentas (fixture, `BotMatch`, `-- players=<n>`, auditoria, `NetTable`) tiram os decks dos outros assentos de `GameSetup.SEAT_DECKS`, por `GameSetup.seat_decks`: `decklist_1`, `mirkwood_tatico` e `leadership_denethor`, sem herói em comum. Quatro decks solo vieram do RingsDB (`https://ringsdb.com/decklist/view/<id>`; a lista sai em `https://ringsdb.com/api/public/decklist/<id>.json`): `solo_revised_core` (24754, Théodred/Éowyn/Beravor; o padrão da cena), `solo_seastan` (961, mesmos heróis), `solo_progression` (21985, Glóin/Éowyn/Beravor) e `solo_mirkwood_quest` (77, Aragorn/Éowyn/Denethor). `-- deck=<nome>` abre a cena com outro deck. Cenário montado: `Passage Through Mirkwood`.

## Artes das cartas: `assets/cards/`

O jogo usa WebP de 1400 px no lado maior, qualidade 85 (~185 KB por carta, 22 MB no total): `assets/cards/Revised Core Set/<id>.webp` (lados de missão como `119A`/`119B`) e os versos `player_back.webp` e `encounter_back.webp`. A importação é VRAM comprimida (S3TC) com mipmaps.

Os scans originais em alta (~2,4 MB cada), as duas fontes brutas (`raw/CardGame.Tools/`, `raw/RingsDB/`) e o `1 - Manual.png` ficam **fora do git**, em `~/GameDev/Assets/LOTRCardGame/scans/`. Pra trocar ou acrescentar uma arte, converta do original:

```
sips -Z 1400 original.png --out /tmp/t.png && cwebp -q 85 /tmp/t.png -o "assets/cards/Revised Core Set/<id>.webp"
```

Os scans foram tirados também do histórico (reescrito em 13/12/2026): o `.git` tem ~35 MB. Um backup do repositório de antes da reescrita fica em `~/GameDev/Assets/LOTRCardGame/repo-antes-da-reescrita-2026-12-13.git`.

## Estado atual

M1 implementado: dá pra jogar *Passage Through Mirkwood* do setup à vitória ou derrota. Falta jogar uma partida inteira com o mouse pra fechar o milestone (ver PLAN.md).

| Fase | Estado |
|---|---|
| Setup | heróis, ameaça inicial, embaralhar, mão de 6, mulligan, setup da missão e lado B |
| Resource | 1 recurso por herói (chips físicas, `RigidBody3D`) e 1 compra |
| Planning | aliados, anexos e eventos, pagos com heróis da esfera; ações de cartas em jogo |
| Quest | comprometer, revelar 1 carta por jogador (surge, doomed, When Revealed), progresso no local ativo e depois na missão, ou ameaça |
| Travel | viajar pra um local da staging, com custo de viagem |
| Encounter | engajamento opcional e engagement checks por jogador |
| Combat | sombras, ataques inimigos com ou sem defensor, ataques dos jogadores, dano e destruição |
| Refresh | renovar, +1 de ameaça, passar o primeiro jogador |

Rede (M2): lobby, host autoritativo, clientes por replay com hash, reconectar, desfazer em rede e mesa para mais de um jogador. Pra ninguém esperar à toa, os jogadores escolhem ao mesmo tempo nos passos em que a ordem não importa, a mesa só para em três momentos (ou em todos, com o controle total) e cada um desfaz só a própria resposta. Falta testar em duas máquinas de verdade (ver PLAN.md).

Fim de jogo: vitória no último estágio (ou pelo texto de Don't Leave the Path!), derrota com ameaça 50 ou todos os heróis mortos, eliminação de jogador em partidas com mais de um.

## Convenções

- Scripts com `class_name` quando são tipo reutilizável; `extends Node` puro nos autoloads
- `@onready` + `%UniqueName` para nós de UI
- Movimento de carta sempre por `Card.move_to(posição, rotação, duração)` (~0.2s em interação, ~0.3-0.5s em compra/reposição), nunca por um `create_tween()` solto. A mão é a exceção: as cartas seguem o lugar delas com uma mola (`Card.follow`), porque cada carta que entra ou sai muda o lugar de todas, e um tween reiniciado a cada mudança faria a carta parar e recomeçar. Movimento curto desacelera no fim; longo (mais de `FLIGHT_DISTANCE`) voa em arco, crescendo um pouco no meio do caminho e pousando, com pelo menos `FLIGHT_DURATION`. A ampliação de leitura cresce a partir da carta e encolhe ao sair; a carta arrastada inclina no sentido do movimento e, se a jogada vale, voa de onde foi solta: `move_to` cancela o movimento anterior da carta. Um tween antigo que sobrevive à troca de pai arrasta a carta pra posição da zona velha, relativa ao pai novo (foi assim que as cartas do mulligan apareceram em pé atrás do deck)
- Grafia **"exhaust"**, como no jogo
- Mensagens de commit em português, curtas e no presente ("Resolvendo questing", "Física melhor das chips")

## Testes

```
./tools/test.sh            # todos, mais 30 partidas do bot por deck, 20 com 3 bots respondendo em qualquer ordem, a auditoria da mesa (solo, 2 jogadores, cliente em rede) e uma partida em 2 processos (~17 s)
./tools/test.sh quest      # só arquivos cujo caminho contém "quest" (sem bot nem auditoria)
```

Guardas que valem pra todo código novo, em `tests/core/test_undo.gd` e `test_events.gd`: script de carta sem `var`; aleatoriedade só pelo `state.rng`; fatos do jogo no `GameState`/`CardState`, nunca em variável do engine ou dos módulos de regra (marcas de uma fase vão em `used_this_phase`, como as do combate e o `engine.keep_exhausted(card)`); e todo evento emitido é mostrado pela mesa ou pelo log, ou listado como ignorado com o motivo.

Runner próprio (`tests/runner.gd`), sem GUT/gdUnit4: cada `tests/**/test_*.gd` estende `TestCase`, e cada método `test_*` é um teste, com `before_each()` rodando antes. Um teste falha por assert ou por **qualquer erro da engine** durante ele (capturado por um `Logger`), e um arquivo que não carrega conta como falha. Código de saída diferente de zero quando algo falha.

`GameFixture` (`tests/helpers/`) monta uma partida solo com seed fixa e avança com `advance_to_phase()` / `advance_until()`, respondendo com `ScriptedPlayer` (passa e não compromete ninguém por padrão; enfileire respostas em `game.players[0].answers`). Pra montar uma situação, mexa direto pelo engine (`move_card`, `add_resources`, `add_modifier`).

Antes de dar uma regra como pronta, quebre-a de propósito e confira que algum teste falha.

Mais helpers da fixture: `advance_to_decision(kind)`, `pending_kind()`, `answer_cards(names)`, `put_in_play(name)`, `put_encounter(name, zone)`, `stack_encounter(name)` (próxima carta revelada), `setup_attack(enemy, shadow)` (para na declaração de defensor), `quiet_encounter_deck()` (só locais no baralho de encontro, pra rodadas sem ataque), `current_quest_named(name)`, `reopen_action_window()` e `create(name, zone)` (cria uma carta que não está no deck da fixture, como as de Tactics).

### Bot

```
godot --headless --path . -s tools/bot_games.gd -- 500 1 0.0        # partidas, seed inicial, aleatoriedade
godot --headless --path . -s tools/bot_games.gd -- 1 7 0.0 log      # transcrição de uma partida
godot --headless --path . -s tools/bot_games.gd -- 500 1 0.0 deck=mirkwood_muralha   # outro deck de assets/resources/decks/
godot --headless --path . -s tools/bot_games.gd -- 100 1 0.3 players=3 interleave  # 3 bots respondendo em qualquer ordem; confere o replay de cada partida
```

Sai com código 1 se alguma partida tiver erro da engine, travar ou passar do limite de decisões. Rode depois de mexer em regras ou em scripts de carta.

### Rede

```
godot --headless --path . -s tools/net_games.gd -- host port=7777 seed=4
godot --headless --path . -s tools/net_games.gd -- join=127.0.0.1:7777 crash_at=80   # cai depois de 80 respostas
godot --headless --path . -s tools/net_games.gd -- join=127.0.0.1:7777               # volta e termina
```

Cada lado joga com o bot, sem mesa, e imprime o fim e o hash do estado final: as duas linhas têm que bater. Pelo relay, os dois lados levam `relay=<url>`, o host `room=<código>` e o cliente `join=<código>` (é assim que o `test.sh` roda, com um relay local). Duas janelas na mesma máquina, pelo lobby: `-- windowed name=Ana host=ABCD start` numa e `-- windowed name=Bia join=ABCD ready` na outra, online pelo relay do Fly; ou `direct` nas duas, com `join=127.0.0.1`, pelo ENet (as duas janelas dividem o `user://`, e com ele o nome salvo pelo lobby: por isso o `name=`). O lobby abre online, a menos que o último clique tenha sido no direto; `relay=ws://127.0.0.1:8916` usa um relay local.

Pra testar a rede sozinho, um bot ocupa o outro assento:

```
godot --headless --path . -s tools/net_partner.gd -- room=ABCD name=Bia deck=mirkwood_muralha think=1.2     # online, pelo relay
godot --headless --path . -s tools/net_partner.gd -- join=127.0.0.1 name=Bia deck=mirkwood_muralha think=1.2  # direto
```

Entra na partida aberta pelo lobby (`-- windowed name=Ana host=ABCD start`, ou `direct host start`), tentando até o host aparecer, e fica pra desfazer, jogo novo e host que fecha e abre de novo, até ser parado. Espera `think` segundos antes de uma resposta que faz algo, passa quase na hora, e imprime o log visto do assento dele.

### Auditoria da mesa

```
godot --headless --path . --fixed-fps 30 -s tools/table_audit.gd -- 500 0.3   # decisões, aleatoriedade do bot
godot --headless --path . --fixed-fps 30 -s tools/table_audit.gd -- 200 0.3 players=2     # dois jogadores na mesma mesa
godot --headless --path . --fixed-fps 30 -s tools/table_audit.gd -- 200 0.3 net=client    # a mesa é de um cliente em rede (ou net=host)
```

Joga na cena de verdade, headless, com o bot respondendo por `scenario.answer`, e desfaz, volta a fase e refaz no meio. Depois de cada lote de eventos confere a mesa contra o estado (`scenario.audit_table()`) e sai com 1 se divergir ou se a engine der erro. Rode depois de mexer em como a mesa mostra algo.

## Builds

```
./tools/build.sh                 # macOS, Windows e Linux
./tools/build.sh macos windows   # só essas
```

Exporta pra `build/<plataforma>/` (fora do git) com os presets de `export_presets.cfg` e sai com 1 se alguma falhar. Pede os export templates da mesma versão do Godot (no editor, Editor > Manage Export Templates, mais de 1 GB); sem eles, o script diz qual arquivo falta.

- **Scripts e resources vão como texto**: `script_export_mode=0` em cada preset e `editor/export/convert_text_resources_to_binary=false` no `project.godot`. O `RulesVersion.fingerprint()` é um hash desses arquivos, então um build com eles compilados teria outra versão das regras e não jogaria com quem roda do código. `tests/data/test_export_presets.gd` guarda isso
- **O build de macOS não é notarizado** (assinatura ad hoc): o Gatekeeper bloqueia a primeira abertura num Mac que o baixou. Libera-se em Ajustes do Sistema > Privacidade e Segurança > Abrir Mesmo Assim

## Editando cenas e validando sem o editor

Lições de erros reais neste projeto:

- **`Transform3D` no `.tscn` é gravado por linhas**: `Transform3D(linha0, linha1, linha2, origem)`. Já `basis.x/.y/.z` no GDScript são **colunas**. Montar a string à mão a partir das colunas grava a matriz transposta, que é a rotação inversa: foi assim que a câmera passou a olhar pro céu. **Nunca monte transform à mão**: calcule num script e gere a string com `var_to_str()`.
- **Teste o passo que escreve no arquivo, não só a conta.** Um transform certo em runtime pode virar errado na serialização. Leia de volta com `str_to_var()` e avalie num script (`is_position_behind()`, `unproject_position()`) antes de editar a cena.
- **Tela cheia**: o jogo abre em tela cheia (o `Debug` liga em `_ready`). Pra testes e renders, passe `-- windowed` no fim do comando: a janela fica em 1152×648 e não toma a tela do usuário. O `--windowed` do próprio Godot não serve, porque perde pro modo do projeto. O modo headless não é afetado.
- **Validação visual**: `godot --path . --write-movie <dir>/f.png --fixed-fps 10 --quit-after 60 res://scenes/scenarios/scenario.tscn -- windowed` grava frames em 1152×648. No frame ~58 o jogo já está em Planning, com a mão completa.
- **Sonda que clica**: um script de `-s` compila antes dos autoloads, então carrega as classes do jogo com `load()` depois do primeiro frame (como o `tools/table_audit.gd`), e o `Input.parse_input_event` de movimento não acende o hover das cartas da mesa: marque `card.is_mouse_hovering = true` antes de mandar o clique.
- **Inspecionar estado em runtime**: registre um autoload temporário (sonda) no `project.godot` e imprima o que precisar. `--check-only --script` acusa `Identifier not found` falso para autoloads. Depois reverta o `project.godot` e apague o `.gd` e o `.gd.uid` da sonda.
- **Valor estranho numa cena?** `git log -L <linha>,<linha>:<arquivo>` mostra qual commit mexeu nele. Foi assim que o x = -15 da câmera apareceu dentro de um commit sobre física das chips.
- **Câmera e layout**: confirme com render antes de dar como resolvido. Depois de duas tentativas falhas, pare de ajustar valores e isole a etapa que está quebrando.
- macOS não tem `timeout`.
