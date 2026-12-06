# Zoom Auto Admit

App de barra de menus para **macOS** que admite sozinho quem chega na **sala de espera do Zoom**, para o moderador não precisar ficar clicando em "Admit all" durante a live.

Ele tem uma chave **liga/desliga** e **sempre abre desligado**: enquanto estiver desligado, ninguém é admitido. A ideia é entrar na reunião com antecedência, deixar todo mundo aguardando na sala de espera e só ligar a autoadmissão na hora em que a live começar de verdade.

## Como usar na live

1. Abra o **Zoom Auto Admit** (Spotlight: "Zoom Auto Admit"). Aparece uma porta na barra de menus com o texto **OFF**.
2. Entre na reunião do Zoom normalmente, com a antecedência de sempre. Quem pedir para entrar fica na sala de espera, como hoje.
3. Na hora de começar, **ligue**: clique na porta > **Ligar autoadmissão**, ou use o atalho **⌃⌥⌘A** (Control + Option + Command + A). A porta fica verde, com **ON**.
4. A partir daí, quem estiver na sala de espera e quem chegar depois é admitido em cerca de 1 segundo. O número ao lado de ON conta os cliques de admissão feitos.
5. Para parar, clique de novo (ou ⌃⌥⌘A). Quando a reunião termina, o app **desliga sozinho**.

Não é preciso deixar o Zoom na frente nem manter o mouse parado: o app não usa o mouse nem o teclado. Ele pressiona os botões do Zoom pela API de Acessibilidade do macOS, mesmo com o Zoom em segundo plano ou em tela cheia.

## Travas de segurança

- **Sempre abre desligado.** Fechar e abrir o app nunca o deixa ligado.
- **Só liga durante uma reunião.** Fora de reunião, o comando de ligar é recusado.
- **Desliga sozinho quando a reunião acaba** (em cerca de 2 segundos). Assim ele não fica ligado para a próxima reunião.
- **Desligar vale na hora.** O estado é conferido imediatamente antes de cada clique.
- Um aviso grande aparece na tela toda vez que o app liga ou desliga, e a porta na barra de menus mostra o estado o tempo todo (cinza OFF, verde ON, laranja ON ⚠︎ quando precisa de atenção).

## Instalação

Requisitos: um Mac com macOS 12 ou mais novo e o app do Zoom instalado.

1. **Baixe o projeto.** Nesta página do GitHub, clique no botão verde **Code > Download ZIP** e abra o arquivo baixado (ele vira uma pasta `zoom-auto-admit-main` em Downloads).
2. **Instale as ferramentas da Apple** (só na primeira vez). Abra o app **Terminal**, cole o comando abaixo, aperte Enter e confirme na janela que aparecer. Espere terminar; leva alguns minutos.

   ```bash
   xcode-select --install
   ```

3. **Instale o app.** No Terminal, cole:

   ```bash
   bash ~/Downloads/zoom-auto-admit-main/install.sh
   ```

   Se a pasta estiver em outro lugar, digite `bash ` (com espaço), arraste o arquivo `install.sh` para dentro da janela do Terminal e aperte Enter.

O script compila o app no seu Mac, instala em `~/Applications/ZoomAutoAdmit.app` e abre. Falta um passo manual, que o macOS exige:

**Ajustes do Sistema > Privacidade e Segurança > Acessibilidade > ligar "ZoomAutoAdmit".**

Sem essa permissão o app não consegue enxergar nem pressionar os botões do Zoom (a porta mostra ⚠︎ e o menu oferece um atalho para a tela certa). A permissão passa a valer na hora, sem reabrir o app.

### Atualizar

Baixe o ZIP de novo e rode o `install.sh` outra vez. O macOS amarra a permissão de Acessibilidade a cada compilação, então **é preciso ligar a chave de Acessibilidade outra vez** depois de atualizar (o script zera a permissão antiga para o macOS pedir de novo).

### Desinstalar

```bash
pkill -x ZoomAutoAdmit; rm -rf ~/Applications/ZoomAutoAdmit.app ~/Library/Logs/ZoomAutoAdmit; tccutil reset Accessibility app.zoomautoadmit
```

## O que você precisa saber antes de usar

- **Precisa ser anfitrião ou coanfitrião.** Só eles veem a sala de espera e o botão de admitir.
- **Enquanto estiver ligado, admite qualquer pessoa da sala de espera**, inclusive alguém que você mandou de volta para lá. Para segurar uma pessoa específica, desligue antes.
- **O painel de Participantes precisa existir.** O botão de admitir fica nele. Se o painel estiver fechado, se a sala de espera estiver recolhida, ou se o Zoom estiver minimizado / na "visualização mínima", o app abre, expande ou restaura sozinho em poucos segundos (opção **Manter o painel de Participantes aberto**, ligada por padrão). Se não conseguir, a porta fica laranja com ⚠︎ e um aviso aparece na tela.
- **Minimizar o Zoom com o app ligado faz a janela voltar.** Com a janela minimizada o Zoom aceita o clique de admitir mas não admite ninguém, então o app a restaura. Para trabalhar em outra coisa, deixe o Zoom atrás das outras janelas em vez de minimizar.
- **Vários moderadores podem usar ao mesmo tempo** sem problema; admitir duas vezes a mesma pessoa não faz nada.
- **Só macOS.** No Windows seria preciso outra implementação.
- **Idioma do Zoom:** funciona em qualquer idioma. O app reconhece o painel por identificadores internos do Zoom e lê as traduções dos botões direto do Zoom instalado.
- **Testado com o Zoom 7.2.5 no macOS 27**, em reuniões particulares com um e dois convidados (veja "O que foi testado"). Ainda não foi medido numa live com centenas de pessoas. Depois de uma atualização grande do Zoom, faça um teste rápido antes de usar numa live.

## Menu

| Item | O que faz |
| --- | --- |
| Ligar / Desligar autoadmissão (⌃⌥⌘A) | A chave principal |
| Zoom: em reunião / fora de reunião / fechado | O que o app está enxergando |
| Admissões: N | Cliques de admissão desde que foi ligado (um "Admit all" conta como 1, mesmo admitindo várias pessoas) |
| Manter o painel de Participantes aberto | Abre/restaura o painel sozinho enquanto estiver ligado |
| Salvar diagnóstico do Zoom | Salva a estrutura da tela do Zoom num arquivo, para investigar problemas |
| Abrir pasta de logs | `~/Library/Logs/ZoomAutoAdmit` |

Também dá para controlar por URL (útil para Stream Deck, Atalhos, Raycast):

```bash
open -g "zoomautoadmit://on"
```

```bash
open -g "zoomautoadmit://off"
```

`zoomautoadmit://toggle` alterna. As mesmas travas valem: `on` fora de reunião é recusado.

## Problemas comuns

| Sintoma | O que fazer |
| --- | --- |
| Porta com ⚠︎ e não liga | Falta a permissão de Acessibilidade (veja Instalação). Depois de atualizar, é preciso ligar a chave de novo. |
| "Entre na reunião do Zoom antes de ligar" | O app só liga com uma reunião em andamento. |
| ON ⚠︎ laranja | O app não achou o painel de Participantes. Abra o painel no Zoom (botão Participants). |
| Ligado, mas ninguém é admitido | Confira se você é anfitrião/coanfitrião. Use **Salvar diagnóstico do Zoom** com alguém na sala de espera e veja o log. |
| Recusa ligar mesmo dentro de uma reunião | Uma versão nova do Zoom pode ter mudado o menu que o app usa para detectar a reunião. Saída de emergência: `defaults write app.zoomautoadmit autoOff -bool false` e reabra o app. **Atenção:** isso desativa as travas "só liga em reunião" e "desliga quando a reunião acaba"; desligue na mão ao terminar e desfaça com `defaults delete app.zoomautoadmit autoOff`. |

O log fica em `~/Library/Logs/ZoomAutoAdmit/zoomautoadmit.log` e registra cada vez que o app ligou, desligou e admitiu. Os arquivos de diagnóstico contêm nomes dos participantes; eles ficam só no seu Mac — não os coloque no repositório.

## O que foi testado

Em reuniões particulares de teste (Zoom 7.2.5, macOS 27, conta gratuita), com convidados entrando pelo navegador:

| Situação | Resultado |
| --- | --- |
| App desligado, convidados aguardando | Ninguém admitido |
| Ligar com 1 pessoa aguardando | Admitida em cerca de 1 s (botão "Admit") |
| Ligar com 2 pessoas aguardando | As duas admitidas com um clique em "Admit all", 0,4 s depois de ligar, sem pedido de confirmação |
| Zoom em segundo plano, painel solto ou encaixado, tela cheia | Admite normalmente |
| Sala de espera recolhida | O app expande e admite |
| Painel de Participantes fechado | O app reabre em cerca de 5 s |
| Zoom minimizado / visualização mínima | O app restaura em cerca de 3 s |
| Fim da reunião | Desliga sozinho em menos de 1 s depois de detectar |
| Ligar fora de reunião | Recusado |

### Como testar sem risco

Nunca teste numa reunião oficial. Use uma reunião sua, particular:

1. No Zoom, **New meeting** e, em **Host tools**, ligue **Waiting room**.
2. Entre como convidado pelo navegador em `https://app.zoom.us/wc/join/<ID>` (ID e senha aparecem em Participants > Invite).
3. Para testar o "Admit all" são precisos **dois convidados em navegadores diferentes** (ex.: Chrome anônimo e Safari privado). Duas janelas do mesmo navegador contam como uma pessoa só: a segunda derruba a primeira.
4. Confira que nada acontece com o app desligado; depois ligue e veja o log.

## Como funciona

Um único arquivo Swift ([Sources/main.swift](Sources/main.swift)), sem dependências.

- A cada segundo (ligado), localiza a lista de participantes do Zoom pela árvore de Acessibilidade e lê só o topo dela, onde fica a sala de espera. Se houver "Admit all", pressiona; se houver uma pessoa só, pressiona o "Admit" dela.
- Detecta reunião em andamento pelo menu "Meeting", que o Zoom só mostra durante uma reunião.
- Não captura a tela, não simula mouse/teclado e não usa rede.

Arquivos: [build.sh](build.sh) compila e gera `build/ZoomAutoAdmit.app`; [install.sh](install.sh) instala; [tools/make-icon.swift](tools/make-icon.swift) gera o ícone.
