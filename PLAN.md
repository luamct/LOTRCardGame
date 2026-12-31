# Plano de desenvolvimento

Plano de longo prazo do LOTRCardGame, dividido em milestones. Cada milestone tem um objetivo, um **critério de pronto** verificável e uma lista de tarefas com checkbox — marque conforme for concluindo, e mantenha este arquivo como a fonte de verdade do que falta.

Referências: [CLAUDE.md](CLAUDE.md) (arquitetura atual e convenções) e [rules/RULES.md](rules/RULES.md) (regras e mapa regra → código).

---

## Visão geral

| # | Milestone | Critério de pronto, em uma linha |
|---|---|---|
| **M0** ✅ | Reestruturação | O jogo faz o mesmo que hoje, mas sobre um núcleo de regras separado da apresentação e coberto por testes |
| **M1** 🟡 | Mecânicas básicas | Dá para jogar *Passage Through Mirkwood* solo do setup até vitória ou derrota, com baralhos restritos às cartas implementadas |
| **Desfazer** | Voltar atrás | Ctrl+Z desfaz a última decisão e "início da fase" volta a fase, com a mesa remontada do estado; nenhuma carta precisa de código próprio pra isso |
| **M2** 🟡 | Multiplayer online | Duas pessoas em máquinas diferentes terminam o cenário juntas |
| **M3** | Feature complete | Cenário 1 e todas as cartas de jogador do core set funcionando fielmente às regras |
| **M4** | Polimento | Jogo apresentável: UX clara, animações, som, menus, builds para distribuir |

**Rede vem antes do feature complete** (decidido em dezembro de 2026). O argumento está em [Por que rede antes do M3](#por-que-rede-antes-do-m3).

---

## Estado atual (dezembro de 2026)

M0 concluído; M1 implementado e esperando uma partida de verdade com o mouse para fechar; [Desfazer](#desfazer) pronto; M2 (rede, com ENet) implementado num branch próprio e esperando uma partida em duas máquinas. O que existe:

- **Núcleo de regras** em `core/`, testado headless (`./tools/test.sh`: 323 testes, 30 partidas do bot por deck e a auditoria da mesa, ~17 s): as 7 fases completas, mulligan, viagem e local ativo, engajamento, sombras, combate, dano e morte, os 3 estágios da missão (com o 3A/3B aleatório), vitória, derrota e eliminação, gatilhos e respostas genéricos (`engine.trigger`), regras para N jogadores. Replay por seed + respostas, que também é o desfazer
- **Todas as 122 cartas do Revised Core Set funcionam**: as 73 de jogador, as de *Passage Through Mirkwood* e as de encontro dos outros dois cenários (117 scripts em `cards/scripts/`; as demais só têm keywords). Cartas sem script ficariam fora dos baralhos automaticamente
- **Bot** (`core/decisions/bot_player.gd`) e `tools/bot_games.gd`: 1000 partidas headless sem nenhum problema, ~14 ms cada
- **Apresentação** em `scenes/`, só consumindo eventos e dividida em `TableView` (eventos e onde cada carta aparece), `LocalController` (decisões e input) e `UndoHistory`: mesa 3D, mão em leque com foco por coluna, que se reordena arrastando, arrastar para jogar, inimigos engajados, local ativo, anexos e sombras debaixo das cartas, fichas físicas de recurso, dano e progresso, atributos modificados repintados na carta, caixa de ação colorida pelo tipo de decisão, escolhas feitas clicando onde as cartas estão, animações de voo, hover e virada, log e tela de fim de jogo
- **Dados completos** para as 122 cartas, gerados por `tools/generate_cards.gd`
- **Rede**: lobby, host autoritativo com clientes que repetem as respostas aceitas, hash de estado a cada resposta, reconectar, desfazer em rede, e um board pra cada jogador, lado a lado, com navegação e visão geral. Ver [M2](#m2-multiplayer-online)

### Bugs conhecidos

Todos os bugs listados no início do M0 foram corrigidos no núcleo: `find_by_name` duplicando cartas do setup, vontade ignorando bônus, pagamento em dobro, habilidade resolvida sem pagar custo, ameaça inicial acumulando, 5 recursos sem compra, Refresh sem +1 de ameaça, arquivo com espaço no nome e grafia `exaust`.

---

## Princípios de arquitetura

Decisões que valem para todos os milestones. São a razão de existir do M0.

### 1. Núcleo de regras separado da apresentação

```
core/                 GDScript puro (RefCounted), sem Node3D, sem await de animação
  state/              GameState, PlayerState, CardState — serializável
  engine/             máquina de turno, janelas de ação, fila de efeitos
  effects/            modificadores, gatilhos, efeitos contínuos
  decisions/          pedidos de escolha feitos a um jogador
cards/
  definitions/        dados de cada carta (.tres regenerado com todos os campos)
  scripts/            um .gd por carta com texto não trivial
presentation/         as cenas atuais: escutam eventos, animam, viram input em comandos
```

- O **estado** é dado puro: cartas são instâncias com id (`CardState`), não nós da cena. Zona, dano, recursos, exaustão, anexos e tokens moram ali
- O **engine** avança o jogo de forma síncrona e só para quando precisa que um jogador decida algo
- A **apresentação** nunca decide regra: recebe eventos (`CardMoved`, `DamageDealt`, `PhaseChanged`…) e anima no seu ritmo; o input do jogador vira um comando ou a resposta a uma decisão

É essa separação que torna possível testar sem abrir o jogo, salvar partida, gravar e repetir uma partida para achar um bug, e jogar pela rede.

### 2. Decisões como ponto de extensão

Toda escolha de jogador passa por um `DecisionRequest` ("escolha um defensor", "escolha personagens para a missão", "jogar resposta?"). Quem responde é um **controlador**, e existem vários:

- **local**: a UI
- **script**: testes, com respostas pré-definidas
- **bot**: escolhas aleatórias legais, para testes de estresse
- **remoto**: um jogador do outro lado da rede (M2)

O engine não sabe qual está do outro lado. Por isso a rede no M2 é "só" mais um controlador.

### 3. Atributos sempre calculados, nunca mutados

Vontade, ataque, defesa, custo etc. são lidos por uma função (`stat(card, WILLPOWER)`) que soma o valor base com os modificadores ativos. Modificadores têm duração (até o fim da fase, da rodada, enquanto algo estiver em jogo). Isso elimina de vez a classe de bug `card.data.willpower` × `card.willpower`.

### 4. Cartas: script por carta, keywords por dados

O texto das cartas de LOTR é variado demais para um esquema só de dados — o modelo `AbilityData` atual ia crescer sem parar. Então:

- **Keywords e regras simples** (Sentinel, Ranged, Surge, Doomed X, Restricted, Unique) ficam nos dados da carta
- **Texto de carta** vira um script pequeno por carta, implementando ganchos de uma API do engine (`on_play`, gatilhos `forced`/`response`/`when_revealed`/`shadow`/`travel`, efeitos contínuos, ações)
- Cada carta tem uma flag `implemented`; baralhos podem ser filtrados por ela. É assim que o M1 roda com um subconjunto de cartas

Scripts curtos e uniformes também são o formato mais fácil de uma LLM escrever e revisar em lote.

### 5. Determinismo e repetição

- Toda aleatoriedade (embaralhar, cartas de sombra, descarte aleatório) usa um RNG com seed guardado no estado
- Uma partida é reproduzível a partir de seed + lista de comandos: bug reportado vira um arquivo de replay que roda headless
- O desfazer depende disso: voltar é reconstruir a partida com menos respostas (ver [Desfazer](#desfazer)). Scripts de carta não guardam estado próprio: cada carta tem uma instância só, compartilhada por todas as partidas

### 6. Validação sem o editor

O ciclo de trabalho com LLM depende de verificar sozinho que algo funciona:

- framework de testes rodando headless (GUT ou gdUnit4, escolher no início do M0 conferindo compatibilidade com 4.8)
- **fixtures**: montar um estado específico em poucas linhas (estes heróis, esta mão, esta staging) para testar uma interação
- **bot contra bot**: rodar centenas de partidas headless procurando crash ou estado inválido
- render de frames para checagem visual (já documentado no CLAUDE.md)

---

## M0 — Reestruturação

**Objetivo:** trocar a fundação sem perder o que já funciona, para que o resto do plano seja expansão e não reescrita.

**Critério de pronto:**
- O jogo faz pelo menos o que faz hoje (setup, recursos, jogar aliados, comprometer na missão, resolver a missão), agora rodando sobre `core/`
- Nenhuma regra em `card.gd`, `player.gd` ou `scenario.gd`; esses arquivos só apresentam
- Testes headless cobrindo setup, recursos, planejamento e missão, rodando com um comando
- Uma partida pode ser gravada e repetida a partir de seed + comandos

**Estratégia:** construir `core/` ao lado do código atual, com testes, e trocar a apresentação para consumir o núcleo fase por fase, mantendo o jogo rodando a cada passo. Não é reescrever a apresentação: mesa, cartas, mão, arrastar, carta ampliada e chips são reaproveitados.

### Tarefas

**Infraestrutura**
- [x] Escolher e instalar framework de testes; comando único para rodar tudo headless — runner próprio em `tests/runner.gd` (`./tools/test.sh`): sem dependência externa pra acompanhar versões da engine, e captura qualquer erro de script como falha
- [x] Documentar no CLAUDE.md como rodar testes, fixtures e replays

**Dados das cartas**
- [x] Redefinir `CardData` com todos os campos: traits, unique, keywords, victory points, `engagement_cost` com nome próprio, `hit_points` de inimigo, encounter set, número do estágio
- [x] Completar os dados faltantes — HP de inimigo e quest points já estavam no JSON (`hitpoints`), só o gerador antigo os descartava; pontos de vitória vieram do HTML para `Revised Core Set - extras.json`
- [x] Regenerar os 118 `.tres` a partir do JSON/HTML, sem a lista de ids editados à mão — `tools/generate_cards.gd`
- [x] Criar as cartas de missão como dados: 119, 120, 121, 122, com lados A e B (textos resumidos dos scans)
- [x] Corrigir `ScenarioData` de Passage Through Mirkwood para incluir os três estágios

**Núcleo**
- [x] `GameState`, `PlayerState`, `CardState`, zonas (deck, mão, descarte, área de jogo, staging, engajados, local ativo, victory display, deck de missão, deck e descarte de encontro)
- [x] Máquina de turno com as 7 fases e seus passos explícitos (ainda que vazios)
- [x] Sistema de eventos para a apresentação
- [x] `DecisionRequest` + controladores local e de script — `Decision`, `ScriptedPlayer` e o controlador local em `scenario.gd`
- [x] Sistema de modificadores com duração (princípio 3)
- [x] RNG com seed no estado; gravação e replay de comandos
- [x] Serialização do estado (salvar/carregar) — via replay: seed + setup + respostas, sem serializar o estado em si

**Portar o que existe**
- [x] Setup: heróis, ameaça inicial, embaralhar, mão inicial, efeitos de setup da missão — corrigindo `find_by_name` que não remove do deck
- [x] Resource: 1 recurso por herói e 1 compra
- [x] Planning: jogar aliado pagando com recursos da esfera, combinando heróis da mesma esfera — corrigindo `remove_resources`
- [x] Quest: comprometer, staging, resolução (progresso e ameaça) — usando vontade calculada; traições vão pro descarte (efeito ainda não resolvido)
- [x] Apresentação reescrita como consumidora de eventos: `Card`, `Player`, `PlayArea`, `Scenario` sem regras

**Higiene**
- [x] Renomear `quest_effect _data.gd`; padronizar `exhaust` (o arquivo acabou removido junto com o modelo antigo)
- [x] Remover o modelo `AbilityData` antigo depois de migrar Beravor e Faramir para scripts
- [x] Decidir o tamanho do repositório: artes reduzidas e scans fora do histórico (ver [decisões tomadas](#tomadas))

**Fora de escopo:** qualquer mecânica nova. Se M0 tentar também completar fases, vira uma reescrita sem ponto de checagem.

---

## M1 — Mecânicas básicas

**Objetivo:** o loop completo do jogo funcionando, de ponta a ponta, com um subconjunto de cartas.

**Critério de pronto:**
- Jogar *Passage Through Mirkwood* solo do setup até **vitória ou derrota**, pela UI
- Baralho de jogador e baralho de encontro filtrados para cartas com `implemented = true`, ainda assim com tamanho jogável
- Testes cobrindo cada fase e cada condição de fim de jogo
- Bot contra bot roda 500 partidas headless sem crash

**Regras para N jogadores já no engine**, testadas com controladores de script, mesmo que a UI mostre só um jogador. Revelar N cartas no staging, engajamento por jogador, primeiro jogador passando a cada rodada: isso é barato agora e caro de encaixar depois (e é pré-requisito do M2).

### Tarefas

**Fases**
- [x] Setup completo: mulligan, virar a missão para o lado B
- [x] Planning: anexos (além de aliados); a regra de cartas únicas já está no núcleo
- [x] Quest: local ativo recebendo progresso antes da missão; tokens de progresso
- [x] Travel: viajar para um local da staging; local ativo; exploração ao completar quest points
- [x] Encounter: engajamento opcional; engagement checks por jogador
- [x] Combat: cartas de sombra; ataque inimigo com defensor ou sem defesa; dano; ataques dos jogadores; destruição de inimigos
- [x] Refresh: renovar, +1 de ameaça, passar o token de primeiro jogador (feito no núcleo durante o M0)

**Estado do jogo**
- [x] Dano e morte de personagens; heróis mortos
- [x] Avanço de estágio da missão, incluindo a escolha 3A/3B do estágio 2
- [x] Fim de jogo: vitória no último estágio; derrota com ameaça 50 ou todos os heróis mortos; eliminação de jogador
- [x] Victory display

**Cartas e efeitos**
- [x] Gatilhos: `forced`, `response`, `when_revealed`, `travel`, `shadow`
- [x] Janelas de ação entre os passos: jogar eventos e ativar ações
- [x] Texto das 4 cartas de missão (necessário para terminar o cenário)
- [x] Subconjunto de cartas de encontro: começar pelas sem texto ou de texto simples (East Bight Patrol, Forest Spider, Old Forest Road, Forest Gate, The Necromancer's Reach…)
- [x] Subconjunto de cartas de jogador: os heróis do deck usado e aliados/eventos simples

**Apresentação**
- [x] UI para cada tipo de decisão: escolher cartas, sim/não, escolher opção
- [x] Mostrar staging, local ativo, inimigos engajados, tokens de dano e progresso
- [x] Log de texto dos eventos da partida (vale também como ferramenta de debug)

**Fora de escopo:** cartas complexas (cancelamento, efeitos de "qualquer jogador", limites por fase), fidelidade total de janelas de resposta.

### Para fechar o M1

- [x] Bot contra bot: 500 partidas a 0% de aleatoriedade e 500 a 30%, nenhum problema (`tools/bot_games.gd 500 1000 0.0`)
- [x] Testes para cada fase e cada fim de jogo, com regras quebradas de propósito para conferir que algum teste falha
- [x] Partida inteira na mesa dirigida por uma sonda, gravada com `--write-movie`: 8 rodadas sem erro, e a tela de derrota forçando ameaça 50
- [x] 3 partidas inteiras, até a derrota e o "New game", com a sonda respondendo pelas mesmas portas que o mouse usa (`on_card_clicked`, `on_card_dropped_to_play`, botão PASS/CONFIRM, botões de opção, picker): 370 respostas, nenhuma recusada, nenhum erro
- [ ] **Jogar uma partida com o mouse de verdade até vitória ou derrota.** Falta só o que a sonda não cobre: o raycast do clique, o arraste até a área de jogo e a leitura da tela por uma pessoa

### Como ficou

- **Cartas**: o deck montado (`decklist_1`: Beravor, Éowyn, Théodred + 50 cartas) e as 36 cartas de encontro do cenário têm script; nenhuma carta fica de fora. Ganchos de `CardScript` em `cards/card_script.gd`
- **Decisões novas**: `CHOOSE_OPTION` (botões), e cada decisão tem `kind` (`commit`, `defend`, `travel`, `mulligan`, `response`...) e `context`, que o bot e a UI usam
- **Respostas**: A Test of Will e Hasty Stroke são oferecidas no momento certo (carta revelada, efeito de sombra). As ações de Response de cartas em jogo (Théodred, Gléowine...) entram como gatilhos dos scripts
- **Pontuação**: `engine.score()` segue a regra oficial (ameaça + custo de ameaça dos heróis mortos + dano nos heróis + 10 por rodada completa − pontos de vitória; jogador eliminado conta 50 e todos os heróis mortos)

### Limitações conhecidas do M1

- **O bot perde ~89% das partidas.** Ele guarda defensores e usa aliados como escudo, mas quem defende fica exausto e não sobra ninguém pra atacar: os inimigos se acumulam. Para caçar crash isso não importa; para medir dificuldade, sim
- **Janelas de ação param sempre que há algo a ativar** (Beravor fica disponível em quase toda janela). Se incomodar, dá para passar sozinho fora do Planning
- Wandering Took precisa de outro jogador: em solo a ação nunca aparece (em rede, aparece)
- O tabuleiro foi pensado para menos zonas: com muitos aliados ou inimigos as fileiras se apertam, e a mesa ainda mostra um jogador só

---

## Desfazer

**Objetivo:** o jogador volta atrás quando errou ou passou de uma fase sem querer. Num jogo cooperativo, ser leniente vale mais que punir: não há limite de vezes, e dá pra voltar até depois da derrota.

**Critério de pronto:**
- Ctrl/Cmd+Z desfaz a última decisão do jogador, quantas vezes quiser; Ctrl/Cmd+Shift+Z refaz
- "Início da fase" volta pra primeira decisão da fase atual (ou da anterior, se já está nela)
- Depois de voltar, a mesa mostra exatamente o estado daquele momento, e a decisão daquele momento está aberta de novo
- Nenhuma carta nova precisa de código de desfazer: o teste de equivalência roda sobre todas as cartas implementadas

### Como funciona: voltar é jogar de novo com menos respostas

O engine já salva a partida como seed + respostas e a reconstrói rodando tudo de novo (`to_save` / `from_save`). Desfazer é cortar a lista de respostas e reconstruir. Medido em dezembro de 2026: 10 ms em média e 27 ms no pior caso pra reconstruir uma partida inteira (285 respostas); em 30 partidas do bot, o estado reconstruído ficou idêntico ao original, campo por campo.

A alternativa, guardar cópias do estado a cada passo, não serve aqui: o que falta fazer na fila do engine são `Callable`s (closures dos scripts de carta), que não dá pra copiar. E cópias erram em silêncio quando uma carta guarda algo fora do que é copiado; o replay só depende de uma regra que dá pra testar (determinismo).

Consequência que vale avisar: voltar e comprar de novo dá a mesma carta, porque o RNG segue a mesma sequência. Isso deixa o desfazer leniente sem virar sorteio.

**Onde dá pra voltar:**
- **Última decisão sua**: a última resposta do jogador que não foi automática. A mesa responde sozinha as janelas onde só dá pra passar; essas respostas ficam marcadas como automáticas no histórico e são puladas, senão o desfazer voltaria pra uma janela que se responde de novo na hora
- **Início da fase**: o engine anota em que ponto do histórico cada fase começou. Como isso é anotado enquanto a partida roda, o replay recria as marcas sozinho

### O que a mesa precisa

Hoje a mesa só sabe se montar a partir dos eventos, um por um, com animação. Pra voltar, ela precisa se montar a partir do **estado**: apagar os nós e recriar cada carta onde o `GameState` diz, com fichas, exaustão, comprometimento, carta virada, anexos e sombras, mais ameaça, rodada, fase, contagem dos decks e pilhas de descarte. É a mesma peça que o M2 pede pra entrar e reconectar no meio da partida, então ela é feita uma vez e serve aos dois.

Na prática, desfazer recarrega a cena e a cena nova se monta do estado reconstruído (`TableView.rebuild`), então nada da mesa antiga (tween, timer, carta em voo) sobra pra atrapalhar.

Remontar a mesa do estado só funciona se tudo o que ela mostra vier do estado. Uma auditoria mesa × estado compara os nós com o `GameState` depois de cada lote de eventos e depois de cada desfazer. Assim, um visual novo que esquecer de entrar na remontagem quebra um teste, e não aparece só quando alguém desfaz.

### Regras pra cartas futuras

O replay só reconstrói o mesmo estado se o jogo for determinístico. As regras, cada uma com um teste que falha quando quebrada:

- **Script de carta sem estado próprio.** A instância do script é compartilhada por todas as partidas (`CardScripts` guarda uma por nome), então uma variável de instância vazaria da partida original pra reconstruída. Memória de carta vai pro `CardState` (um campo, ou um `memory: Dictionary` quando a primeira carta precisar) ou pro `GameState`. Teste: nenhum script em `cards/scripts/` declara `var` de instância
- **Aleatoriedade só pelo `state.rng`.** Teste: nenhum `randi`, `randf`, `randomize`, `Time` ou `OS.get_ticks` em `core/` e `cards/`
- **Equivalência.** Partidas do bot com vários decks e aleatoriedade; em pontos de corte aleatórios, o estado reconstruído é igual ao que existia naquele momento, e continuar com as respostas restantes chega ao mesmo fim. Quebrar de propósito (um `randi()` num script) tem que fazer o teste falhar

### No multiplayer

No M2, desfazer vira um comando pro host, que reconstrói a partida e manda o estado pra todos (a mesma remontagem do reconectar). Voltar afeta a mesa de todo mundo; por ser cooperativo, a proposta é deixar livre e mostrar no log quem desfez. Se incomodar, dá pra pedir confirmação dos outros. A API do núcleo não muda.

### Tarefas

**Núcleo**
- [x] `GameState.snapshot()`: dicionário canônico do estado inteiro (cartas, zonas, modificadores, RNG, rodada, fase, jogadores) e um hash dele. Serve aos testes de equivalência e ao hash de dessincronização do M2
- [x] Respostas automáticas marcadas no histórico (`submit(..., auto)`), usadas pela mesa nas janelas só de passar e na escolha de jogador com uma opção
- [x] Marcas de início de fase e de rodada no histórico
- [x] Cancelar a jogada em curso com ESC ou o botão "Cancel", enquanto a carta pede uma escolha
- [x] `GameEngine.rewound(count)` e as consultas "último ponto de desfazer do jogador" e "início da fase"
- [x] Teste de equivalência por cortes aleatórios, com os decks de `assets/resources/decks/`
- [x] Testes de guarda: script de carta sem `var` de instância; nada de aleatoriedade ou relógio fora do `state.rng`

**Mesa**
- [x] `TableView.rebuild()`: remonta a mesa inteira a partir do `GameState`, sem animação
- [x] Nada do que estava agendado sobrevive ao voltar: desfazer e refazer recarregam a cena, então fila de eventos, timers e tweens da mesa antiga somem junto com ela
- [x] Auditoria mesa × estado, depois de cada lote de eventos e de cada desfazer: `tools/table_audit.gd` joga na mesa de verdade, headless, desfazendo e refazendo no meio

**Interface**
- [x] Ctrl/Cmd+Z e Ctrl/Cmd+Shift+Z (os botões saíram: o atalho basta; "início da fase" fica em `scenario.undo_phase()`, ainda sem atalho). Refazer guarda as respostas cortadas até uma resposta nova diferente
- [x] Linha no log: "Undo: back to …", com a pergunta, a rodada e a fase pra onde voltou

**Polimento (M4)**
- [ ] Desfazer animado: manter os nós e voar cada carta de volta pro lugar, em vez de remontar a mesa

---

## M2 — Multiplayer online

**Objetivo:** jogar com amigos pela internet.

**Critério de pronto:**
- Duas pessoas, em máquinas diferentes, terminam *Passage Through Mirkwood* juntas
- Mão de cada jogador visível só para ele
- Desconectar e reconectar no meio da partida retoma o estado
- Detecção de dessincronização (hash do estado) com log claro

### Arquitetura proposta: host autoritativo

- O host roda o engine; os outros clientes só enviam comandos e respostas a decisões
- O host transmite eventos (filtrados por jogador, para esconder mãos) e, ao entrar ou reconectar, o estado completo
- Encaixa direto no princípio 2: um jogador remoto é um controlador que responde decisões pela rede

A alternativa, *lockstep* (todos rodam o engine e trocam só comandos), usa menos banda, mas exige determinismo perfeito em todos os clientes e torna a reconexão mais difícil. Para um jogo por turnos com poucos jogadores, a banda não é problema; host autoritativo é mais simples de acertar.

### Tarefas

- [x] Transporte: `ENetMultiplayerPeer` direto (decidido, ver [decisões tomadas](#tomadas)) — `net/net_session.gd`, autoload `Net`
- [x] Lobby: criar partida, entrar, escolher deck, pronto — `scenes/lobby/lobby.tscn`, com atalhos de linha de comando (`name=`, `host`, `join=`, `ready`, `start`)
- [x] Controlador remoto e filtragem por jogador — a resposta da mesa vai ao host pelo `Net` e só entra no engine quando volta aceita. Esconder ficou na apresentação (ver "Como ficou", abaixo): a mão e o deck dos outros e as cartas viradas não aparecem na mesa nem no log
- [x] UI multijogador: um board inteiro pra cada jogador, lado a lado, com a faixa de encontro sempre na frente da câmera; ←/→ (ou as abas nos cantos, ou o nome no painel) passam de um board a outro, ↑/Tab/scroll pra baixo mostram todos de cima, scroll pra cima foca o board sob o mouse e ↓ volta pro seu; ameaça de cada um, de quem é a vez de decidir ("Waiting for…" e o painel de jogadores), primeiro jogador (estrela no painel e linha no log)
- [x] Entrar e reconectar por replay: o host manda o save (seed + respostas) e o cliente reconstrói a partida e a mesa, como no [Desfazer](#desfazer). O assento é do nome: quem cai tenta de novo sozinho; quem reinicia o jogo volta ao assento
- [x] Hash de estado para detectar dessincronização (`GameState.snapshot()`, do Desfazer): a cada resposta; o cliente que diverge diz no log e pede o save
- [x] Desfazer em rede: pedido ao host, que reconstrói e manda a todos; o log diz quem desfez
- [x] Testes: dois engines conectados localmente, jogados por bots — em memória (`tests/net/test_net_game.gd`), por ENet no mesmo processo (`tests/net/test_enet.gd`), a mesa de um cliente auditada (`table_audit.gd net=client`) e dois processos com o cliente caindo e voltando (`tools/net_games.gd`), tudo no `./tools/test.sh`
- [x] **Relay online** (18/12/2026): salas por código num servidor que só repassa mensagens (`net/relay/`, no Fly.io como `lotr-relay`, em `iad`), sem porta aberta nem VPN. O lobby entra online por padrão; o direto por IP continua. Testado em processo (`tests/net/test_relay.gd`), em dois processos por um relay local no `test.sh` e numa partida de bots pelo relay no Fly
- [ ] **Jogar uma partida em duas máquinas de verdade**, com o mouse, até vitória ou derrota (online pelo relay, ou direto por Tailscale/ZeroTier)

### Menos espera

Com mais de um jogador, a ordem estrita das regras faz todo mundo esperar por janelas em que ninguém quer agir: medido com bots, ~35 decisões por rodada em 2 jogadores, 21 delas janelas de ação fora do Planning, uma pessoa de cada vez. Simplificamos as regras onde isso não muda o jogo:

- [x] **Escolhas ao mesmo tempo** (`GameEngine.in_parallel`): mulligan, Planning, comprometer na missão, engajamento opcional, ataques inimigos (cada um resolve os que estão engajados com ele), ataques dos jogadores e todas as janelas de ação. Cada jogador tem uma fila de tarefas própria (`Track`) que para nas decisões dele; as respostas entram na ordem em que chegam, e o histórico guarda essa ordem, então o replay é a mesma partida
- [x] **Conflitos**: o que outro jogador fez atualiza as opções abertas (`Decision.refresh`; quem chega primeiro leva o inimigo, e uma escolha que fica sem opção fecha sozinha). Uma escolha pedida a outro jogador no meio da vez de alguém (uma resposta, como Hasty Stroke contra a sombra do ataque no parceiro) segura os outros até ser respondida
- [x] **Menos paradas**: a mesa passa sozinha nas janelas de ação, menos em três momentos: Planning, depois do staging (antes de resolver a missão) e com as sombras na mesa (antes dos ataques). **Ctrl/Cmd** liga e desliga o controle total (para em toda janela, como no MTG Arena); **Shift+Espaço** passa tudo até o fim da fase
- [x] **Desfazer só o meu**: tira a última resposta de quem pediu e mantém as dos outros dadas no mesmo passo simultâneo; as que não cabem mais caem. Respostas de passos seguintes caem como antes. Refazer devolve a partida de antes do desfazer enquanto ninguém escolheu nada desde então (`UndoStack`)
- [x] Rede: a resposta diz qual decisão responde (`Decision.id`), e não mais o tamanho do histórico, pra que respostas simultâneas não se recusem

### Como ficou

- **Clientes por replay, não por eventos.** O cliente guarda uma cópia da partida, montada do save do host e levada adiante repetindo cada resposta aceita; o hash que vem com cada resposta prova que a cópia é a mesma partida. Não passa evento pela rede: a mesa de cada máquina escuta o próprio engine, então tudo o que a mesa solo faz vale em rede sem código novo. A alternativa (o host filtra e manda eventos, o cliente sem engine) pediria uma segunda forma de montar o estado e de calcular atributos na mesa do cliente
- **Consequência: esconder é da apresentação.** A cópia tem a seed, então um cliente modificado poderia ver a mão dos outros. Num jogo cooperativo entre amigos, aceito. Se um dia importar, o caminho é o host mandar estado filtrado (e trocar os ids das cartas escondidas, que hoje seguem a ordem da decklist)
- **Um save serve pra tudo**: começar, entrar atrasado, reconectar, desfazer, refazer, ressincronizar e jogo novo são a mesma mensagem, e a cena recarrega e se monta do estado como no desfazer solo
- **Até 4 jogadores** no protocolo e na mesa (um board por jogador), mas só 2 foram testados a fundo

### Limitações conhecidas do M2

- Na visão geral, com 3 ou 4 jogadores, as cartas ficam bem pequenas: serve pra ver onde está cada coisa, a leitura é no board do jogador ou passando o mouse
- Sem chat; sem confirmação dos outros pra desfazer (qualquer um desfaz, e o log diz quem)
- O host que sai encerra a partida: os clientes ficam tentando reconectar. Não há troca de host
- Conexão que cai sem aviso só é notada quando o ENet desiste (dezenas de segundos), ou, online, pelo heartbeat do WebSocket, a não ser que o jogador volte antes
- O relay guarda as salas na memória de uma máquina só: um deploy no meio de uma partida derruba as salas (todos voltam sozinhos quando o host reabre a sala). Fica em Ashburn (`iad`), porque o Fly não cria mais máquinas em São Paulo: uns 120-150 ms do Brasil, irrelevante num jogo por turnos
- Regras simplificadas pela [espera menor](#menos-espera): numa janela de ação, quem passou não ganha outra chance se outro agir depois; os ataques inimigos de jogadores diferentes se resolvem na ordem em que cada um responde, não na ordem de turno

### Por que rede antes do M3

Decidido: rede logo após o M1. A ideia inicial era deixar a rede como talvez, depois do feature complete. Os motivos da mudança:

- **O M3 é a maior parte do trabalho**: cerca de 70 cartas de jogador e 20 de encontro, cada uma com script e teste. Muitas pedem escolhas de jogador ("qualquer jogador", "o primeiro jogador escolhe", respostas fora da sua vez). Se essas cartas forem escritas antes da rede, cada uma é escrita contra um sistema de decisão que nunca foi testado com jogador remoto — e os problemas aparecem cem cartas depois
- **Com poucas cartas, os bugs de rede são de rede**; com o jogo completo, é difícil separar bug de rede de bug de carta
- **Jogar com amigos cedo dá retorno real** sobre o que importa polir

O contrapeso considerado: se jogar online não fosse prioridade, adiar custa pouco **desde que** os princípios 1, 2 e 5 sejam respeitados no M0 e no M1. Nesse caso, a ordem vira M0 → M1 → M3 → M2 → M4 sem retrabalho grande.

---

## M3 — Feature complete: cenário 1 e core set

**Objetivo:** jogar o primeiro cenário fielmente, com qualquer deck legal do core set.

**Critério de pronto:**
- Todas as 73 cartas de jogador do core set implementadas: 12 heróis, 20 aliados, 28 eventos, 13 anexos
- Todas as cartas de encontro de *Passage Through Mirkwood* (36 cartas, 19 distintas) com texto e efeito de sombra
- Cada carta com pelo menos um teste do seu efeito
- Regras completas: keywords, limites ("uma vez por fase"), cancelamento, respostas e forçados com a ordem certa, efeitos contínuos, pontuação final
- Errata aplicada (o JSON marca `has_errata`)

### Tarefas

- [x] Keywords: Sentinel, Ranged, Surge, Doomed X, Restricted, Guarded
- [x] Janelas de ação e de resposta completas, inclusive fora da sua vez: ver [Janelas de resposta](#janelas-de-resposta)
- [x] Cancelamento de efeitos: *A Test of Will*, Eleanor e *Hasty Stroke*, pelo `cancelled` do gatilho. Cancela só o "when revealed": Doomed e Surge continuam, e o custo fica pago
- [x] Limites por fase/rodada: `used_this_round` / `used_this_phase` em cada cópia (Beravor, Glorfindel, Beorn, Éowyn por jogador, Wandering Took, Protector of Lórien)
- [x] Cartas de jogador, em lotes por esfera (Leadership, Tactics, Spirit, Lore, Neutral). A seção **Cartas** do `docs/plano.html` lista todas, com status, dificuldade e as tags do que cada uma precisa do engine; os dados ficam em `cards/catalog.json`
- [x] Cartas de encontro restantes do cenário, com sombras (e também as cartas de encontro dos outros dois cenários, com objetivos, Orc Guards e Iron Shackles)
- [x] Pontuação final e victory points
- [x] Carregar decklists (formato RingsDB) e validar deck legal: `DeckList.problems()` (1 a 3 heróis diferentes, 50 cartas ou mais, até 3 cópias por título, só aliados, anexos e eventos). O lobby e o log da mesa avisam, sem impedir a partida: `leadership` e `leadership_denethor` têm 16 cartas. Importar um deck pela interface fica com o menu do M4
- [x] Remover a flag de filtro de cartas dos decks padrão: nenhum deck perde carta, e um teste garante que as 122 estão implementadas. O filtro do engine (`excluded_cards`) fica como proteção pra cartas novas
- [ ] Eliminação de jogador como no livro (página 22): mão, deck e tudo o que ele controla vão pro descarte dos donos. Hoje só a área de jogo sai, pra fora do jogo (`REMOVED`)

### Janelas de resposta

Como ficou (dezembro de 2026, "opcionais, sem paradas novas"):

- **Resposta é sempre opcional.** As cartas com "Response:" que usavam ganchos (Gandalf, Snowbourn Scout, Son of Arnor, Longbeard Orc Slayer, Miner of the Iron Hills, Erebor Hammersmith, Aragorn, Théodred, Northern Tracker, Lórien Guide, Horn of Gondor) passaram pra `responds_to` / `respond`, com os gatilhos novos `entered_play`, `played`, `committed` e `explored`. Só é oferecida quando faz alguma coisa. Forest Gate também pode ser recusada
- **Uma janela por gatilho.** Forçados primeiro; depois os jogadores, a partir do primeiro, uma resposta de cada vez, até todos passarem em seguida. Quem passou volta a poder responder se alguém responder depois. Cancelar o gatilho fecha a janela, e cada carta responde uma vez por gatilho
- **Sem paradas novas.** Quem não tem o que responder não é perguntado, e a mesa aceita sozinha o que não custa nada e só ajuda (`CardScript.only_helps`: Northern Tracker, Lórien Guide, Horn of Gondor, Glóin, Longbeard Orc Slayer, Gondorian Spearman, Legolas, Blade of Gondolin, Brok Ironfist; Théodred e Erebor Hammersmith quando só há um alvo; e a compra do Forest Gate), menos no controle total. O Miner of the Iron Hills é recusado sozinho quando as únicas Condições em jogo são boas pros jogadores (Unexpected Courage, por exemplo). O desfazer pula essas respostas
- **Usar e escolher são uma pergunta só** (`CardScript.response_choice`): Gandalf, Snowbourn Scout, Son of Arnor, Miner of the Iron Hills, Théodred, Erebor Hammersmith e Strength of Will perguntam direto o efeito ou o alvo, com "Don't use" ao lado. Só o que custa algo e não tem escolha (Aragorn, Eleanor, Dark Knowledge, eventos da mão) ainda pergunta se quer usar. Essa pergunta não abre painel: o que se responde fica na pilha, a carta que pode responder brilha e é usada com um clique, e PASS segue sem ela. Havendo as duas coisas no mesmo gatilho, as de graça vão primeiro
- **Custo:** saves de antes de cada mudança podem não abrir

Vários personagens comprometidos juntos abrem uma janela cada um, na ordem em que foram escolhidos. As janelas de **ação** ficaram como estavam: "quem passou não ganha outra chance" foi escolhido em [Menos espera](#menos-espera).

**Fora de escopo:** os outros dois cenários do core set (*Journey Along the Anduin*, *Escape from Dol Guldur*): as cartas de encontro deles já têm script e teste, faltam as cartas de missão (dados e regras, como o prisioneiro de Escape from Dol Guldur) e o `ScenarioData`; modo campanha (boons e burdens), expansões. São candidatos naturais para depois do M4.

---

## M4 — Polimento

**Objetivo:** um jogo que dá para entregar a alguém sem explicação.

### Tarefas

**UX**
- [x] Destacar cartas jogáveis e alvos válidos: contorno na cor da decisão, só enquanto ela está aberta
- [ ] Prompts claros para cada decisão, com o que está pendente e por quê
- [x] Desfazer dentro do planejamento: coberto pelo [Desfazer](#desfazer), que volta qualquer decisão
- [x] Quest e deck de encontro à vista: o painel de fases virou uma trilha de ícones no canto inferior direito, com a caixa de ação embaixo
- [x] Pilha no molde do Arena: toda carta jogada e todo efeito (Response, Forced, Action, When Revealed, sombra) aparece ampliado no mesmo lugar, acima da trilha de fases, e fica ali enquanto se escolhem os alvos

**Visual e som**
- [x] Animações de ataque (o atacante avança e volta) e números de dano e cura
- [x] Prévia do combate na caixa de ação: o que o defensor sob o mouse levaria, e o total dos atacantes escolhidos
- [ ] Animações de progresso e de virar a missão (já feitas: voo em arco das cartas, hover que cresce, arraste inclinado, mão por mola, sombra que levanta e vira)
- [x] Tokens visuais de dano, progresso e recurso (recurso como moedas físicas)
- [x] Efeitos sonoros curtos, sintetizados por `tools/generate_sounds.py` (M liga e desliga)
- [ ] Música

**Jogo**
- [x] Menu principal: continuar, jogo solo, lobby, abrir um save, sair; o ESC da mesa e do lobby volta pra ele
- [ ] Escolha de cenário e de deck, e configurações, no menu
- [x] Salvar e carregar partida solo pelo menu (a serialização já vem do M0)
- [x] Tutorial ou partida guiada

**Distribuição**
- [x] Compressão de texturas e tamanho dos scans: WebP de 1400 px em `assets/cards/`, originais fora do git
- [ ] Tempo de carregamento (o `CardDatabase` carrega tudo no boot)
- [x] Presets de exportação para macOS, Windows e Linux, e `tools/build.sh`
- [x] Atualização dentro do jogo: ao abrir, baixa do GitHub Releases só o que mudou (`update/`, `tools/release.sh`)
- [x] Publicar a primeira release: [versão 1](https://github.com/luamct/LOTRCardGame/releases/tag/v1), 29/12/2026
- [ ] Abrir e jogar os builds de macOS e de Windows em máquinas de verdade

---

## Decisões

### Tomadas

- **Ordem da rede** (dezembro de 2026): M2 logo após o M1, antes do feature complete
- **Artes das cartas** (dezembro de 2026): o jogo usa WebP reduzidos em `assets/cards/` (22 MB); os scans originais e brutos saíram do git e ficam em `~/GameDev/Assets/LOTRCardGame/scans/`
- **Desfazer por replay** (dezembro de 2026): voltar é reconstruir a partida com menos respostas, não restaurar cópias do estado. Pede determinismo, protegido por testes; ver [Desfazer](#desfazer)
- **Transporte da rede** (14/12/2026): `ENetMultiplayerPeer` direto, com amigos entrando por Tailscale/ZeroTier ou redirecionamento de porta. Sem servidor; WebRTC ou Steam ficam para depois, se for preciso
- **Relay online** (18/12/2026): pra ninguém precisar de VPN nem abrir porta, um relay WebSocket com salas por código, como o do gmtk-2026, mas só repassando mensagens: o host continua autoritativo, e o relay não precisa de deploy quando as regras mudam. Host no servidor foi descartado por isso (cada carta nova pediria deploy, e versão diferente entre servidor e jogadores dessincroniza)
- **Atualização por cima da instalação** (29/12/2026): cada release leva um pacote só com o que mudou desde a última instalação completa, carregado pelo primeiro autoload. O Godot 4.8 não aceita `--main-pack` nos builds, então trocar o Godot, o `project.godot` ou o tema pede uma instalação nova
- **M2 num branch próprio** (14/12/2026): a rede é desenvolvida numa sessão com worktree separado, enquanto ajustes menores seguem no `main`; o branch da rede se atualiza com o `main` com frequência
- **Histórico sem os scans** (13/12/2026): `assets/database/scans/` removido de todos os commits com `git filter-branch` e force push; o `.git` foi de 486 MB para 35 MB. Backup de antes em `~/GameDev/Assets/LOTRCardGame/repo-antes-da-reescrita-2026-12-13.git`

### Em aberto

Decisões que são suas; as técnicas já estão tomadas nos princípios acima.

1. **Número de jogadores** — o core revisado suporta até 4. Sugestão: engine para N desde o M1, UI e testes de rede focados em 2 no M2, e 3–4 no M4

---

## Como trabalhar neste plano

- Uma tarefa só está pronta com teste ou verificação headless que comprove; para mudanças visuais, render de frames
- Ao terminar uma tarefa, marque o checkbox aqui; ao descobrir trabalho novo, adicione no milestone certo
- Bugs encontrados no caminho entram em [Bugs conhecidos](#bugs-conhecidos) até serem alocados
- Mudança de regra: confira em `rules/RULES.md` e no PDF antes de implementar
