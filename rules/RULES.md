# Regras — The Lord of the Rings: The Card Game

Resumo consultável do rulebook oficial, extraído de [`LOTR Rules.pdf`](LOTR%20Rules.pdf) (32 páginas) nesta mesma pasta. Serve para consulta rápida durante o desenvolvimento; **em caso de dúvida ou conflito, o PDF manda.**

> **Sobre a extração:** o texto foi tirado do PDF programaticamente, e o layout em colunas truncou algumas frases. Os pontos marcados com **(⌦ conferir no PDF)** são regras que eu sei de cor mas cuja frase exata não sobreviveu à extração — confirme na página correspondente antes de implementar.

Jogo cooperativo: os jogadores vencem ou perdem juntos contra o baralho de encontro, que é controlado pelo próprio jogo.

---

## Índice

- [Objetivo e fim de jogo](#objetivo-e-fim-de-jogo)
- [Componentes e conceitos](#componentes-e-conceitos)
- [Anatomia das cartas](#anatomia-das-cartas)
- [Setup](#setup)
- [As 7 fases do turno](#as-7-fases-do-turno)
  - [1. Resource](#fase-1--resource-recursos)
  - [2. Planning](#fase-2--planning-planejamento)
  - [3. Quest](#fase-3--quest-missão)
  - [4. Travel](#fase-4--travel-viagem)
  - [5. Encounter](#fase-5--encounter-encontro)
  - [6. Combat](#fase-6--combat-combate)
  - [7. Refresh](#fase-7--refresh-renovação)
- [Glossário](#glossário)
- [Mapa regra → código](#mapa-regra--código)

---

## Objetivo e fim de jogo

Completar os estágios da missão do cenário antes de ser eliminado.

**Vitória:** os jogadores completam o estágio final do cenário.

**Derrota:** todos os jogadores são eliminados.

**Eliminação de um jogador** acontece quando:
- todos os seus heróis morrem, **ou**
- seu nível de ameaça chega a **50** (alguns cenários definem outro limite)

Quando um jogador é eliminado, a mão e as cartas dele vão para a pilha de descarte, e os inimigos que estavam engajados com ele **voltam para a staging area**. Os demais continuam jogando — e a partir daí se revela **uma carta de encontro a menos** no staging, porque há um jogador a menos.

---

## Componentes e conceitos

| Conceito | O que é |
|---|---|
| **Threat level** | Começa na soma do custo de ameaça dos heróis. Sobe ao longo do jogo; em 50 o jogador é eliminado |
| **Threat strength** | Valor de ameaça de uma carta de encontro na staging area (símbolo `$` no PDF) |
| **Resource pool** | Pool de recursos de cada herói, individual, com a esfera dele |
| **Progress tokens** | Marcam avanço na missão e exploração de locais |
| **Damage tokens** | Dano em personagens e inimigos |
| **First player token** | Passa para o próximo jogador ao fim de cada rodada |
| **Staging area** | Onde ficam inimigos e locais revelados e ainda não enfrentados |
| **Active location** | O local para o qual o grupo viajou; absorve progresso |

### Esferas

Leadership, Tactics, Spirit, Lore e **Neutral** (template cinza, pagável com qualquer esfera).

### Ready / Exhausted

Uma carta **exausta** fica girada 90° e não pode ser usada em nada que exija exaustão até ser renovada. Renovar = voltar à posição vertical.

---

## Anatomia das cartas

**Cartas de jogador (heróis, aliados, anexos, eventos):** título, custo (heróis não têm), custo de ameaça (só heróis), esfera, **vontade** `willpower`, **ataque** `attack`, **defesa** `defense`, **pontos de vida** `hit points`, ícones de recurso, traits, texto, tipo, informação do set.

**Cartas de encontro (inimigos, locais, traições, objetivos):** título, **custo de engajamento**, **ameaça**, ataque, defesa, **quest points** (locais), pontos de vida, **ícone do encounter set**, traits, texto, **ícone de efeito de sombra**, tipo, set, título do cenário.

O ícone do encounter set é o que liga a carta ao cenário: o **lado A da carta de missão** lista quais encounter sets montam o baralho de encontro.

| Tipo de encontro | Papel |
|---|---|
| **Enemy** | Engaja jogadores e fica em jogo até ser derrotado |
| **Location** | Lugar perigoso; pode virar local ativo via Travel |
| **Treachery** | Resolve o efeito e vai para o descarte |
| **Objective** | Carta especial do cenário |

---

## Setup

1. Separar as cartas de missão do cenário e montar o baralho de encontro com os encounter sets listados no **lado A** da primeira carta de missão
2. Cada jogador escolhe até 3 heróis e monta um deck de no mínimo 50 cartas, com no máximo 3 cópias de cada carta (pelo título)
3. **Nível de ameaça inicial** = soma do custo de ameaça dos heróis
4. Embaralhar o deck e comprar **6 cartas** de mão inicial  *(⌦ conferir no PDF)*
5. Resolver as instruções de setup do lado A da primeira carta de missão
6. Virar a carta de missão para o lado B e começar a primeira rodada

---

## As 7 fases do turno

A ordem é fixa. Entre os passos de cada fase, os jogadores podem jogar **ações** e **respostas** cujas condições estejam satisfeitas.

```
1. Resource → 2. Planning → 3. Quest → 4. Travel → 5. Encounter → 6. Combat → 7. Refresh ⟲
```

### Fase 1 — Resource (Recursos)

- Cada herói ganha **1 recurso** no seu pool  *(⌦ conferir no PDF: a quantidade foi truncada na extração)*
- Cada jogador **compra 1 carta** — sempre do topo do próprio deck  *(⌦ conferir no PDF)*

> No código, `player.gd::resource_phase()` dá **5** recursos por herói, não 1 — provavelmente valor de teste.

### Fase 2 — Planning (Planejamento)

**A única fase em que se joga aliados e anexos.** O jogador paga o custo com recursos da **esfera correspondente** (*resource match*).

- Recursos vêm do pool dos heróis, e pools de heróis diferentes **da mesma esfera** podem ser combinados para pagar uma só carta
- Custo zero não exige gastar recurso, mas ainda exige o resource match
- Aliados entram **prontos** (ready) na área de jogo
- Anexos entram parcialmente sobrepostos à carta à qual estão anexados

### Fase 3 — Quest (Missão)

**Janela de abertura.** Pela tabela de passos da Rules Reference do Revised Core (3.1), a fase abre com uma janela de ação **antes** de comprometer. O livro em PDF desta pasta (página 30) não tem essa janela; o engine segue a Rules Reference. É nela que um aliado posto em jogo pelo Sneak Attack pode ser comprometido (e volta pra mão no fim da fase de missão).

**Passo 1 — Comprometer personagens.** Cada jogador pode comprometer personagens à missão. **Comprometer exaure o personagem.**

**Passo 2 — Staging.** Revela-se **1 carta de encontro por jogador**, uma de cada vez, resolvendo cada uma antes de revelar a próxima. Inimigos e locais vão para a staging area; traições resolvem e são descartadas.

**Passo 3 — Resolução.** Compara-se a **vontade somada dos personagens comprometidos** contra a **ameaça somada de tudo na staging area**:

| Resultado | Efeito |
|---|---|
| Vontade **>** ameaça | Diferença vira **progress tokens**. Se há local ativo, o progresso vai primeiro para ele; o excedente vai para a missão |
| Ameaça **>** vontade | Cada jogador **aumenta seu nível de ameaça** pela diferença |
| Empate | Nada acontece — confirmado pelo exemplo do PDF (vontade 7 × ameaça 7 "endsin a draw") |

> No código: `QuestRules.resolve()` e `place_progress()` — ver [mapa regra → código](#mapa-regra--código).

### Fase 4 — Travel (Viagem)

O grupo pode viajar para **no máximo um local** da staging area, que vira o **local ativo**.

- Na staging area, um local **contribui com sua ameaça**; como local ativo, **não contribui mais**
- O local ativo funciona como **buffer**: o progresso que iria para a missão vai para ele
- Quando acumula progresso igual aos seus **quest points**, é **explorado** e descartado
- **Não se pode viajar enquanto houver um local ativo**
- Alguns locais têm *travel effect*: um custo adicional a pagar ao viajar

### Fase 5 — Encounter (Encontro)

**Passo 1 — Engajamento opcional.** Cada jogador pode engajar **um** inimigo da staging area, movendo-o para a frente dele. Aqui o custo de engajamento **não importa**.

**Passo 2 — Engagement checks.** Cada jogador compara seu **nível de ameaça** com o **custo de engajamento** de cada inimigo restante na staging area, e engaja o de **maior custo que seja igual ou menor** que sua ameaça. Repete-se para todos os jogadores, até que nenhum inimigo restante possa engajar.

> Ou seja: **quanto maior sua ameaça, mais inimigos vêm atrás de você.**

### Fase 6 — Combat (Combate)

**Início:** distribui-se **1 carta de sombra** face para baixo a cada inimigo engajado, tirada do topo do baralho de encontro. Com mais inimigos que cartas, serve-se primeiro os de **maior custo de engajamento**; os que ficarem sem sombra não têm efeito de sombra.

**Ataques dos inimigos** (um de cada vez, com ações entre os passos):

1. **Escolher um inimigo**
2. **Declarar defensor** — um personagem precisa **exaurir** para defender, e só contra inimigo com quem está engajado. Sem defensor, o ataque é **undefended**
3. **Resolver o efeito de sombra** — vira a carta de sombra
4. **Determinar o dano** — `ataque do inimigo − defesa do defensor`. Se a defesa for maior ou igual ao ataque, **nenhum dano**. O dano vai todo no defensor, não pode ser espalhado
5. Ataque **undefended**: o dano vai inteiro para um herói à escolha do jogador, e a **defesa não absorve nada**

**Ataques dos jogadores:** depois, cada jogador pode atacar os inimigos engajados com ele, exaurindo personagens para somar ataque contra a defesa do inimigo. Dano acumulado igual aos pontos de vida **destrói** o inimigo.  *(⌦ conferir no PDF: a seção de ataque dos jogadores ficou fragmentada na extração)*

### Fase 7 — Refresh (Renovação)

- **Todas as cartas exaustas ficam prontas** — esta parte está explícita no PDF
- Cada jogador **aumenta seu nível de ameaça em 1**  *(⌦ conferir no PDF: a frase foi truncada na extração)*
- O **first player token** passa para o próximo jogador
- Começa a próxima rodada na fase de recursos

---

## Glossário

| Termo | Significado |
|---|---|
| **Character** | Herói ou aliado (é o que pode ir à missão e lutar) |
| **Exhaust** | Girar 90°; indisponível até renovar |
| **Ready** | Posição vertical, disponível |
| **Commit** | Comprometer à missão — exaure o personagem |
| **Engage** | Mover inimigo da staging area para a frente do jogador |
| **Engagement check** | Comparação ameaça × custo de engajamento |
| **Shadow effect** | Efeito extra revelado durante o ataque inimigo |
| **Undefended** | Ataque sem defensor; dano cheio, sem absorção |
| **Explored** | Local com progresso igual aos quest points; descartado |
| **Active location** | Local para onde o grupo viajou; absorve progresso |
| **Resource match** | Pagar com recurso da esfera correspondente |
| **Victory points** | Pontos de algumas cartas, contados na pontuação final |

---

## Mapa regra → código

Onde cada regra vive no projeto (ver também o [CLAUDE.md](../CLAUDE.md) na raiz).

| Regra | Código | Estado |
|---|---|---|
| Fases do turno e passos | `GameEngine._begin_phase()` | as 7, com as janelas de ação da Rules Reference: inclusive a de abertura da missão (`quest_start`, antes de comprometer) e a entre engajamento opcional e testes de engajamento (`after_optional_engagement`); as janelas depois dos ataques dos inimigos e dos jogadores são do engine |
| Setup (heróis, mão de 6, setup da missão) | `GameEngine._setup_game()`, `cards/scripts/flies_and_spiders.gd` | ok |
| Mulligan | `GameEngine._setup_game()` (`kind` mulligan) | ok |
| Ameaça inicial pelos heróis | `GameEngine._setup_game()` (`threat_cost`) | ok |
| 1 recurso por herói e 1 compra | `GameEngine._resource_gain()` | ok |
| Resource match ao jogar | `GameEngine.payers_for()`, `_auto_payment()`, `_validate_payment()` | ok, combinando heróis |
| Únicos não se repetem em jogo, nem entre jogadores | `GameEngine.can_play()`; heróis no `_setup_game` (a cópia de um assento posterior fica fora) e `NetHost.can_start` (o lobby não começa com herói repetido, `GameSetup.shared_heroes`) | ok |
| Anexos e restrição "Restricted" | `GameEngine._play_card()`, `attach()`, `cards/attachments.gd` | ok |
| Eventos | `GameEngine._play_card()` | ok |
| Respostas: opcionais, depois dos forçados, em ordem de jogador até todos passarem em seguida | `GameEngine.trigger()`, `_offer_response()` | ok; cada carta uma vez por gatilho |
| Comprometer exaurindo | `QuestRules._ask_commit()` | ok |
| Staging: 1 carta por jogador, surge, doomed | `QuestRules.reveal_encounter_card()` | ok |
| When Revealed de traições, locais e inimigos | scripts em `cards/scripts/` | ok |
| Resolução da missão | `QuestRules.resolve()` com `stat()` | ok |
| Progresso: local ativo primeiro, depois a missão | `QuestRules.place_progress()` | ok |
| Exploração de local | `QuestRules.explore()` | ok; com pontos de vitória vai pro victory display |
| Viagem e custo de viagem | `QuestRules.travel()` | ok; um local ativo por vez |
| Avançar de estágio, 3A ou 3B | `QuestRules.check_stage_defeated()`, `advance()`, `a_fork_in_the_road.gd` | ok |
| Engajamento opcional | `EncounterRules.optional_engagement()` | ok |
| Engagement checks por jogador | `EncounterRules.engagement_checks()` | ok; em empate o jogador escolhe |
| Cartas de sombra | `CombatRules.deal_shadows()`, `_attack()` | ok; descartadas no fim do combate |
| Ataque inimigo, defensor, sem defesa | `CombatRules._next_enemy_attack()`, `_attack()` | ok; o jogador escolhe a ordem dos ataques |
| Ataques dos jogadores | `CombatRules._next_player_attack()` | ok |
| Dano e morte | `GameEngine.deal_damage()`, `destroy()` | ok |
| Eliminação em 50 de ameaça ou sem heróis | `GameEngine.raise_threat()`, `eliminate()` | ok |
| Vitória e derrota | `GameEngine.end_game()`, `QuestRules.advance()` | ok |
| Pontuação | `GameEngine.score()` | ok; 10 por rodada completa (a rodada em que o jogo acaba não conta), eliminado conta 50 e todos os heróis mortos |
| Deck legal (1 a 3 heróis, 50 cartas, 3 cópias) | `DeckList.problems()` | avisa no lobby e no log, não impede |
| Controle de anexos: de quem controla o personagem | `GameEngine._play_card()`, `give_control()` | ok |
| Herói morto não vai do descarte pra mão nem pro deck | `dwarven_tomb.gd`, `will_of_the_west.gd` | ok |
| Baralho de encontro vazio só é refeito na fase de missão | `QuestRules.reveal_encounter_card()` | ok |
| Deck respeitando `Nx` | `decklist.gd::parse_card()` | ok |
| Refresh: renovar, +1 de ameaça, primeiro jogador | `GameEngine._refresh()` | ok |

### Divergências conhecidas

**Respostas só nos gatilhos usados.** Respostas são oferecidas nos gatilhos que as cartas implementadas usam (carta revelada, efeito de sombra, personagem comprometido, aliado que entra em jogo...), não em todo ponto de resposta do jogo; com as 122 cartas do core set, não falta nenhum. Personagens comprometidos juntos abrem uma janela cada um, na ordem em que foram escolhidos, em vez de dividir uma só. As respostas das cartas de encontro (Mountains of Mirkwood, Forest Gate, Old Forest Road) são oferecidas antes das dos jogadores, fora da janela. Ver [PLAN.md](../PLAN.md#janelas-de-resposta).

**Eliminação de jogador.** O livro manda mão, deck e tudo o que ele controla pro descarte dos donos; o engine só tira a área de jogo, pra fora do jogo.

**Wandering Took em solo.** A ação troca de controle com outro jogador, então em solo nunca fica disponível.
