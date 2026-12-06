---
name: my-gcp-terraform-project
description: "Inclusão de um novo projeto do GCP numa base de Terraform que já existe (projeto de bootstrap com bucket de estado e Workload Identity Federation para o GitHub Actions). Use quando: criar um projeto novo para um negócio, cliente ou ambiente (prd, dev) e prepará-lo para ser gerenciado por Terraform; criar a service account de Terraform desse projeto com as permissões no bucket de estado e no projeto; liberar o repositório do GitHub para assumir essa service account; levantar as variáveis que o workflow do repositório precisa; remover um projeto da base. Gera os comandos gcloud com valores literais para o desenvolvedor executar e confere o resultado com comandos de leitura. Para montar a base do zero, use a skill my-gcp-terraform-foundation. Não use para escrever os recursos de aplicação no Terraform."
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

A service account do Terraform recebe `Owner` no projeto que gerencia. Com isso, ela cria qualquer recurso e qualquer permissão dentro dele, e tudo o que é permissão de outras identidades (service accounts das aplicações, acesso público, WIF das aplicações) fica declarado no Terraform. A preparação desta skill é feita uma única vez por projeto; depois dela, nenhum recurso novo exige voltar ao `gcloud`.

## Modo de trabalho

- **Comandos de criação**: apresente prontos para copiar, com valores literais, sem variáveis de shell.
- **Comandos de leitura**: rode você mesmo para conferir depois que o desenvolvedor executar.
- **Uma etapa por vez**: entregue, aguarde, confira e siga.
- **Nada destrutivo sem pedido**: remoções são apresentadas e explicadas, nunca executadas por você.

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
gcloud iam workload-identity-pools providers describe github --project=<BOOTSTRAP_ID> --location=global --workload-identity-pool=github --format="yaml(name,attributeCondition)"
gcloud iam service-accounts list --project=<BOOTSTRAP_ID> --format="table(email,displayName)"
gcloud billing accounts list
```

Identifique: ID da organização, pastas, projeto de bootstrap e o número dele, bucket de estado, condição do provedor (o dono do GitHub aceito), service accounts existentes (para seguir o padrão de nome) e a conta de faturamento.

Use os nomes que já existem na base, mesmo que não sigam a convenção da skill `my-gcp-terraform-foundation`: ela é uma sugestão, e o que importa é manter o padrão que o desenvolvedor adotou.

### 2. Definir o novo projeto com o desenvolvedor

Pergunte só o que faltar:

- **Pasta** (negócio ou empresa). Se não existir, crie antes com a skill `my-gcp-terraform-foundation`.
- **Nome do negócio ou cliente** e **ambiente** (`prd`, `dev`).
- **Repositório do GitHub** que vai rodar o Terraform. Ele precisa pertencer ao dono aceito pelo provedor do WIF.
- **Conta de faturamento**.

Gere o ID com sufixo numérico, seguindo o padrão dos projetos existentes, e confira o tamanho (máximo de 30):

```bash
python3 -c "import secrets; i='prj-<negocio>-<ambiente>-'+''.join(secrets.choice('0123456789') for _ in range(4)); print(i, len(i))"
```

Monte o nome da service account no padrão `sa-tf-<negocio>-<ambiente>`, com no máximo 30 caracteres. Abrevie o negócio se precisar.

Apresente o resumo para aprovação:

| Item | Valor |
|---|---|
| Pasta | `<Nome da pasta>` (`<FOLDER_ID>`) |
| Projeto (nome e ID) | `<PROJECT_ID>` |
| Service account | `<SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com` |
| Repositório | `<DONO>/<REPOSITORIO>` |
| Prefixo do estado | `<PROJECT_ID>/` |

### 3. Criar o projeto e vincular o faturamento

```bash
gcloud projects create <PROJECT_ID> --name="<PROJECT_ID>" --folder=<FOLDER_ID>
gcloud billing projects link <PROJECT_ID> --billing-account=<BILLING_ACCOUNT_ID>
```

Se o ID estiver em uso, gere outro sufixo.

### 4. Habilitar a Cloud Resource Manager no projeto

```bash
gcloud services enable cloudresourcemanager.googleapis.com --project=<PROJECT_ID>
```

Sem ela, o Terraform falha ao alterar as permissões do projeto. A Service Usage, que liga as outras APIs, já vem ativa.

### 5. Criar a service account

```bash
gcloud iam service-accounts create <SA_NAME> --project=<BOOTSTRAP_ID> --display-name="Terraform <Negócio> (<ambiente>)"
```

### 6. Dar as permissões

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
gcloud projects add-iam-policy-binding <PROJECT_ID> --member="serviceAccount:<SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com" --role="roles/owner"
```

Explique se perguntarem:

- **Por que `Owner`**: `Editor` não altera políticas de permissão de recursos (deixar um Cloud Run público, ligar uma service account de aplicação ao WIF, permitir que uma service account use outra). Com `Editor`, cada recurso desses exigiria ampliar a service account na mão. `Owner` cobre tudo de uma vez.
- **O que continua isolado**: o `Owner` vale só neste projeto, o acesso ao bucket fica limitado ao prefixo e só o repositório liberado assume a service account.
- **O risco aceito**: o pipeline pode fazer qualquer coisa no projeto, inclusive excluí-lo e dar permissões. A proteção é revisar o `plan` antes do merge.
- **Permissões das próprias service accounts do Terraform** ficam fora do código que elas executam, aqui no bootstrap: um PR não consegue ampliar o poder do pipeline, e uma mudança errada não tranca o Terraform para fora.

Se a etapa 6 disser que a service account não existe, espere alguns segundos e repita.

### 7. Conferir

```bash
gcloud projects describe <PROJECT_ID> --format="yaml(projectId,name,projectNumber,parent)"
gcloud billing projects describe <PROJECT_ID> --format="value(billingEnabled)"
gcloud services list --enabled --project=<PROJECT_ID> --format="value(config.name)"
gcloud iam service-accounts get-iam-policy <SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com --project=<BOOTSTRAP_ID> --format=json
gcloud storage buckets get-iam-policy gs://<BUCKET> --format=json
gcloud projects get-iam-policy <PROJECT_ID> --flatten="bindings[].members" --filter="bindings.members:<SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com" --format="value(bindings.role)"
```

Os papéis `legacyBucket...` e `legacyObject...` que aparecem no bucket são os padrão do GCP para os papéis básicos do projeto de bootstrap; não precisam ser alterados.

### 8. Entregar o backend e as variáveis do repositório

O backend fica declarado no código, no `backend.tf` do diretório do ambiente:

```hcl
terraform {
  backend "gcs" {
    bucket = "<BUCKET>"
    prefix = "<PROJECT_ID>"
  }
}
```

O bloco `backend` não aceita variáveis, então os valores ficam literais. O pipeline roda só `terraform init`, sem `-backend-config`.

As variáveis do repositório no GitHub ficam só com o que a autenticação e o provider precisam:

| Variável | Valor |
|---|---|
| Provedor do WIF | `projects/<BOOTSTRAP_NUMBER>/locations/global/workloadIdentityPools/github/providers/github` |
| Service account | `<SA_NAME>@<BOOTSTRAP_ID>.iam.gserviceaccount.com` |
| Projeto | `<PROJECT_ID>` |

São variáveis comuns do GitHub, não segredos. Com dev e prd no mesmo repositório, use um sufixo por ambiente (`_PRD`, `_DEV`).

Lembre que a condição de acesso ao bucket só é testada de verdade no primeiro `terraform init` do pipeline. Se ela barrar alguma operação, ajuste a expressão.

## Reforço opcional

Para que só a branch principal consiga usar a service account de produção, a liberação da etapa 6a pode usar o atributo de referência do token (`assertion.ref`), mapeado no provedor. Isso exige ajustar o mapeamento do provedor e depende de como o workflow roda o `plan` em pull requests; discuta com o desenvolvedor antes.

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
