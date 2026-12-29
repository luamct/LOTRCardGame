# LOTRCardGame

Implementação digital de *The Lord of the Rings: The Card Game* em Godot 4.8, solo ou em rede.

Rodar do código (comando `godot` no PATH):

```
godot --path .                  # abre no menu principal
godot --path . -- windowed      # numa janela, em vez de tela cheia
```

No jogo, **ESC** volta pro menu e **Shift+ESC** fecha direto, de qualquer tela, com a partida salva.

Gerar executáveis em `build/` (pede os export templates da mesma versão do Godot):

```
./tools/build.sh                # macOS, Windows e Linux
./tools/build.sh macos          # só uma
```

Publicar uma versão, que os jogos instalados baixam sozinhos ao abrir:

```
./tools/release.sh prepare      # só monta e confere, em build/release/
./tools/release.sh publish      # GitHub Releases, aberto a qualquer pessoa
```

O build de macOS não é notarizado: na primeira abertura, libere em Ajustes do Sistema > Privacidade e Segurança.

Testes: `./tools/test.sh`. Detalhes do projeto em [CLAUDE.md](CLAUDE.md) e [PLAN.md](PLAN.md).
