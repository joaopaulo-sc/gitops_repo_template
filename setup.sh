#!/bin/bash

################################################################################
# Script: setup-gitops.sh
# Descrição: Cria estrutura GitOps padronizada para ArgoCD + Helm
#            com ApplicationSet e suporte a Copier
# Autor: João Paulo com correções de Claude I.A
# Data: 09/04/2026
################################################################################

set -euo pipefail

################################################################################
# CONFIGURAÇÕES PARAMETRIZADAS
################################################################################

readonly BASE_DIR="${BASE_DIR:-argocd}"
readonly CHARTS_DIR="${CHARTS_DIR:-charts}"
readonly CLUSTERS_DIR="${CLUSTERS_DIR:-clusters}"
readonly APP_NAME="${APP_NAME:-myapp}"
readonly REPO_URL="${REPO_URL:-https://github.com/sua-org/seu-repo}"
readonly REGISTRY_URL="${REGISTRY_URL:-registry.example.com}"

readonly ENV_PRODUCTION="production"
readonly ENV_STAGING="staging"
readonly ENVIRONMENTS=("$ENV_PRODUCTION" "$ENV_STAGING")

if [[ -t 1 ]]; then
    readonly C_GREEN='\033[0;32m'
    readonly C_BLUE='\033[0;34m'
    readonly C_YELLOW='\033[1;33m'
    readonly C_RED='\033[0;31m'
    readonly C_RESET='\033[0m'
else
    readonly C_GREEN='' C_BLUE='' C_YELLOW='' C_RED='' C_RESET=''
fi

################################################################################
# FUNÇÕES AUXILIARES
################################################################################

log_info()    { echo -e "${C_BLUE}[INFO]${C_RESET} $*"; }
log_success() { echo -e "${C_GREEN}[SUCESSO]${C_RESET} $*"; }
log_warning() { echo -e "${C_YELLOW}[AVISO]${C_RESET} $*"; }
log_error()   { echo -e "${C_RED}[ERRO]${C_RESET} $*" >&2; }

create_directory() {
    local dir="$1"
    if [[ -d "$dir" ]]; then
        log_warning "Diretório já existe: $dir"
    else
        mkdir -p "$dir"
        log_info "Criado: $dir"
    fi
}

# Cria arquivo com conteúdo; pula se já existir
create_file() {
    local file="$1"
    local content="${2:-}"
    if [[ -f "$file" ]]; then
        log_warning "Arquivo já existe: $file"
        return
    fi
    if [[ -n "$content" ]]; then
        printf '%s\n' "$content" > "$file"
    else
        touch "$file"
    fi
    log_info "Criado: $file"
}

count_items() {
    local dirs files
    dirs=$(find . -type d -not -path '*/\.git/*' | wc -l)
    files=$(find . -type f -not -path '*/\.git/*' | wc -l)
    log_success "Total: $dirs diretórios, $files arquivos"
}

display_structure() {
    log_info "Estrutura criada:"
    echo ""
    if command -v tree &>/dev/null; then
        tree -a -I '.git'
    else
        find . -not -path '*/\.git/*' | sort | sed 's|^./||' | sed 's|[^/]*/|  |g'
    fi
}

################################################################################
# ESTRUTURA DE DIRETÓRIOS
################################################################################

create_directories() {
    log_info "Criando estrutura de diretórios..."

    # ArgoCD: organizado por tipo de recurso
    create_directory "$BASE_DIR/projects"
    create_directory "$BASE_DIR/applicationsets"
    create_directory "$BASE_DIR/repositories"

    # Helm chart da aplicação
    create_directory "$CHARTS_DIR/$APP_NAME/templates"

    # Valores por cluster/ambiente
    for env in "${ENVIRONMENTS[@]}"; do
        create_directory "$CLUSTERS_DIR/$env"
    done
}

################################################################################
# ARQUIVOS ARGOCD
################################################################################

create_argocd_project() {
    create_file "$BASE_DIR/projects/app-project.yaml" \
"apiVersion: argoproj.io/v1alpha1
kind: AppProject
metadata:
  name: ${APP_NAME}
  namespace: argocd
  finalizers:
    - resources-finalizer.argocd.argoproj.io
spec:
  description: Projeto GitOps para ${APP_NAME}
  sourceRepos:
    - '${REPO_URL}'
  destinations:
    - namespace: '${APP_NAME}-*'
      server: 'https://kubernetes.default.svc'
  clusterResourceWhitelist:
    - group: ''
      kind: Namespace
  namespaceResourceWhitelist:
    - group: 'apps'
      kind: Deployment
    - group: ''
      kind: Service
    - group: 'gateway.networking.k8s.io'
      kind: '*'
  orphanedResources:
    warn: true"
}

# ApplicationSet: gera um Application por ambiente automaticamente
# Elimina a necessidade de criar 03-application-production.yaml,
# 04-application-staging.yaml, etc. manualmente.
create_applicationset() {
    create_file "$BASE_DIR/applicationsets/appset-${APP_NAME}.yaml" \
"apiVersion: argoproj.io/v1alpha1
kind: ApplicationSet
metadata:
  name: ${APP_NAME}
  namespace: argocd
spec:
  goTemplate: true
  goTemplateOptions: ['missingkey=error']
  generators:
    - list:
        elements:
          - env: ${ENV_PRODUCTION}
            namespace: ${APP_NAME}-${ENV_PRODUCTION}
            targetRevision: main
            valueFile: values-${ENV_PRODUCTION}.yaml
          - env: ${ENV_STAGING}
            namespace: ${APP_NAME}-${ENV_STAGING}
            targetRevision: develop
            valueFile: values-${ENV_STAGING}.yaml
  template:
    metadata:
      name: '${APP_NAME}-{{.env}}'
      labels:
        app.kubernetes.io/name: '${APP_NAME}'
        environment: '{{.env}}'
    spec:
      project: ${APP_NAME}
      source:
        repoURL: '${REPO_URL}'
        targetRevision: '{{.targetRevision}}'
        path: '${CHARTS_DIR}/${APP_NAME}'
        helm:
          valueFiles:
            - values.yaml
            - '{{.valueFile}}'
            - '../../../${CLUSTERS_DIR}/{{.env}}/values-override.yaml'
      destination:
        server: 'https://kubernetes.default.svc'
        namespace: '{{.namespace}}'
      syncPolicy:
        automated:
          prune: true
          selfHeal: true
        syncOptions:
          - CreateNamespace=true
          - ServerSideApply=true
      revisionHistoryLimit: 3"
}

create_repo_secret() {
    create_file "$BASE_DIR/repositories/repo-secret.yaml" \
"# ATENÇÃO: Preencha os valores e armazene via Sealed Secrets ou ESO.
# Nunca versione credenciais reais neste arquivo.
apiVersion: v1
kind: Secret
metadata:
  name: ${APP_NAME}-repo
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: repository
type: Opaque
stringData:
  type: git
  url: '${REPO_URL}'
  # password: <token>  # Use Sealed Secrets ou External Secrets Operator
  # username: git"
}

create_argocd_kustomization() {
    create_file "$BASE_DIR/kustomization.yaml" \
"apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - repositories/repo-secret.yaml
  - projects/app-project.yaml
  - applicationsets/appset-${APP_NAME}.yaml"
}

################################################################################
# HELM CHART
################################################################################

create_chart_yaml() {
    create_file "$CHARTS_DIR/$APP_NAME/Chart.yaml" \
"apiVersion: v2
name: ${APP_NAME}
description: Helm chart para ${APP_NAME}
type: application
version: 0.1.0
appVersion: '1.0.0'
keywords:
  - ${APP_NAME}
maintainers:
  - name: Seu Time"
}

create_values_defaults() {
    create_file "$CHARTS_DIR/$APP_NAME/values.yaml" \
"# Valores padrão — sobrescritos por values-<env>.yaml e clusters/<env>/values-override.yaml
replicaCount: 1

image:
  repository: ${REGISTRY_URL}/${APP_NAME}
  pullPolicy: IfNotPresent
  tag: 'latest'

imagePullSecrets:
  - name: registry-secret

service:
  type: ClusterIP
  port: 80
  targetPort: 8080

resources:
  requests:
    cpu: '100m'
    memory: '128Mi'
  limits:
    cpu: '500m'
    memory: '512Mi'

autoscaling:
  enabled: false
  minReplicas: 1
  maxReplicas: 5
  targetCPUUtilizationPercentage: 80

gateway:
  enabled: true
  name: main-gateway
  namespace: gateway-system

httpRoute:
  enabled: true
  hostname: ''  # definido por ambiente

env: {}

secrets: {}

podAnnotations: {}

nodeSelector: {}

tolerations: []

affinity: {}"
}

create_values_production() {
    create_file "$CHARTS_DIR/$APP_NAME/values-${ENV_PRODUCTION}.yaml" \
"# Valores específicos de produção
replicaCount: 3

image:
  pullPolicy: Always

autoscaling:
  enabled: true
  minReplicas: 3
  maxReplicas: 10

resources:
  requests:
    cpu: '250m'
    memory: '256Mi'
  limits:
    cpu: '1000m'
    memory: '1Gi'

httpRoute:
  hostname: ${APP_NAME}.example.com

env:
  LOG_LEVEL: 'warn'
  APP_ENV: 'production'"
}

create_values_staging() {
    create_file "$CHARTS_DIR/$APP_NAME/values-${ENV_STAGING}.yaml" \
"# Valores específicos de staging
replicaCount: 1

image:
  pullPolicy: Always

httpRoute:
  hostname: ${APP_NAME}-staging.example.com

env:
  LOG_LEVEL: 'debug'
  APP_ENV: 'staging'"
}

################################################################################
# TEMPLATES HELM
################################################################################

create_helm_deployment() {
    create_file "$CHARTS_DIR/$APP_NAME/templates/deployment.yaml" \
'apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ include "myapp.fullname" . }}
  labels:
    {{- include "myapp.labels" . | nindent 4 }}
spec:
  {{- if not .Values.autoscaling.enabled }}
  replicas: {{ .Values.replicaCount }}
  {{- end }}
  selector:
    matchLabels:
      {{- include "myapp.selectorLabels" . | nindent 6 }}
  template:
    metadata:
      annotations:
        {{- toYaml .Values.podAnnotations | nindent 8 }}
      labels:
        {{- include "myapp.selectorLabels" . | nindent 8 }}
    spec:
      imagePullSecrets:
        {{- toYaml .Values.imagePullSecrets | nindent 8 }}
      containers:
        - name: {{ .Chart.Name }}
          image: "{{ .Values.image.repository }}:{{ .Values.image.tag | default .Chart.AppVersion }}"
          imagePullPolicy: {{ .Values.image.pullPolicy }}
          ports:
            - containerPort: {{ .Values.service.targetPort }}
              protocol: TCP
          env:
            {{- range $key, $val := .Values.env }}
            - name: {{ $key }}
              value: {{ $val | quote }}
            {{- end }}
          resources:
            {{- toYaml .Values.resources | nindent 12 }}
      nodeSelector:
        {{- toYaml .Values.nodeSelector | nindent 8 }}
      tolerations:
        {{- toYaml .Values.tolerations | nindent 8 }}
      affinity:
        {{- toYaml .Values.affinity | nindent 8 }}'
}

create_helm_service() {
    create_file "$CHARTS_DIR/$APP_NAME/templates/service.yaml" \
'apiVersion: v1
kind: Service
metadata:
  name: {{ include "myapp.fullname" . }}
  labels:
    {{- include "myapp.labels" . | nindent 4 }}
spec:
  type: {{ .Values.service.type }}
  ports:
    - port: {{ .Values.service.port }}
      targetPort: {{ .Values.service.targetPort }}
      protocol: TCP
  selector:
    {{- include "myapp.selectorLabels" . | nindent 4 }}'
}

create_helm_gateway() {
    create_file "$CHARTS_DIR/$APP_NAME/templates/gateway.yaml" \
'{{- if .Values.gateway.enabled }}
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: {{ include "myapp.fullname" . }}
  labels:
    {{- include "myapp.labels" . | nindent 4 }}
spec:
  parentRefs:
    - name: {{ .Values.gateway.name }}
      namespace: {{ .Values.gateway.namespace }}
  hostnames:
    - {{ .Values.httpRoute.hostname | quote }}
  rules:
    - backendRefs:
        - name: {{ include "myapp.fullname" . }}
          port: {{ .Values.service.port }}
{{- end }}'
}

create_helm_helpers() {
    create_file "$CHARTS_DIR/$APP_NAME/templates/_helpers.tpl" \
'{{/*
Nome completo do release
*/}}
{{- define "myapp.fullname" -}}
{{- printf "%s-%s" .Release.Name .Chart.Name | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Labels comuns
*/}}
{{- define "myapp.labels" -}}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "myapp.selectorLabels" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}'
}

################################################################################
# VALORES POR CLUSTER (override de infra)
################################################################################

create_cluster_overrides() {
    create_file "$CLUSTERS_DIR/$ENV_PRODUCTION/values-override.yaml" \
"# Override de infraestrutura para o cluster de produção.
# Use para configurações que variam por cluster, não por aplicação.
# Ex: nodeSelector, tolerations, storage classes, ingress classes.
nodeSelector:
  kubernetes.io/os: linux
  node-role: app

# Afinidade para nós dedicados de produção (opcional)
affinity:
  nodeAffinity:
    preferredDuringSchedulingIgnoredDuringExecution:
      - weight: 100
        preference:
          matchExpressions:
            - key: environment
              operator: In
              values:
                - production"

    create_file "$CLUSTERS_DIR/$ENV_STAGING/values-override.yaml" \
"# Override de infraestrutura para o cluster de staging.
nodeSelector:
  kubernetes.io/os: linux"
}

################################################################################
# ARQUIVOS RAIZ
################################################################################

create_root_files() {
    log_info "Criando arquivos raiz..."

    create_file ".gitignore" \
"# Secrets — nunca versionar
*.key
*.pem
*-secret.yaml.dec
secrets/

# IDEs
.vscode/
.idea/
*.swp
*.swo

# OS
.DS_Store
Thumbs.db

# Helm
charts/*/charts/
charts/*/*.tgz

# Copier
.copier-answers.yml"

    create_file "README.md" \
"# ${APP_NAME} — GitOps

Estrutura GitOps para deploy de \`${APP_NAME}\` via ArgoCD + Helm.

## Estrutura

\`\`\`
argocd/
  projects/          # AppProject — controle de acesso e destinos
  applicationsets/   # ApplicationSet — gera Applications por ambiente
  repositories/      # Secrets de repositório (use Sealed Secrets)
charts/
  ${APP_NAME}/       # Helm chart da aplicação
    values.yaml             # Defaults
    values-production.yaml  # Overrides de produção
    values-staging.yaml     # Overrides de staging
    templates/              # Manifests Helm
clusters/
  production/        # Overrides de infraestrutura por cluster
  staging/
\`\`\`

## Ambientes

| Ambiente    | Branch    | Hostname                          |
|-------------|-----------|-----------------------------------|
| production  | main      | ${APP_NAME}.example.com           |
| staging     | develop   | ${APP_NAME}-staging.example.com   |

## Adicionar novo ambiente

1. Adicione um elemento em \`argocd/applicationsets/appset-${APP_NAME}.yaml\`
2. Crie \`charts/${APP_NAME}/values-<env>.yaml\`
3. Crie \`clusters/<env>/values-override.yaml\`
4. O ArgoCD detecta e cria o Application automaticamente.

## Adicionar nova aplicação (Copier)

\`\`\`bash
copier copy gh:sua-org/gitops-template ./
\`\`\`

## Secrets

Não versione secrets reais. Use:
- [Sealed Secrets](https://github.com/bitnami-labs/sealed-secrets)
- [External Secrets Operator](https://external-secrets.io)

Gerado em: $(date '+%Y-%m-%d %H:%M:%S')"
}

################################################################################
# FUNÇÃO PRINCIPAL
################################################################################

main() {
    log_info "Iniciando criação da estrutura GitOps (ArgoCD + Helm)..."
    echo ""

    create_directories

    log_info "Criando recursos ArgoCD..."
    create_argocd_project
    create_applicationset
    create_repo_secret
    create_argocd_kustomization

    log_info "Criando Helm chart..."
    create_chart_yaml
    create_values_defaults
    create_values_production
    create_values_staging
    create_helm_deployment
    create_helm_service
    create_helm_gateway
    create_helm_helpers

    log_info "Criando overrides de cluster..."
    create_cluster_overrides

    create_root_files

    echo ""
    log_success "Estrutura criada com sucesso!"
    echo ""
    count_items
    echo ""

    if [[ "${SHOW_TREE:-true}" == "true" ]]; then
        display_structure
    fi

    echo ""
    log_info "Próximos passos:"
    echo "  1. Ajuste REPO_URL, REGISTRY_URL e APP_NAME no topo do script ou via env vars"
    echo "  2. Preencha os hostnames em values-production.yaml e values-staging.yaml"
    echo "  3. Configure o repo-secret.yaml via Sealed Secrets ou ESO"
    echo "  4. Aplique: kubectl apply -k ${BASE_DIR}/"
}

################################################################################
# EXECUÇÃO
################################################################################

if [[ -d "$BASE_DIR" ]] && [[ -n "$(ls -A "$BASE_DIR" 2>/dev/null)" ]]; then
    log_warning "Diretório '$BASE_DIR' já existe e não está vazio!"
    read -rp "Deseja continuar? (s/N): " confirm
    if [[ ! "$confirm" =~ ^[sS]$ ]]; then
        log_info "Operação cancelada."
        exit 0
    fi
fi

main
exit 0

##jp