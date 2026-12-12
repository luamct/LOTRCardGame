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
2. Cada jogador escolhe até 3 heróis e monta um deck de no mínimo 30 cartas  *(⌦ conferir no PDF)*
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

**Passo 1 — Comprometer personagens.** Cada jogador pode comprometer personagens à missão. **Comprometer exaure o personagem.**

**Passo 2 — Staging.** Revela-se **1 carta de encontro por jogador**, uma de cada vez, resolvendo cada uma antes de revelar a próxima. Inimigos e locais vão para a staging area; traições resolvem e são descartadas.

**Passo 3 — Resolução.** Compara-se a **vontade somada dos personagens comprometidos** contra a **ameaça somada de tudo na staging area**:

| Resultado | Efeito |
|---|---|
| Vontade **>** ameaça | Diferença vira **progress tokens**. Se há local ativo, o progresso vai primeiro para ele; o excedente vai para a missão |
| Ameaça **>** vontade | Cada jogador **aumenta seu nível de ameaça** pela diferença |
| Empate | Nada acontece — confirmado pelo exemplo do PDF (vontade 7 × ameaça 7 "endsin a draw") |

> No código: `scenario.gd::resolve_questing()`. O progresso é contado, mas o estágio ainda não avança — ver [mapa regra → código](#mapa-regra--código).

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
| Fases do turno | `Enums.TurnPhase`, `scenario.gd::enter_phase()` | as 7 existem |
| Ameaça inicial pelos heróis | `player.gd::set_threat_level()` | ok (mas usa `+=` acumulando) |
| Recursos por esfera | `player.gd::add_resources()` / `remove_resources()` | parcial |
| Resource match ao jogar | `player.gd::try_to_play()` | ok |
| Comprometer exaurindo | `card.gd::select_for_questing()`, `player.gd::resolve_questing()` | ok |
| Staging: 1 carta por jogador | `scenario.gd::resolve_questing()` | ok |
| Ameaça da staging area | `play_area.gd::current_threat_value()` | ok |
| Resolução da missão | `scenario.gd::resolve_questing()` | ok |
| Mão inicial de 6 | `scenario.tscn::starting_hand_size` | ok |
| Deck respeitando `Nx` | `decklist.gd::parse_card()` | ok |
| Progresso na missão | `scenario.gd::add_quest_progress()` | contado, sem tokens visuais |
| Avançar de estágio | — | não existe |
| Local ativo / exploração | — | não existe |
| Engagement checks | — | não existe |
| Cartas de sombra | `CardData.shadow` guardado | não resolvido |
| Dano e morte | — | não existe |
| Refresh: +1 de ameaça | `scenario.gd` fase Refresh | **faltando** (só renova cartas) |
| Eliminação em 50 de ameaça | — | não existe |

### Divergências conhecidas

**Missão não avança de estágio.** O progresso para nos quest points do lado B da carta atual. Completar o estágio, virar a carta e revelar a próxima ainda não está implementado.

**Fase de Refresh incompleta.** Falta o **+1 de ameaça por rodada**, que é a principal pressão de tempo do jogo — sem ele não há como perder por ameaça.

**Grafia.** O código escreve `exaust`/`exausted`; o termo oficial é **exhaust/exhausted**.
