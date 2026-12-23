---
name: my-gcp-terraform-foundation
description: "Montagem da base de Terraform no Google Cloud a partir do zero. Use quando: organizar uma organização GCP em pastas e projetos; criar o projeto de bootstrap que guarda o estado do Terraform de todos os projetos; criar o bucket de estado, o Workload Identity Federation para o GitHub Actions e a primeira service account de Terraform; explicar como organização, pastas, projetos, faturamento, service accounts e WIF se relacionam. Gera os comandos gcloud com valores literais para o desenvolvedor executar e confere o resultado com comandos de leitura. Para adicionar um projeto a uma base que já existe, use a skill my-gcp-terraform-project. Não use para escrever os recursos de aplicação no Terraform (Cloud Run, banco, buckets da aplicação) nem para outras nuvens."
---

# /my-gcp-terraform-foundation: Base de Terraform no GCP

## Objetivo

Montar, uma única vez, a estrutura que permite gerenciar vários projetos do GCP com Terraform pelo GitHub Actions, sem chaves de service account:

```
Organização
├── Projeto de bootstrap (raiz da organização)
│   ├── Bucket de estado do Terraform (um prefixo por projeto)
│   ├── Workload Identity Federation (pool e provedor do GitHub)
│   └── Service accounts do Terraform (uma por projeto gerenciado)
│
└── Pastas por negócio
    └── Projetos por ambiente (prd, dev...)
```

A skill explica, decide junto com o desenvolvedor e gera os comandos. Quem executa os comandos que criam ou alteram recursos é o desenvolvedor.

## Modo de trabalho

- **Comandos de criação**: apresente prontos para copiar, com os valores literais. Não use variáveis de shell (`$PROJETO`, `${BUCKET}`): o desenvolvedor prefere comandos que funcionam sozinhos e que mostram exatamente o que será criado.
- **Comandos de leitura**: rode você mesmo para conferir cada etapa depois que o desenvolvedor executar (`list`, `describe`, `get-iam-policy`).
- **Uma etapa por vez**: entregue os comandos de uma etapa, aguarde o desenvolvedor executar, confira e só então siga.
- **Nada destrutivo sem pedido**: exclusões (projetos, buckets) são apresentadas como comando e explicadas, nunca executadas por você.

Se o `gcloud` estiver instalado no Windows e você rodar no WSL, execute a leitura assim:

```bash
cd /mnt/c && powershell.exe -NoProfile -Command "gcloud projects list 2>&1"
```

## Conceitos para explicar quando necessário

- **Hierarquia**: organização > pastas > projetos > recursos. Permissões e políticas aplicadas em cima são herdadas para baixo. Pastas também recebem permissões e políticas, não são só divisões visuais.
- **Organização**: nasce de um domínio verificado (Google Workspace ou Cloud Identity Free). Contas individuais podem ganhar uma organização pessoal criada pelo Google, com nome gerado e sem domínio. O usuário não cria organizações com nome livre.
- **Projeto**: unidade de isolamento. Tem nome (editável) e ID (único no mundo, imutável e nunca reaproveitado, nem depois de excluído). Pode ser movido entre pastas e para dentro de uma organização, mas não sai de uma organização para ficar sem organização.
- **Faturamento**: a conta de faturamento é independente da organização e é vinculada projeto a projeto. Pastas e organização não pagam nada. Separe contas por CPF/CNPJ quando a nota fiscal importar. Pastas e projetos vazios não custam nada.
- **Service account**: mora em um projeto (o e-mail mostra qual), mas pode receber permissões em qualquer outro.
- **Workload Identity Federation**: o GitHub emite um token temporário do job, o WIF confere e entrega credenciais curtas da service account. Nenhuma chave fica guardada. É gratuito.
- **Estado**: o Terraform guarda o que criou num backend. Use o backend `gcs` com versionamento ligado e trava nativa.
- **Modelo de permissões**: a service account do Terraform de cada projeto recebe `Owner` naquele projeto e acesso só ao prefixo dele no bucket de estado. Tudo o que é permissão de outras identidades (service accounts de execução e de deploy de cada aplicação, acesso público, WIF das aplicações) fica declarado no Terraform. As permissões das próprias service accounts do Terraform ficam fora do código, no bootstrap, para um PR não conseguir ampliar o poder do pipeline.

## Fluxo

### 1. Levantar o ambiente

Confira a conta ativa, a organização e as políticas:

```bash
gcloud auth list
gcloud organizations list
gcloud org-policies list --organization=<ORG_ID>
gcloud billing accounts list
```

Registre para o desenvolvedor:

- **ID da organização** e o papel dele nela.
- **Políticas que afetam a base**:
  - `iam.disableServiceAccountKeyCreation`: impede chaves JSON, o que torna o WIF obrigatório para o CI.
  - `storage.uniformBucketLevelAccess`: exige buckets com acesso uniforme.
  - `iam.allowedPolicyMemberDomains`: se existir, pode bloquear buckets públicos.
- **Conta de faturamento** que vai pagar os projetos.

### 2. Decidir a estrutura com o desenvolvedor

Apresente a proposta em formato de cascata e ajuste até ele aprovar. Pergunte apenas o que não for óbvio:

- **Pastas**: uma por negócio ou empresa, direto na raiz. Subpastas só se ele pedir.
- **Projetos**: um por ambiente. Recomende já colocar o ambiente no ID, porque ele não muda depois.
- **Região**: a mesma para bucket de estado e recursos, de preferência uma região da camada gratuita (por exemplo, `us-central1`).
- **Dono no GitHub**: usuário ou organização dona dos repositórios que vão rodar o Terraform.

Convenção de nomes que funcionou bem. É uma sugestão, não uma regra: os nomes podem seguir qualquer padrão que o desenvolvedor preferir, desde que respeitem os limites do GCP listados logo abaixo. Confirme com ele antes de usar.

| Item | Formato | Exemplo |
|---|---|---|
| Pasta | Nome legível do negócio | `ANR Vendas Online` |
| Projeto (nome igual ao ID) | `prj-{negocio}-{ambiente}-{4 dígitos}` | `prj-anr-vendas-online-prd-5971` |
| Bootstrap (atende todos os ambientes) | `prj-iac-bootstrap-{4 dígitos}` | `prj-iac-bootstrap-0878` |
| Bucket de estado | `gcs-tfstate-{sufixo do bootstrap}` | `gcs-tfstate-0878` |
| Service account do Terraform | `sa-tf-{negocio}-{ambiente}` | `sa-tf-anr-vendas-online-prd` |

Regras de nome que precisam ser checadas:

- **ID de projeto**: 6 a 30 caracteres, minúsculas, números e hífens, começa com letra, não termina com hífen. Único no mundo. O sufixo numérico evita colisão.
- **Nome de bucket**: livre, desde que seja único no mundo. Por isso leva um sufixo; um nome genérico como `gcs-tfstate` sozinho certamente já existe. Bucket não pode ser renomeado: trocar o nome exige criar outro e mover o conteúdo e as permissões, então vale definir antes de criar.
- **Nome de service account**: 6 a 30 caracteres. `sa-terraform-...` estoura rápido; prefira `sa-tf-...`.
- **Pasta**: só tem nome de exibição; o ID é numérico e gerado pelo Google.

Gere os sufixos aleatórios assim e confira o tamanho:

```bash
python3 -c "import secrets; i='prj-exemplo-prd-'+''.join(secrets.choice('0123456789') for _ in range(4)); print(i, len(i))"
```

### 3. Criar as pastas

```bash
gcloud resource-manager folders create --display-name="<Nome da pasta>" --organization=<ORG_ID>
gcloud resource-manager folders list --organization=<ORG_ID>
```

Administrar a organização não inclui criar pastas. Se der `PERMISSION_DENIED`, o administrador dá o papel a si mesmo e repete:

```bash
gcloud organizations add-iam-policy-binding <ORG_ID> --member="user:<EMAIL>" --role="roles/resourcemanager.folderAdmin"
```

### 4. Criar os projetos e vincular o faturamento

```bash
gcloud projects create <PROJECT_ID> --name="<PROJECT_ID>" --folder=<FOLDER_ID>
gcloud projects create <BOOTSTRAP_ID> --name="<BOOTSTRAP_ID>" --organization=<ORG_ID>
gcloud billing projects link <PROJECT_ID> --billing-account=<BILLING_ACCOUNT_ID>
```

- Sempre informe `--folder` ou `--organization`; sem eles, o projeto pode cair fora da organização.
- Não existe consulta de disponibilidade de ID: a criação falha na hora se o ID estiver em uso.
- Contas novas têm limite pequeno de projetos por conta de faturamento; se o `link` falhar por cota, peça aumento.

Confira:

```bash
gcloud projects list --format="table(projectId,name,projectNumber,parent.type,parent.id)"
gcloud billing projects list --billing-account=<BILLING_ACCOUNT_ID>
```

Anote o **número** do projeto de bootstrap: ele é usado no WIF.

### 5. Habilitar as APIs do bootstrap

```bash
gcloud services enable iam.googleapis.com iamcredentials.googleapis.com sts.googleapis.com cloudresourcemanager.googleapis.com serviceusage.googleapis.com storage.googleapis.com --project=<BOOTSTRAP_ID>
```

Explique se perguntarem: a Service Usage é a API que liga as outras (já vem ativa); a Cloud Resource Manager cuida das permissões do projeto; IAM Credentials e STS fazem a troca de tokens do WIF.

### 6. Criar o bucket de estado

```bash
gcloud storage buckets create gs://<BUCKET> --project=<BOOTSTRAP_ID> --location=<REGIAO> --uniform-bucket-level-access --public-access-prevention
gcloud storage buckets update gs://<BUCKET> --versioning
```

Confira (o `describe` com `--format=yaml` não mostra todos os campos; use JSON):

```bash
gcloud storage buckets describe gs://<BUCKET> --format=json
```

Espere `versioning_enabled: true`, `uniform_bucket_level_access: true` e `public_access_prevention: enforced`.

### 7. Criar o Workload Identity Federation

```bash
gcloud iam workload-identity-pools create github --project=<BOOTSTRAP_ID> --location=global --display-name="GitHub Actions"
gcloud iam workload-identity-pools providers create-oidc github --project=<BOOTSTRAP_ID> --location=global --workload-identity-pool=github --display-name="GitHub OIDC" --issuer-uri="https://token.actions.githubusercontent.com" --attribute-mapping="google.subject=assertion.sub,attribute.repository=assertion.repository,attribute.repository_owner=assertion.repository_owner" --attribute-condition="assertion.repository_owner=='<DONO_NO_GITHUB>'"
```

- A condição por dono é obrigatória: sem ela, qualquer repositório do GitHub poderia se identificar.
- O provedor é compartilhado por todos os projetos. O isolamento por repositório acontece na permissão de cada service account (próxima etapa).
- Se os repositórios mudarem para uma organização do GitHub, a condição precisa mudar para o nome dela.

Anote o nome completo do provedor:

```bash
gcloud iam workload-identity-pools providers describe github --project=<BOOTSTRAP_ID> --location=global --workload-identity-pool=github --format="value(name)"
```

### 8. Adicionar o primeiro projeto

Use a skill `my-gcp-terraform-project` para cada projeto que o Terraform vai gerenciar: ela cria a service account do Terraform com `Owner` no projeto e acesso ao prefixo do estado, libera o repositório no WIF e entrega o backend e as variáveis do GitHub.

## Ligação com o repositório

Depois da base pronta, o repositório da aplicação precisa de:

- **Backend declarado no código**, um `backend.tf` por ambiente, com o bucket e o prefixo fixos. O pipeline roda só `terraform init`, sem `-backend-config`:

  ```hcl
  terraform {
    backend "gcs" {
      bucket = "<BUCKET>"
      prefix = "<PROJECT_ID>"
    }
  }
  ```

  Com mais de um ambiente, cada diretório (`environments/prd`, `environments/dev`) tem o seu `backend.tf` apontando para o prefixo do próprio projeto. O bloco `backend` não aceita variáveis, por isso os valores ficam literais.

- **Workflow** com `google-github-actions/auth` (provedor do WIF e service account), `plan` em pull requests e `apply` depois do merge na branch principal. Decida com o desenvolvedor se o `apply` é automático ou com aprovação manual.
- **Variáveis do repositório** (não são segredos): `GCP_WORKLOAD_IDENTITY_PROVIDER` e `GCP_TERRAFORM_SERVICE_ACCOUNT`. O ID do projeto fica no `terraform.tfvars`, e o bucket e o prefixo no `backend.tf`.

A estrutura do Terraform no repositório, o workflow e a ordem do primeiro push estão detalhados na skill `my-gcp-terraform-project`.

## Armadilhas conhecidas

- `PERMISSION_DENIED` ao criar pasta: falta `roles/resourcemanager.folderAdmin`.
- Permissão recém-dada ou service account recém-criada pode levar alguns segundos para valer; repita o comando.
- Projeto excluído fica cerca de 30 dias recuperável (`gcloud projects undelete`) e o ID nunca mais pode ser usado.
- A conta de faturamento e o perfil de pagamento (CPF ou CNPJ) não mudam de tipo; crie uma conta nova quando a empresa tiver CNPJ.
- A cota grátis de alguns serviços é por conta de faturamento, não por projeto.
- Um único bootstrap atende todos os ambientes; bootstrap por ambiente só compensa com equipes ou compliance separados.
