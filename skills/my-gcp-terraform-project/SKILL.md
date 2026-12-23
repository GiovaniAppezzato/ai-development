---
name: my-gcp-terraform-project
description: "Inclusão de um projeto do GCP numa base de Terraform que já existe (projeto de bootstrap com bucket de estado e Workload Identity Federation para o GitHub Actions). Use quando: criar um projeto novo para um negócio, cliente ou ambiente (prd, dev), ou preparar um projeto que já existe, para ser gerenciado por Terraform; criar a service account de Terraform desse projeto com as permissões no bucket de estado e no projeto; liberar o repositório do GitHub para assumir essa service account; montar a estrutura do Terraform e o workflow de infraestrutura no repositório; configurar as variáveis do repositório; remover um projeto da base. Gera os comandos gcloud com valores literais e confere o resultado com comandos de leitura. Para montar a base do zero, use a skill my-gcp-terraform-foundation. Para colocar um domínio da Cloudflare na frente da aplicação, use a skill my-cloudflare-setup. Não use para escrever os recursos de aplicação no Terraform."
---

# /my-gcp-terraform-project: Novo Projeto na Base de Terraform

## Objetivo

Adicionar um projeto à base de Terraform existente, deixando-o pronto para o pipeline do repositório:

```
Projeto de bootstrap
├── Bucket de estado ─────────► novo prefixo: <PROJECT_ID>/
├── WIF (pool e provedor) ────► já existe, não muda
└── Nova service account ─────► sa-tf-<negocio>-<ambiente>
        ├── pode ser assumida só pelo repositório do projeto
        ├── lê e grava apenas o prefixo do projeto no bucket
        └── Owner no novo projeto
```

Cada projeto tem a sua service account. Dev e prd são projetos diferentes, então têm service accounts diferentes: o pipeline de dev não alcança a produção.

A service account do Terraform recebe `Owner` no projeto que gerencia. Com isso, ela cria qualquer recurso e qualquer permissão dentro dele, e tudo o que é do projeto (APIs, recursos, permissões das aplicações, acesso público, WIF das aplicações) fica declarado no Terraform. A preparação desta skill é feita uma única vez por projeto; depois dela, nenhum recurso novo exige voltar ao `gcloud`.

## Modo de trabalho

- **Comandos de criação**: apresente prontos para copiar, com valores literais, sem variáveis de shell. Se o desenvolvedor pedir que você mesmo execute, execute seguindo exatamente o resumo aprovado.
- **Comandos de leitura**: rode você mesmo para conferir cada etapa.
- **Uma etapa por vez**: entregue, aguarde, confira e siga.
- **Nada destrutivo sem pedido**: remoções são apresentadas e explicadas, nunca executadas por você.
- **Siga o padrão existente**: antes de criar nomes ou arquivos, olhe outro projeto da mesma base (service accounts, condições do bucket, repositórios com Terraform) e repita o padrão.

Se o `gcloud` estiver no Windows e você rodar no WSL:

```bash
cd /mnt/c && powershell.exe -NoProfile -Command "gcloud projects list 2>&1"
```

## Fluxo

### 1. Descobrir a base existente

Levante os valores da base com comandos de leitura, sem perguntar o que dá para descobrir:

```bash
gcloud organizations list
gcloud resource-manager folders list --organization=<ORG_ID>
gcloud projects list --format="table(projectId,name,projectNumber,parent.type,parent.id)"
gcloud storage buckets list --project=<BOOTSTRAP_ID> --format="value(name)"
gcloud iam workload-identity-pools providers describe github --project=<BOOTSTRAP_ID> --location=global --workload-identity-pool=github --format="yaml(name,attributeCondition,attributeMapping)"
gcloud iam service-accounts list --project=<BOOTSTRAP_ID> --format="table(email,displayName)"
gcloud storage buckets get-iam-policy gs://<BUCKET> --format=json
gcloud billing accounts list
```

Identifique: ID da organização, pastas, projeto de bootstrap e o número dele, bucket de estado, condição do provedor (o dono do GitHub aceito), service accounts existentes e o nome de exibição delas, títulos das condições no bucket de estado e a conta de faturamento.

Use os nomes que já existem na base, mesmo que não sigam a convenção da skill `my-gcp-terraform-foundation`: ela é uma sugestão, e o que importa é manter o padrão que o desenvolvedor adotou.

### 2. Definir o projeto com o desenvolvedor

Confira primeiro se o projeto já existe na lista do passo anterior. Se existir, confira a pasta e o faturamento e pule a criação (passo 3):

```bash
gcloud billing projects describe <PROJECT_ID> --format="value(billingEnabled,billingAccountName)"
```

Pergunte só o que faltar:

- **Pasta** (negócio ou empresa). Se não existir, crie antes com a skill `my-gcp-terraform-foundation`.
- **Nome do negócio ou cliente** e **ambiente** (`prd`, `dev`).
- **Repositório do GitHub** que vai rodar o Terraform. Ele precisa pertencer ao dono aceito pelo provedor do WIF. Use o nome atual: se o repositório for renomeado depois, as permissões param de funcionar (veja as armadilhas).
- **Conta de faturamento**, se o projeto for novo.

Para um projeto novo, gere o ID com sufixo numérico, seguindo o padrão dos projetos existentes, e confira o tamanho (máximo de 30):

```bash
python3 -c "import secrets; i='prj-<negocio>-<ambiente>-'+''.join(secrets.choice('0123456789') for _ in range(4)); print(i, len(i))"
```

Monte o nome da service account no padrão `sa-tf-<negocio>-<ambiente>`, com no máximo 30 caracteres. Abrevie o negócio se precisar.

Apresente o resumo para aprovação:

| Item | Valor |
|---|---|
| Pasta | `<Nome da pasta>` (`<FOLDER_ID>`) |
| Projeto (nome e ID) | `<PROJECT_ID>` (novo ou existente) |
| Service account | `<SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com` |
| Repositório | `<DONO>/<REPOSITORIO>` |
| Prefixo do estado | `<PROJECT_ID>/` |
| Condição no bucket | `prefixo-<negocio>-<ambiente>` |

### 3. Criar o projeto e vincular o faturamento

Só para projeto novo:

```bash
gcloud projects create <PROJECT_ID> --name="<PROJECT_ID>" --folder=<FOLDER_ID>
gcloud billing projects link <PROJECT_ID> --billing-account=<BILLING_ACCOUNT_ID>
```

Se o ID estiver em uso, gere outro sufixo.

As APIs do projeto, inclusive a Cloud Resource Manager, não são habilitadas aqui: elas ficam no Terraform (passo 8). A Service Usage, que liga as outras APIs, já vem ativa em todo projeto novo.

### 4. Criar a service account

```bash
gcloud iam service-accounts create <SA_NAME> --project=<BOOTSTRAP_ID> --display-name="Terraform <Negócio> (<ambiente>)"
```

Siga o nome de exibição das service accounts que já existem no bootstrap.

### 5. Dar as permissões

a) Só o repositório do projeto pode assumir a service account:

```bash
gcloud iam service-accounts add-iam-policy-binding <SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com --project=<BOOTSTRAP_ID> --role="roles/iam.workloadIdentityUser" --member="principalSet://iam.googleapis.com/projects/<BOOTSTRAP_NUMBER>/locations/global/workloadIdentityPools/github/attribute.repository/<DONO>/<REPOSITORIO>"
```

b) Acesso ao bucket de estado, limitado ao prefixo do projeto:

```bash
gcloud storage buckets add-iam-policy-binding gs://<BUCKET> --member="serviceAccount:<SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com" --role="roles/storage.objectAdmin" --condition="title=prefixo-<negocio>-<ambiente>,expression=resource.type == 'storage.googleapis.com/Bucket' || resource.name.startsWith('projects/_/buckets/<BUCKET>/objects/<PROJECT_ID>/')"
```

A service account consegue listar o bucket, mas só lê e grava os arquivos do próprio prefixo. O título da condição precisa ser diferente para cada projeto.

c) Poder total no projeto:

```bash
gcloud projects add-iam-policy-binding <PROJECT_ID> --member="serviceAccount:<SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com" --role="roles/owner" --condition=None
```

Explique se perguntarem:

- **Por que `Owner`**: `Editor` não altera políticas de permissão de recursos (deixar um Cloud Run público, ligar uma service account de aplicação ao WIF, permitir que uma service account use outra). Com `Editor`, cada recurso desses exigiria ampliar a service account na mão. `Owner` cobre tudo de uma vez.
- **O que continua isolado**: o `Owner` vale só neste projeto, o acesso ao bucket fica limitado ao prefixo e só o repositório liberado assume a service account.
- **O risco aceito**: o pipeline pode fazer qualquer coisa no projeto, inclusive excluí-lo e dar permissões. A proteção é revisar o `plan` antes do merge.
- **Por que isso fica fora do repositório**: são as únicas coisas que o Terraform não consegue fazer por si mesmo, porque precisam existir antes de ele rodar. Ficando no bootstrap, um PR não consegue ampliar o poder do pipeline, e uma mudança errada não tranca o Terraform para fora. Todo o resto do projeto fica no repositório.

Se o passo 5 disser que a service account não existe, espere alguns segundos e repita.

### 6. Conferir

```bash
gcloud projects describe <PROJECT_ID> --format="yaml(projectId,name,projectNumber,parent)"
gcloud billing projects describe <PROJECT_ID> --format="value(billingEnabled)"
gcloud iam service-accounts get-iam-policy <SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com --project=<BOOTSTRAP_ID> --format=json
gcloud storage buckets get-iam-policy gs://<BUCKET> --format=json
gcloud projects get-iam-policy <PROJECT_ID> --flatten="bindings[].members" --filter="bindings.members:<SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com" --format="value(bindings.role)"
```

Os papéis `legacyBucket...` e `legacyObject...` que aparecem no bucket são os padrão do GCP para os papéis básicos do projeto de bootstrap; não precisam ser alterados.

### 7. Configurar as variáveis do repositório

O workflow de infraestrutura precisa só destas variáveis, que são comuns do GitHub, não segredos:

| Variável | Valor |
|---|---|
| `GCP_WORKLOAD_IDENTITY_PROVIDER` | `projects/<BOOTSTRAP_NUMBER>/locations/global/workloadIdentityPools/github/providers/github` |
| `GCP_TERRAFORM_SERVICE_ACCOUNT` | `<SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com` |

O ID do projeto, a região e o repositório ficam no `terraform.tfvars`, e o bucket de estado no `backend.tf`. Com dev e prd no mesmo repositório, use um sufixo por ambiente (`_PRD`, `_DEV`).

Com autorização, configure pelo `gh`:

```bash
gh variable set GCP_WORKLOAD_IDENTITY_PROVIDER --repo <DONO>/<REPOSITORIO> --body "projects/<BOOTSTRAP_NUMBER>/locations/global/workloadIdentityPools/github/providers/github"
gh variable set GCP_TERRAFORM_SERVICE_ACCOUNT --repo <DONO>/<REPOSITORIO> --body "<SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com"
```

Quando a aplicação tiver o próprio workflow de deploy, as variáveis dele (service account de deploy, bucket, URL do site) entram junto, com os valores que o Terraform entregar nos outputs.

### 8. Montar o Terraform no repositório

Estrutura, um diretório por ambiente:

```text
infra/terraform/
├── .gitignore                 # .terraform/, *.tfstate, planos e overrides
└── environments/
    └── prd/
        ├── backend.tf         # bucket de estado e prefixo do projeto
        ├── versions.tf        # versão do Terraform e do provider google
        ├── providers.tf       # provider com project_id e region
        ├── variables.tf       # project_id, region, github_repository, workload_identity_pool
        ├── terraform.tfvars   # valores do ambiente
        ├── main.tf            # APIs do projeto
        ├── ...                # demais arquivos, um por serviço ou recurso compartilhado
        ├── outputs.tf         # nomes que os workflows de deploy precisam
        └── .terraform.lock.hcl
```

- **`backend.tf`**: o bloco `backend` não aceita variáveis, então os valores ficam literais. O pipeline roda só `terraform init`, sem `-backend-config`.

  ```hcl
  terraform {
    backend "gcs" {
      bucket = "<BUCKET>"
      prefix = "<PROJECT_ID>"
    }
  }
  ```

- **`main.tf`**: um `google_project_service` com `for_each` e `disable_on_destroy = false`, listando as APIs que o projeto usa. Inclua sempre `cloudresourcemanager.googleapis.com` (necessária quando o Terraform altera permissões do próprio projeto) e `iam.googleapis.com`, mais as da aplicação (`storage`, `run`, `artifactregistry`...). Os recursos devem ter `depends_on` nessas APIs.
- **Um arquivo por aplicação** (`admin.tf`, `storefront.tf`, `portfolio.tf`): cada um com os recursos dela e a service account de deploy, que só o repositório assume (`principalSet://.../attribute.repository/<DONO>/<REPOSITORIO>`) e só tem permissão no recurso que publica. Recursos compartilhados ficam em arquivos próprios.
- **`.terraform.lock.hcl`**: gerado no `terraform init`, é versionado para fixar a versão do provider.
- Antes de subir, rode localmente, se as credenciais permitirem, `terraform fmt -check -recursive`, `terraform init`, `terraform validate` e `terraform plan -lock=false`. O `plan` só lê.

Workflow `.github/workflows/infra.yml`:

- Dispara em `pull_request` e em `push` na `main` com mudanças em `infra/terraform/**` ou no próprio workflow, e em `workflow_dispatch`.
- `permissions` com `contents: read` e `id-token: write`, e `concurrency` por ambiente sem cancelar execuções em andamento.
- Passos: checkout, `hashicorp/setup-terraform` com a versão fixa e `terraform_wrapper: false`, `google-github-actions/auth` com as duas variáveis do passo 7, `fmt -check`, `init`, `validate` e `plan -out=tfplan`.
- `apply -auto-approve tfplan` só no push para a `main` e no disparo manual.

Copie de outro repositório da mesma base quando existir, para manter o padrão.

### 9. Primeiro push

- Suba primeiro o Terraform com o `infra.yml`, sem o workflow de deploy da aplicação. Espere o `apply` terminar e confira os recursos. Só então suba o workflow de deploy. Se os dois subirem juntos, o deploy pode rodar antes de o `apply` criar o que ele usa.
- A condição de acesso ao bucket de estado só é testada de verdade no primeiro `terraform init` do pipeline. Se ela barrar alguma operação, ajuste a expressão.
- Se o primeiro deploy falhar com `iam.serviceAccounts.getAccessToken` negado, confira a permissão da service account de deploy. Se estiver correta, é a propagação do IAM: rode de novo só o job que falhou depois de alguns minutos.

## Repositório público ou com colaboradores

A liberação por `attribute.repository` aceita tokens de qualquer branch e de qualquer workflow do repositório. Com só o dono tendo escrita, isso é seguro: pull requests de forks não recebem o token do WIF. Mas, se outra pessoa tiver acesso de escrita, ela pode alterar um workflow numa branch e assumir a service account do Terraform, que é `Owner`.

Antes de adicionar colaboradores com escrita, restrinja as service accounts a um environment do GitHub:

1. Crie o environment `production` no repositório, liberado só para a branch `main` (deployment branch policy).
2. Use esse environment nos jobs de `apply` e de deploy.
3. Troque a liberação das service accounts pelo subject do environment, que já vem mapeado em `google.subject`, sem mudar o provedor compartilhado:

   ```text
   principal://iam.googleapis.com/projects/<BOOTSTRAP_NUMBER>/locations/global/workloadIdentityPools/github/subject/repo:<DONO>/<REPOSITORIO>:environment:production
   ```

   A do Terraform muda no bootstrap, com `gcloud`; as de deploy, no Terraform.
4. Nos pull requests, o `infra.yml` passa a rodar só `fmt` e `validate`, sem acesso à GCP; o `plan` e o `apply` rodam na `main`, dentro do environment.

Proteja também a `main` com um ruleset (sem exclusão, sem force push e com pull request aprovado, com bypass para o dono) e exija aprovação para workflows de colaboradores externos.

## Armadilhas conhecidas

- **Repositório renomeado**: o token do GitHub traz o nome atual do repositório, e as liberações usam o nome. Ao renomear, atualize a liberação da service account do Terraform (bootstrap), o `github_repository` no `terraform.tfvars` e o remoto do Git.
- **Permissão recém-criada**: service accounts e permissões podem levar alguns segundos, às vezes minutos, para valer. Repita o comando ou o job.
- **Condição do bucket de estado**: o título precisa ser único por projeto, e a expressão só é testada no primeiro `init` do pipeline.
- **Nome de bucket**: é único no mundo e não pode ser renomeado. Defina antes de criar, seguindo o padrão `gcs-<negocio>-<aplicacao>-<sufixo>` dos outros buckets.

## Próximos passos

Para colocar um domínio na frente da aplicação (DNS, HTTPS, redirecionamentos e um Worker que busca a origem no bucket ou no Cloud Run), use a skill `my-cloudflare-setup`.

## Remover um projeto da base

Apresente os comandos e explique o efeito; quem executa é o desenvolvedor.

```bash
gcloud projects remove-iam-policy-binding <PROJECT_ID> --member="serviceAccount:<SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com" --role="roles/owner"
gcloud storage buckets remove-iam-policy-binding gs://<BUCKET> --member="serviceAccount:<SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com" --role="roles/storage.objectAdmin" --all
gcloud iam service-accounts delete <SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com --project=<BOOTSTRAP_ID>
gcloud projects delete <PROJECT_ID>
```

- Antes de excluir o projeto, confirme que não há dados a guardar e que o estado do Terraform não será mais necessário.
- O estado continua no bucket, no prefixo do projeto. Remova com `gcloud storage rm -r gs://<BUCKET>/<PROJECT_ID>/` só depois de confirmar.
- O projeto excluído fica cerca de 30 dias recuperável, e o ID nunca mais pode ser usado.
