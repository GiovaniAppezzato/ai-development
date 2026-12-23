---
name: my-cloudflare-setup
description: "Configuração de um domínio na Cloudflare na frente de uma aplicação. Use quando: levar um domínio registrado no Registro.br para a Cloudflare (troca de servidores DNS e DNSSEC); configurar SSL/TLS, HTTPS obrigatório, versão mínima do TLS e cache do navegador; redirecionar o www para o domínio raiz; bloquear o uso do domínio para e-mail; criar um Worker que liga o domínio à origem (site estático num bucket do Cloud Storage, serviço no Cloud Run ou outra estrutura) e desligar os endereços workers.dev; conferir o site no ar. O desenvolvedor faz as ações no painel da Cloudflare e do Registro.br; você guia o caminho no painel em português e confere tudo de fora com consultas públicas. Para criar a origem na GCP (bucket, Cloud Run, service accounts e deploy), use a skill my-gcp-terraform-project. Não use para domínios em outros registradores sem adaptar o passo da troca de DNS, nem para configurar e-mail no domínio."
---

# /my-cloudflare-setup: Domínio na Cloudflare

## Objetivo

Colocar um domínio na frente de uma aplicação já publicada, com a Cloudflare cuidando do DNS, do HTTPS, dos redirecionamentos e do cache:

```
Visitante ──► Cloudflare (DNS, HTTPS, redirecionamentos, cache)
                  └── Worker no domínio raiz ──► origem (bucket, Cloud Run...)
```

A origem já precisa existir e responder antes da etapa do Worker. Se ela ainda não existe, crie primeiro com a skill `my-gcp-terraform-project`.

## Modo de trabalho

- **Quem faz o quê**: você não tem acesso ao painel da Cloudflare nem ao do Registro.br. O desenvolvedor faz as ações; você explica o que cada configuração faz, passa o caminho no painel e confere o resultado de fora.
- **Uma configuração por vez**: para cada item, um resumo curto do que ele faz e por quê, depois o caminho. Espere o desenvolvedor concluir, ou mandar um print, antes de seguir.
- **Painel em português**: use os nomes do painel em português, com o nome em inglês entre parênteses, porque a tradução muda com o tempo. Se o desenvolvedor mandar um print, aponte exatamente onde clicar.
- **Conferência de fora**: confira cada etapa com consultas públicas de DNS, RDAP e `curl`, sem depender do painel.
- **Siga o padrão de outros domínios** da mesma conta quando existirem (configurações, nomes de Workers, decisões como DNSSEC).

Consultas úteis, sem depender de `dig`:

```bash
curl -s "https://dns.google/resolve?name=<DOMINIO>&type=NS"
curl -s "https://dns.google/resolve?name=<DOMINIO>&type=DS"
curl -s -H 'accept: application/dns-json' "https://cloudflare-dns.com/dns-query?name=<DOMINIO>&type=NS"
curl -s "https://rdap.registro.br/domain/<DOMINIO>"
```

O RDAP do Registro.br mostra os servidores DNS cadastrados, se o DNSSEC está ligado e a data da última alteração.

## Fluxo

### 1. Levantar o domínio

Confira no RDAP e no DNS público: os servidores DNS atuais, se há DNSSEC (registro DS) e quais registros existem. Um domínio novo no Registro.br costuma usar `a.auto.dns.br` e `b.auto.dns.br`, com DNSSEC ligado e três registros de e-mail: MX `.`, TXT `v=spf1 -all` e DMARC `p=reject`.

### 2. Adicionar o domínio na Cloudflare

Caminho: **Adicionar um domínio** (*Add a domain*) › domínio › **Verificação rápida de registros DNS** › plano **Free**.

- Na revisão dos registros, mantenha os três de e-mail do Registro.br e apague qualquer A ou CNAME antigo.
- O aviso de que falta um registro A, AAAA ou CNAME no domínio raiz pode ser ignorado: o registro é criado pelo Worker na etapa 7. Não crie nada para o domínio raiz à mão.
- **Continue para ativação** leva à tela com os dois servidores de nomes da Cloudflare. Anote os dois.

### 3. Trocar os servidores DNS no Registro.br

Caminho: registro.br › **Painel** › domínio › seção **DNS** › **Alterar servidores DNS**.

- Preencha **Servidor 1** e **Servidor 2** com os servidores da Cloudflare.
- **Não clique em "+ DNSSEC"**: os campos de DS ficam em branco. Se a chave antiga continuar publicada, os resolvedores que validam DNSSEC recusam as respostas da Cloudflare e o site some para parte das pessoas.
- **Salvar alterações**.

Com DNSSEC ligado, o Registro.br faz a troca em duas fases: primeiro remove o DS, depois espera o cache dele expirar (cerca de 1 hora) e só então publica os servidores novos. Na prática, de 1 a 2 horas. Acompanhe pelo RDAP e pelo DNS público e avise quando:

- o DS sumir;
- o RDAP mostrar os servidores da Cloudflare;
- o DNS público responder os servidores da Cloudflare.

A Cloudflare ativa o domínio sozinha e envia um e-mail. O botão **Verificar nameservers agora** só força a checagem. Enquanto espera, o desenvolvedor já pode fazer a etapa 4.

### 4. SSL/TLS

- **SSL/TLS › Visão geral** › **Configurar**: marque **Completo (Estrito)** (*Full (strict)*), não o "SSL/TLS automático" nem o "Completo", e salve. O "Modo de criptografia atual" deve mostrar **Completo (estrito)**. A conexão fica criptografada até a origem, com certificado verificado; bucket e Cloud Run já têm certificado válido.
- **SSL/TLS › Certificados de borda** (*Edge Certificates*):
  - ligue **Sempre usar HTTPS** (*Always Use HTTPS*);
  - **Versão de TLS mínima**: **TLS 1.2**;
  - deixe o **HSTS** desligado até o site estar estável, porque ele é difícil de desfazer.

### 5. Redirecionar o www

- **DNS › Registros** › **Adicionar registro**: tipo `AAAA`, nome `www`, endereço `100::`, **Status do proxy** ligado (nuvem laranja). O endereço é só um marcador: com o proxy, a Cloudflare atende antes de chegar a ele.
- **Regras › Visão geral** › modelo **Redirecionar de WWW para a raiz** (não confundir com "Redirecionar da raiz para WWW") › **Criar a partir do modelo**:
  - o modelo vem com `https://www.*` para `https://${1}` e código **301**;
  - marque **Preservar string de consulta**;
  - dê um nome claro à regra e clique em **Implantar**.
- Se aparecer o aviso de que o `www` pode não estar com proxy, escolha **Ignorar e implantar regra mesmo assim**. Não crie outro registro.

O `http://www` passa primeiro pelo "Sempre usar HTTPS" e depois cai nesta regra.

### 6. E-mail

Para um domínio que não usa e-mail, os três registros do Registro.br já são a configuração recomendada:

- MX `.`: o domínio não recebe e-mail;
- `v=spf1 -all`: nenhum servidor envia em nome do domínio;
- `_dmarc` com `p=reject`: e-mails falsificados são recusados.

Se não vieram na verificação, crie-os. Não ative o **Email Routing**, que cria registros MX. Se o desenvolvedor quiser e-mail no domínio, esses registros são trocados pelos do provedor de e-mail, fora do escopo desta skill.

### 7. Worker

O Worker liga o domínio à origem. **O código depende da arquitetura planejada**: há dois modelos de referência em `workers/`, e eles devem ser adaptados ao caso, não copiados sem pensar.

| Modelo | Quando usar | O que faz |
|---|---|---|
| `workers/static-bucket.js` | site estático num bucket do Cloud Storage | atende só `GET` e `HEAD`; entrega o `index.html` em `/`; busca cada arquivo pelo caminho exato; responde 404 para o que não existe, mostrando a página em rotas e um 404 simples em arquivos |
| `workers/cloud-run-proxy.js` | aplicação no Cloud Run com servidor próprio (SSR, API) | repassa a requisição ao endereço do Cloud Run, informa o domínio original nos cabeçalhos `X-Forwarded-Host` e `X-Forwarded-Proto` e troca o endereço do Cloud Run pelo domínio nos redirecionamentos |

Pontos a decidir com o desenvolvedor antes de adaptar:

- **SPA com rotas no navegador** (React Router e parecidos): caminhos sem extensão que não existem no bucket devem receber o `index.html` com status **200**, para o roteador montar a tela. O modelo do bucket devolve 404 nesses casos, o certo para um site de página única ou já pré-renderizado, porque evita que endereços inventados sejam indexados como cópias da página.
- **Por que um Worker no Cloud Run**: o Cloud Run escolhe o serviço pelo nome do host e responde 404 para domínios que não conhece. O mapeamento de domínio do Cloud Run está em Preview, a troca de host da Cloudflare só existe no plano Enterprise e o load balancer da GCP tem custo fixo. O Worker é grátis até 100 mil requisições por dia, somando todos os Workers da conta.
- **Outras estruturas**: várias origens, caminhos para APIs diferentes, cabeçalhos extras. Ajuste o código; a lógica do Worker fica restrita à borda (roteamento, cabeçalhos e fallback), e regras de negócio ficam na aplicação.

Antes de entregar, teste o código adaptado localmente com o Node contra a origem real, chamando `worker.fetch(new Request(...))` para os casos principais (página inicial, arquivo, rota inexistente, arquivo inexistente, `HEAD` e `POST`).

Criação no painel:

1. **Computação › Workers e Pages › Criar** › **Começar com Hello World!**, com um nome que siga o padrão da conta, e **Implantar**.
2. **Editar código**: apague o exemplo, cole o código adaptado e **Implantar**.
3. **Domínios** (*Domains & Routes*) › **Adicionar domínio**: subdomínio vazio para o domínio raiz, **Habilitar para: Produção**. A Cloudflare cria o registro DNS do domínio raiz e associa o certificado.
4. No quadro **URL do Worker**, desligue o `workers.dev` de produção e a versão prévia, para o site responder só pelo domínio.

O código do Worker fica no painel, fora do repositório. Registre a versão em uso na documentação do repositório (sem identificadores, se o repositório for público) e atualize quando ele mudar.

### 8. Cache do navegador

**Caching › Configuração** › **TTL de Cache do Navegador** › **Respeitar os cabeçalhos existentes**.

Por padrão, a Cloudflare troca o cache das imagens por 4 horas. Respeitando os cabeçalhos, vale o que a origem define, por exemplo um ano para assets com hash e sem cache para o `index.html` e as imagens de compartilhamento.

### 9. Conferir o site no ar

```bash
curl -4 -sI https://<DOMINIO>/
curl -4 -sI http://<DOMINIO>/
curl -4 -sI https://www.<DOMINIO>/caminho?teste=1
curl -4 -sI https://<DOMINIO>/rota-que-nao-existe
curl -4 -s -o /dev/null -w "%{http_code}\n" -X POST https://<DOMINIO>/
curl -4 -sv -o /dev/null https://<DOMINIO>/ 2>&1 | grep -E "SSL connection|subject:|issuer:|expire date"
```

Espere:

- 200 no domínio, com o conteúdo da aplicação;
- 301 do `http` para o `https` e do `www` para a raiz, preservando caminho e query;
- os cabeçalhos `cache-control` da origem chegando intactos;
- `workers.dev` desligado;
- certificado válido para o domínio, com TLS 1.3.

Use `-4`: no WSL sem IPv6, o `curl` falha ao tentar os endereços IPv6 da Cloudflare, e isso não é problema do site.

## Depois de tudo funcionando

- **DNSSEC**: decida com o desenvolvedor se religa, seguindo o padrão dos outros domínios da conta. Para religar: **DNS › Configurações › Habilitar DNSSEC** na Cloudflare e os dados do DS cadastrados no **+ DNSSEC** do Registro.br. É opcional: o HTTPS já protege contra desvios.
- **Google Search Console**: propriedade do tipo **Domínio**, verificada por um TXT na Cloudflare, e o sitemap enviado.
- **Preview de links**: testar a URL no Post Inspector do LinkedIn, que também atualiza o cache do card.

## Armadilhas conhecidas

- **DS preenchido na troca de DNS**: o domínio para de resolver para quem valida DNSSEC. Os campos ficam em branco na troca.
- **Registro manual no domínio raiz**: conflita com o registro que o Worker cria. Não crie.
- **Modo SSL "Completo" sem estrito ou automático**: aceita qualquer certificado na origem. Fixe em **Completo (estrito)** e confira o modo atual depois de salvar.
- **Regra de redirecionamento**: há dois modelos parecidos, "WWW para a raiz" e "raiz para WWW".
- **Prévia de links em cache**: LinkedIn e WhatsApp guardam o card por um tempo. No LinkedIn, o Post Inspector força a atualização. A imagem de compartilhamento deve ter menos de 300 KB, ou o WhatsApp não mostra a prévia.
- **IPv6 no WSL**: falhas intermitentes de conexão nos testes locais. Teste com `-4`.
