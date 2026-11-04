# {{ app_name }} — GitOps

Estrutura GitOps para deploy de `{{ app_name }}` via ArgoCD + Helm.
Gerada com [Copier](https://copier.readthedocs.io) em {% now 'utc', '%Y-%m-%d' %}.

---

## Estrutura

```
argocd/
  projects/            # AppProject — controle de acesso e destinos permitidos
  applicationsets/     # ApplicationSet — gera Applications por ambiente automaticamente
  repositories/        # Secret de repositório (não versionar credencial real)
  kustomization.yaml   # Ponto de entrada: kubectl apply -k argocd/

chart/
  Chart.yaml           # Metadados do chart
  values.yaml          # Defaults globais
  values-production.yaml
  values-staging.yaml
  templates/
    _helpers.tpl       # Funções auxiliares Helm
    deployment.yaml
    service.yaml
    http-route.yaml
    hpa.yaml

clusters/
  production/
    values-override.yaml   # Overrides de infraestrutura do cluster (nodeSelector, affinity…)
  staging/
    values-override.yaml
```

### Hierarquia de valores Helm

```
values.yaml                          ← defaults globais
  └── values-<env>.yaml              ← overrides da aplicação por ambiente
        └── clusters/<env>/values-override.yaml  ← overrides de infra por cluster
```

---

## Ambientes

| Ambiente   | Branch                       | Hostname                      |
|------------|------------------------------|-------------------------------|
| production | `{{ target_revision_production }}` | `{{ hostname_production }}` |
| staging    | `{{ target_revision_staging }}`    | `{{ hostname_staging }}`    |

---

## Como usar

### Primeiro deploy

```bash
# 1. Configure o secret do repositório (use Sealed Secrets ou ESO — veja abaixo)
# 2. Aplique os recursos ArgoCD
kubectl apply -k argocd/

# O ArgoCD detecta o ApplicationSet e cria automaticamente:
#   {{ app_name }}-production
#   {{ app_name }}-staging
```

### Adicionar um novo ambiente

1. Adicione um elemento no generator do ApplicationSet:
   ```yaml
   # argocd/applicationsets/appset.yaml
   - env: homologacao
     namespace: {{ app_name }}-homologacao
     targetRevision: release
     valueFile: values-homologacao.yaml
   ```
2. Crie `chart/values-homologacao.yaml`
3. Crie `clusters/homologacao/values-override.yaml`
4. Commit + push — o ArgoCD aplica automaticamente.

### Atualizar o template (Copier)

Quando o template evoluir, propague as mudanças para este projeto:

```bash
copier update
```

O Copier abre um diff interativo e aplica apenas o que mudou,
preservando suas customizações locais.

---

## Secrets

Nunca versione credenciais reais. Opções recomendadas:

**Sealed Secrets** (mais simples para começar):
```bash
kubeseal --format yaml < argocd/repositories/repo-secret.yaml \
  > argocd/repositories/repo-secret.sealed.yaml

git add argocd/repositories/repo-secret.sealed.yaml
# O arquivo repo-secret.yaml está no .gitignore
```

**External Secrets Operator** (recomendado para produção):
```bash
# Aponte para seu Vault / AWS Secrets Manager / GCP Secret Manager
# https://external-secrets.io/latest/
```

---

## Registry

Imagens esperadas em: `{{ registry_url }}:<tag>`

O secret `registry-secret` deve existir nos namespaces
`{{ app_name }}-production` e `{{ app_name }}-staging`.

---

## Helm — comandos úteis

```bash
# Renderizar templates localmente (dry-run)
helm template {{ app_name }} ./chart \
  -f chart/values.yaml \
  -f chart/values-staging.yaml \
  -f clusters/staging/values-override.yaml

# Validar o chart
helm lint ./chart

# Diff antes de aplicar (requer helm-diff plugin)
helm diff upgrade {{ app_name }}-staging ./chart \
  -f chart/values.yaml \
  -f chart/values-staging.yaml
```
