# gitops-template

Template Copier para geração de estruturas GitOps com ArgoCD + Helm.

## Uso

### Com Copier (recomendado)

```bash
pip install copier

# Novo projeto
copier copy gh:sua-org/gitops-template ./meu-projeto/

# Atualizar projeto existente quando o template evoluir
cd meu-projeto/
copier update
```

O Copier faz perguntas interativas e gera todos os arquivos com os valores
preenchidos. Se preferir não-interativo:

```bash
copier copy gh:sua-org/gitops-template ./meu-projeto/ \
  --data app_name=payments-api \
  --data repo_url=https://github.com/org/payments-api \
  --data hostname_production=payments.example.com
```

### Sem Copier (fallback)

```bash
git clone https://github.com/sua-org/gitops-template
cd gitops-template

APP_NAME=payments-api \
REPO_URL=https://github.com/org/payments-api \
HOSTNAME_PRODUCTION=payments.example.com \
bash bootstrap.sh
```

Os arquivos renderizados são gerados em `./output/`.

---

## Estrutura do repositório

```
copier.yaml          # Definição de variáveis e validações do Copier
bootstrap.sh         # Fallback sem Copier (usa sed para substituição)
template/            # Arquivos fonte — Copier lê daqui
  argocd/
    projects/        # AppProject
    applicationsets/ # ApplicationSet (gera Applications por ambiente)
    repositories/    # Secret do repositório Git
    kustomization.yaml
  chart/             # Helm chart da aplicação
    Chart.yaml
    values.yaml
    values-production.yaml
    values-staging.yaml
    templates/
      _helpers.tpl
      deployment.yaml
      service.yaml
      http-route.yaml
      hpa.yaml
  clusters/
    production/      # Overrides de infra por cluster
    staging/
  .gitignore
  README.md
```

## Variáveis

| Variável                    | Padrão                          | Descrição                          |
|-----------------------------|---------------------------------|------------------------------------|
| `app_name`                  | —                               | Nome da aplicação (obrigatório)    |
| `repo_url`                  | —                               | URL do repositório Git             |
| `registry_url`              | `registry.example.com/<app>`    | URL do registry de imagens         |
| `argocd_namespace`          | `argocd`                        | Namespace do ArgoCD                |
| `gateway_name`              | `main-gateway`                  | Nome do Gateway (Gateway API)      |
| `gateway_namespace`         | `gateway-system`                | Namespace do Gateway               |
| `target_revision_production`| `main`                          | Branch/tag de produção             |
| `target_revision_staging`   | `develop`                       | Branch/tag de staging              |
| `hostname_production`       | `<app>.example.com`             | Hostname de produção               |
| `hostname_staging`          | `<app>-staging.example.com`     | Hostname de staging                |
| `replicas_production`       | `3`                             | Réplicas em produção               |
| `replicas_staging`          | `1`                             | Réplicas em staging                |
| `autoscaling_enabled`       | `true`                          | Habilitar HPA em produção          |
| `maintainer`                | `Platform Team`                 | Nome do time/mantenedor            |

## Adicionar novo ambiente ao template

1. Edite `template/argocd/applicationsets/appset.yaml` — adicione o elemento no generator
2. Crie `template/chart/values-<env>.yaml`
3. Crie `template/clusters/<env>/values-override.yaml`
4. Atualize `copier.yaml` se precisar de novas variáveis
5. Execute `copier update` nos projetos existentes para propagar


--teste