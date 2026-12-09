# Elemental Arena

Jogo de luta 2D 1v1 para Android, feito em **Godot 4.7.2** (GDScript com tipagem estática,
renderizador *GL Compatibility*). Fogo contra Gelo: **Fabrício** (armadura carmesim e dourada)
enfrenta **Fábio** (safira, branco e prata) na arena **Floresta Destruída**. Dá para jogar contra a
CPU em três dificuldades ou contra um amigo pelo Wi-Fi local, sem internet.

![Arena](assets/stages/destroyed_forest/preview.png)

## Índice
- [Recursos](#recursos)
- [Controles](#controles)
- [Golpes e energia](#golpes-e-energia)
- [Regras de combate](#regras-de-combate)
- [Inteligência artificial](#inteligência-artificial)
- [Multiplayer Wi-Fi local](#multiplayer-wi-fi-local)
- [Estrutura do projeto](#estrutura-do-projeto)
- [Como compilar o APK](#como-compilar-o-apk)
- [Testes automatizados](#testes-automatizados)
- [Assets gerados](#assets-gerados)
- [Status do ambiente](#status-do-ambiente)

## Recursos
- Dois lutadores com 23 animações cada: as 21 obrigatórias, mais queda e levantar.
- Combate determinístico em 60 Hz com HFSM, pushbox, hitbox e hurtbox separadas, hitstop,
  i-frames no rolamento, buffer de entrada de 100 ms, combos com cancelamento e knockdown no
  4º golpe do combo.
- **HUD**:
  - Barras de vida com rastro atrasado, que ficam vermelhas e pulsando com 50 ou menos.
  - Barras de energia com marcador em 50 e aura em 100.
  - Indicador **ESPECIAL PRONTO!**, contador de combo, cronômetro de 99 s, rounds (melhor de 3)
    e botão de pausa.
- **Controles touch multitoque**:
  - Joystick de 8 direções (zona morta 0,22) e botões em diamante.
  - Botões encolhem para 0,90 ao toque e mostram a recarga da Magia Fraca e a energia da Forte.
  - Zona C+B para o Especial com um dedo.
  - Tamanho (80–130%) e opacidade configuráveis.
- **Arena "Floresta Destruída"**: 6 camadas Parallax2D, brasas, cinzas, folhas e fumaça
  (quantidade conforme a qualidade gráfica), relâmpagos, luzes de fogo (qualidade Alta) e paredes
  invisíveis. Tudo configurado por `StageData` (`.tres`).
- **Telas**: Menu, Modo, Lobby LAN, Seleção de Lutador, Votação de Arena, Batalha (intro VS e
  3-2-1-GO!), Pausa, Resultado e Configurações.
- **Interface responsiva** para 16:9, 19,5:9 e 20:9, respeitando a área segura (entalhe e barra
  de gestos). As telas de seleção têm 3 zonas:
  - Cabeçalho com **< VOLTAR**, título e modo.
  - Conteúdo central, que fica sempre centralizado e encolhe se não couber.
  - Barra de ação fixa com os botões **CONFIRMAR LUTADOR** e **CONFIRMAR CENÁRIO**, que nunca
    saem da tela.
- **Configurações** salvas em `user://settings.cfg`: volumes, qualidade (Baixa, Média ou Alta),
  FPS (30 ou 60), tamanho e opacidade dos controles, vibração e nome do jogador.
- **Desempenho**:
  - *Object pooling* de projéteis, meteoros e efeitos.
  - Partículas em 40%, 75% ou 100% conforme a qualidade.
  - Resolução base 1280x720 (`canvas_items` + `expand`), com respeito à área segura (*notch*).

## Controles
| Entrada | Ação |
|---|---|
| Joystick ↑ | Pular |
| Joystick ↓ | Agachar |
| Joystick ↖ ↗ | Pulo diagonal |
| Joystick ↙ ↘ | Rolamento (com i-frames) |
| Segurar **para trás** (longe do oponente) | Defender |
| Toque duplo para frente | Correr |
| **D** (esquerda) | Soco |
| **A** (baixo) | Chute |
| **B** (direita) | Magia Fraca |
| **C** (cima) | Magia Forte |
| **C + B** (janela de 55 ms ou a zona "C+B") | Especial |

Teclado (para testar no PC): WASD ou setas, **J** soco, **K** chute, **L** magia fraca,
**I** magia forte, **U** especial, **Esc** ou **P** pausa.

## Golpes e energia
| Golpe | Botão | Dano | Custo | Observação |
|---|---|---|---|---|
| Soco | D | 5 | – | startup de 4 quadros |
| Chute | A | 5 | – | startup de 6 quadros |
| Magia Fraca | B | 25 | 0 | recarga de 0,85 s |
| Magia Forte | C | 50 | 50 | carga de 0,42 s, derruba |
| Especial ("Fúria Elemental") | C+B | 75 | 100 | exige **vida ≤ 50** e **energia = 100**, com o acorde C+B dentro de **55 ms** |

**Energia**:
- Cada lutador começa com 100 de vida e 100 de energia.
- A energia regenera **+2/s**.
- Ganhos extras: **+5** ao acertar um golpe corpo a corpo, **+3** ao defender e **+4** ao receber dano.
- O máximo é 100.

## Regras de combate
- **Sem dano duplicado.** Cada ataque recebe um `attack_instance_id` único, e a hurtbox
  memoriza os IDs que já processou.
- **Trocas simultâneas.** Todos os acertos de um tick são coletados primeiro e aplicados depois.
- **Choque de projéteis:**
  - Fraca contra Fraca: as duas se anulam.
  - Forte contra Fraca: a Forte atravessa.
  - Forte contra Forte: as duas se anulam.
- **Hitstop:** 45 ms (soco e chute), 75 ms (Fraca), 110 ms (Forte) e 160 ms (Especial).
- **Defesa direcional** (segurar para trás):
  - Bloqueia 100% do corpo a corpo e da Magia Fraca.
  - Bloqueia 80% da Magia Forte e do Especial.
  - Nunca é ativada durante ataques, pulos ou rolamentos.
- **Especial:** congela o adversário por 0,7 s (*super flash*). Em seguida cai um meteoro
  elemental que persegue o alvo e causa dano em área.

## Inteligência artificial
A dificuldade muda **apenas a percepção e as decisões**. Vida, dano e velocidade são os mesmos
para todos.

| Dificuldade | Reação | Defesa | Comportamento |
|---|---|---|---|
| Fácil | 380–520 ms | 15% | agressividade de 28% |
| Médio | 200–280 ms | 50% | combos de 2 golpes |
| Difícil | 95–145 ms | 80% | rola através de magias, combo D→A→C, guarda 100 de energia para o Especial quando a vida chega a 50 ou menos |

A IA enxerga o mundo através de um histórico atrasado pelo seu tempo de reação, como um jogador
humano. Ela gera as mesmas entradas (direcional e botões) que os controles touch.

## Multiplayer Wi-Fi local
1. Os dois aparelhos precisam estar na mesma rede Wi-Fi ou no mesmo hotspot.
2. Abra **Jogar → Wi-Fi Local**. Os jogadores aparecem sozinhos na lista: a descoberta usa
   broadcast UDP na porta **42777**, com anúncio JSON a cada 1 s e expiração em 4 s.
3. Toque em **Convidar**, ou digite o IP do outro aparelho em **Convidar por IP**.
4. O convidado tem **20 s** para tocar em **Aceitar** ou **Recusar**.
5. Quem convidou vira o **host autoritativo** e roda a sessão ENet na porta **42778**. O host
   simula a partida e envia *snapshots* a 60 Hz, além de eventos confiáveis. O cliente envia
   apenas as entradas e interpola o estado recebido.
6. Situações tratadas:
   - Desconexão e queda do Wi-Fi: há tempo limite do ENet e aviso de "conexão instável".
   - App em segundo plano (`NOTIFICATION_APPLICATION_PAUSED`): o host pausa e espera o outro
     jogador voltar.
   - Revanche: só começa quando os dois jogadores pedem.
   - Seleção de lutador: cada jogador toca em **CONFIRMAR LUTADOR**. O botão mostra
     "AGUARDANDO ADVERSÁRIO..." até o outro confirmar; **ALTERAR** desfaz a confirmação.
   - Votação de arena: cada jogador toca em **CONFIRMAR CENÁRIO**, e a luta só começa depois dos
     dois votos. A maioria vence. Em caso de empate, o host sorteia com uma semente determinística
     e todos os aparelhos chegam ao mesmo resultado.

## Estrutura do projeto
```
assets/            sprites (lutadores, VFX, UI), arena e áudio, todos gerados por script
scripts/           build_apk.sh
tools/             generate_assets.py (gerador de assets) e run_tests.sh
src/autoload/      EventBus, SettingsManager, AudioManager, GameManager, NetworkManager
src/core/          InputUtils, LanProtocol, StageVote
src/data/          AttackData, FighterData, StageData, ContentRegistry e recursos .tres
src/combat/        FighterController (HFSM), CombatWorld, Hitbox/Hurtbox, projéteis, meteoro, pools
src/ai/            AIController
src/camera/        BattleCamera
src/stages/        BattleStage (Parallax2D, partículas, paredes)
src/ui/            telas, HUD, controles touch, modais
src/tests/         test_suite.gd (entrada) e test_cases.gd
```
Para adicionar um lutador ou uma arena, crie o `.tres` e registre o caminho em
`src/data/ContentRegistry.gd`.

## Como compilar o APK
O pipeline oficial é o GitHub Actions (`.github/workflows/build-android.yml`). Ele roda em todo
push para `main` e também manualmente (*workflow_dispatch*), com estes passos:

1. Instala o JDK 17, o Android SDK (`build-tools;36.1.0` e `platforms;android-36`), o Godot 4.7.2
   e os export templates.
2. Importa o projeto e roda a suíte de testes.
3. Exporta o `ELEMENTAL_ARENA.apk` (arm64-v8a + armeabi-v7a).
4. Publica o APK como **Artifact** e como **GitHub Release**.

### Assinatura de release (opcional)
Cadastre estes *secrets* no repositório (Settings → Secrets and variables → Actions):

| Secret | Conteúdo |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | a keystore em base64 (`base64 -w0 release.keystore`) |
| `ANDROID_KEYSTORE_ALIAS` | o alias da chave |
| `ANDROID_KEYSTORE_PASSWORD` | a senha da keystore e da chave |

- **Com os secrets:** o CI gera um APK de **release** assinado. A keystore só existe no disco
  temporário do runner, e nenhuma chave ou senha vai para o repositório.
- **Sem os secrets:** o CI gera um APK de **debug**, assinado com uma keystore de debug
  descartável.

Para criar uma keystore de release:
```bash
keytool -genkeypair -v -keystore release.keystore -alias elementalarena -keyalg RSA -keysize 2048 -validity 10000
```

### Build local (Linux ou macOS)
```bash
export JAVA_HOME=/caminho/do/jdk-17
export ANDROID_HOME=/caminho/do/android-sdk   # com build-tools e platforms instalados
export GODOT=/caminho/do/Godot_v4.7.2-stable  # export templates 4.7.2 instalados
bash scripts/build_apk.sh                     # gera build/ELEMENTAL_ARENA.apk
```
Para gerar um APK de release localmente, defina também `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`,
`GODOT_ANDROID_KEYSTORE_RELEASE_USER` e `GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD`.

**Configuração do export:** app "Elemental Arena", pacote `com.elementalarena.game`, paisagem,
arm64-v8a e armeabi-v7a, com as permissões INTERNET, ACCESS_NETWORK_STATE, ACCESS_WIFI_STATE e
CHANGE_WIFI_MULTICAST_STATE (e VIBRATE, usada pelo feedback háptico).

## Testes automatizados
```bash
godot --headless --path . --import
godot --headless --path . --script res://src/tests/test_suite.gd
# ou, com verificação de erros de script no log:
bash tools/run_tests.sh
```
A suíte cobre 10 categorias:
1. Carregamento de recursos e cenas (todas as telas rodam alguns quadros).
2. Tabela de dano, conferida nos dados e em simulação.
3. Energia: valores iniciais, regeneração, ganhos e limite.
4. Condição tripla do Especial: falha com vida 51 ou energia 99, e a janela de 55 ms é respeitada.
5. Prevenção de dano duplicado.
6. Defesa direcional: 100% ou 80% bloqueado, e nada é bloqueado durante ataque, pulo ou rolamento.
7. IA nas três dificuldades: perfis, distribuição de reação e defesa, atributos inalterados e
   esquiva de projéteis.
8. Serialização de pacotes LAN, snapshot host→cliente e desempate determinístico da votação.
9. Persistência e validação das configurações.
10. Interface responsiva e fluxo de navegação:
    - Em 1280x720 (16:9), 1600x720 (20:9) e 2400x1080 (20:9), os botões CONFIRMAR LUTADOR e
      CONFIRMAR CENÁRIO e todos os botões das demais telas ficam inteiros dentro da tela, e os
      cards ficam centralizados.
    - Com cliques reais, percorre seleção → confirmação → cenário → 3, 2, 1, GO! → luta, nos modos
      VS CPU e LAN (host e cliente, incluindo empate na votação).

O processo sai com código 0 quando todos os testes passam, e com 1 quando algum falha.

## Assets gerados
Todos os sprites, a arena, a interface, os efeitos sonoros e as músicas são originais, gerados
proceduralmente por `tools/generate_assets.py` (Python 3, Pillow e NumPy):
```bash
python tools/generate_assets.py
```

## Status do ambiente
- O projeto foi escrito numa máquina sem Godot, JDK ou Android SDK. Por isso, a validação do
  projeto (importação e testes) e a compilação do APK rodam **no GitHub Actions**.
- O status real de cada build fica na aba **Actions** do repositório. Quando um build passa, o APK
  aparece em **Releases**.
