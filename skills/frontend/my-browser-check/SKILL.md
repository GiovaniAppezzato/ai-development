---
name: my-browser-check
description: "Conferência visual e funcional de páginas web com o Chrome real em modo headless, sem instalar ferramentas extras. Use quando: tirar prints de telas em desenvolvimento (desktop e celular) para mostrar ao desenvolvedor; comparar uma tela implementada com um protótipo HTML lado a lado; ler console, exceções e requisições de rede de uma página para investigar um bug; clicar, preencher formulários ou abrir modais antes do print. Funciona no WSL usando o Chrome do Windows (e em Linux ou macOS com o Chrome local). Não use para regressão visual a nível de pixel, suítes E2E permanentes ou fluxos longos e complexos: nesses casos, siga a seção Quando não usar."
---

# /my-browser-check: Prints e Diagnóstico com o Chrome Headless

## Objetivo

Ver a tela como o usuário vê, durante o desenvolvimento, para validar o resultado antes de entregar. A skill usa o Chrome já instalado na máquina, em modo headless, de dois jeitos:

1. **Linha de comando do Chrome**: print rápido de uma URL, sem interação.
2. **DevTools Protocol (CDP)**: um script em PowerShell controla o Chrome por WebSocket para navegar, rodar JavaScript na página, clicar, simular a largura do celular, capturar console e rede e salvar o print.

Os prints servem de apoio à revisão: o desenvolvedor recebe o link da imagem e valida. A comparação com o protótipo é feita olhando as imagens, não por diferença automática de pixels.

## Quando usar

- Conferir o layout de uma tela nova ou alterada, em desktop e no celular.
- Comparar a implementação com um protótipo HTML (por exemplo, arquivos `.dc.html` do Claude Design) na mesma largura.
- Investigar uma tela em branco ou um erro que só aparece no navegador: o script mostra exceções, console e as requisições com status e se vieram de um Service Worker (como o MSW).
- Confirmar um fluxo curto de ponta a ponta, como fazer login e chegar na tela inicial.

## Quando não usar

Esta abordagem é leve e boa para validações pontuais. Ela não substitui ferramentas próprias quando o desenvolvimento é complexo ou exige precisão:

- **Comparação a nível de pixel ou regressão visual**: use Playwright com `expect(page).toHaveScreenshot()`, ou serviços como Chromatic, Percy ou BackstopJS, que geram diferenças automáticas com tolerância configurável.
- **Suítes E2E que ficam no projeto e rodam no CI**: use Playwright ou Cypress, com o código versionado no repositório.
- **Fluxos longos, com muitos passos, esperas condicionais ou arrastar e soltar**: o script executa no máximo duas ações em tempos fixos, sem esperar por elementos. Para isso, use Playwright (ou o Claude in Chrome / browser integrado, quando disponível na sessão).
- **Testes de comportamento de componentes**: continuam nos testes unitários do projeto (Vitest, Jest, Testing Library).

Se a tarefa cair num desses casos, explique ao desenvolvedor por que a abordagem desta skill não basta e proponha a alternativa antes de seguir.

## Pré-requisitos e descoberta do ambiente

1. Descubra onde está o Chrome:
   - **WSL**: `ls "/mnt/c/Program Files/Google/Chrome/Application/chrome.exe"` (o Edge também funciona em `/mnt/c/Program Files (x86)/Microsoft/Edge/Application/msedge.exe`). O Chrome do Windows acessa o `localhost` dos servidores que rodam no WSL.
   - **Linux ou macOS**: `command -v google-chrome chromium` ou o app em `/Applications/Google Chrome.app/Contents/MacOS/Google Chrome`. Nesse caso use o modo 1 direto; o script do modo 2 é PowerShell e foi feito para o Windows.
2. Suba o servidor de desenvolvimento do projeto numa porta livre, em segundo plano, e anote o PID para encerrar depois. Não use a porta que o desenvolvedor já está usando.
3. Salve os prints na pasta de rascunho da sessão (scratchpad). No WSL, converta o caminho com `wslpath -w` antes de passar ao Windows.

## Modo 1: print pela linha de comando

```bash
CHROME="/mnt/c/Program Files/Google/Chrome/Application/chrome.exe"
"$CHROME" --headless=new --disable-gpu --hide-scrollbars \
  --user-data-dir='C:\Temp\chrome-shot-1' \
  --virtual-time-budget=8000 --window-size=1440,900 \
  --screenshot='C:\Temp\tela.png' http://localhost:5173/
cp /mnt/c/Temp/tela.png "$SCRATCHPAD/"
```

- `--virtual-time-budget` avança o relógio da página para scripts e requisições terminarem antes do print.
- Use um `--user-data-dir` novo a cada print, para não reaproveitar cache nem sessão.
- `--dump-dom` no lugar de `--screenshot` imprime o HTML final, útil para conferir se algo renderizou.
- Para a largura do celular, o Chrome headless tem largura mínima. Use o modo 2 com `-Width 390 -Mobile`.

## Modo 2: controle pelo DevTools Protocol

O script fica em `~/.claude/skills/my-browser-check/scripts/cdp.ps1`. Ele abre um Chrome headless próprio, executa os passos, salva o print e encerra o processo e o perfil temporário.

```bash
SCRIPT=$(wslpath -w ~/.claude/skills/my-browser-check/scripts/cdp.ps1)
cd /mnt/c && powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$SCRIPT" \
  -Url http://localhost:5199/login \
  -Seconds 10 -Width 1440 -Height 900 \
  -Action "file:$(wslpath -w "$SCRATCHPAD/login.js")" \
  -Shot "$(wslpath -w "$SCRATCHPAD/tela.png")" \
  -NetworkFilter 'localhost:8000'
```

Rode a partir de `/mnt/c` (o `cmd` e o PowerShell não aceitam um diretório atual dentro do WSL).

| Parâmetro | Para quê |
| --- | --- |
| `-Url` | Página aberta primeiro. |
| `-Seconds` | Quando tirar o print e rodar a verificação (padrão 10). |
| `-Width`, `-Height`, `-Mobile` | Tamanho da tela. Para página inteira, use uma altura grande (por exemplo, 3700). |
| `-Action`, `-ActionAt` | JavaScript executado na página no segundo indicado (padrão 5). |
| `-Action2`, `-Action2At` | Segunda ação, por exemplo um clique depois de navegar (padrão 9). |
| `-Shot` | Caminho Windows do PNG a salvar. |
| `-Check` | Expressão avaliada no fim; o valor sai como `CHECK ...` em JSON. |
| `-NetworkFilter` | Regex de URLs cujas requisições e respostas aparecem na saída. |
| `-Port`, `-Chrome` | Porta de depuração e caminho do executável, se precisar trocar. |

Passe scripts maiores como arquivo com o prefixo `file:` (lidos em UTF-8). Escrever JavaScript com aspas e acentos direto no argumento costuma quebrar entre o bash e o PowerShell.

A saída mostra, conforme acontecem: `console.*`, `EXCEPTION`, `log.*`, `REQUEST`, `RESPONSE` (com `fromServiceWorker`), `FAILED`, `SHOT` e `CHECK`.

### Receitas

- **Entrar logado num app com sessão mock**: na `-Action`, grave a chave de sessão e navegue (`localStorage.setItem('chave', '1'); location.href = '/rota'`). Na `-Action2`, faça o clique que abre o modal.
- **Clicar num botão pelo texto**: `[...document.querySelectorAll('button')].find((b) => b.textContent.includes('Alterar senha')).click()`.
- **Preencher um campo controlado por React** (React Hook Form e similares):

  ```js
  const set = (el, v) => { Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(el, v); el.dispatchEvent(new Event('input', { bubbles: true })) }
  ```

- **Conferir se algo renderizou**: `-Check "document.querySelector('h1')?.textContent"`.
- **Celular**: `-Width 390 -Height 844 -Mobile`.

## Comparar com um protótipo

1. Converta o protótipo para HTML estático quando ele depender de um runtime próprio. Para `.dc.html`:

   ```bash
   python3 -I ~/.claude/skills/my-browser-check/scripts/static-prototype.py prototipo.dc.html /mnt/c/Temp/proto.html --drop toast,del
   ```

   `--drop` remove blocos condicionais (`<sc-if value="{{nome}}">`) como modais e toasts que não devem aparecer.
2. Tire o print do protótipo (modo 1, `file:///C:/Temp/proto.html`) e da implementação na mesma largura e altura.
3. Compare posições, tamanhos, cores, espaçamentos e textos. Corrija o que divergir e tire o print de novo.
4. Lembre que a versão estática perde dados gerados por script no protótipo (listas, valores de exemplo). Compare a estrutura e use os valores do script do protótipo como referência.

## Armadilhas conhecidas

- **Service Worker e `--virtual-time-budget`**: o tempo virtual trava o registro de Service Workers (MSW, PWAs). Com mocks via Service Worker, use o modo 2, que roda em tempo real.
- **Tela em branco não é sempre problema do headless**: antes de culpar a ferramenta, rode o modo 2 com `-NetworkFilter` e leia as exceções. Um caso real foi o roteador consultando a API antes de o MSW ligar.
- **Print antes de carregar**: no modo 1 sem tempo virtual, o print sai no evento `load`, antes de rotas lazy e dados assíncronos.
- **Codificação**: o script força UTF-8 na leitura dos arquivos e na saída. Se ainda aparecerem caracteres quebrados, use seletores sem acentos.
- **Vite com trava de processo**: uma segunda instância do mesmo projeto falha; use `--bypass-lock` e outra porta.
- **Encerrar processos**: encerre o servidor pelo PID, conferindo antes o diretório (`readlink /proc/<pid>/cwd`). Nunca use `pkill -f` com padrões amplos (ele pode encerrar o próprio shell) e nunca encerre o servidor do desenvolvedor.
- **Limpeza**: apague perfis e prints temporários em `C:\Temp` ao terminar. O script já remove o próprio perfil.

## Como reportar ao desenvolvedor

- Envie os prints como links para o caminho completo do arquivo, um por tela ou estado (desktop, celular, modal aberto, protótipo).
- Diga o que foi conferido e o que mudou depois da comparação.
- Seja explícito sobre o que **não** foi verificado (por exemplo, arrastar e soltar, animações, navegadores diferentes do Chrome).
