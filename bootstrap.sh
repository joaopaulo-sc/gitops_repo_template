#!/bin/bash

################################################################################
# Script: bootstrap.sh
# Descrição: Fallback para geração da estrutura GitOps sem Copier instalado.
#            Preferência: use Copier sempre que possível.
#
#   Com Copier (recomendado):
#     copier copy gh:sua-org/gitops-template ./
#
#   Com este script (fallback):
#     APP_NAME=payments-api \
#     REPO_URL=https://github.com/org/repo \
#     bash bootstrap.sh
################################################################################

set -euo pipefail

################################################################################
# VARIÁVEIS — todas podem ser sobrescritas via env
################################################################################

APP_NAME="${APP_NAME:-myapp}"
REPO_URL="${REPO_URL:-https://github.com/sua-org/seu-repo}"
REGISTRY_URL="${REGISTRY_URL:-registry.example.com/${APP_NAME}}"
ARGOCD_NAMESPACE="${ARGOCD_NAMESPACE:-argocd}"
GATEWAY_NAME="${GATEWAY_NAME:-main-gateway}"
GATEWAY_NAMESPACE="${GATEWAY_NAMESPACE:-gateway-system}"
TARGET_REVISION_PRODUCTION="${TARGET_REVISION_PRODUCTION:-main}"
TARGET_REVISION_STAGING="${TARGET_REVISION_STAGING:-develop}"
HOSTNAME_PRODUCTION="${HOSTNAME_PRODUCTION:-${APP_NAME}.example.com}"
HOSTNAME_STAGING="${HOSTNAME_STAGING:-${APP_NAME}-staging.example.com}"
REPLICAS_PRODUCTION="${REPLICAS_PRODUCTION:-3}"
REPLICAS_STAGING="${REPLICAS_STAGING:-1}"
AUTOSCALING_ENABLED="${AUTOSCALING_ENABLED:-true}"
MAINTAINER="${MAINTAINER:-Platform Team}"

# Diretório raiz do template (relativo a este script)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_DIR="${SCRIPT_DIR}/template"
OUTPUT_DIR="${OUTPUT_DIR:-${SCRIPT_DIR}/output}"

################################################################################
# CORES E LOGGING
################################################################################

if [[ -t 1 ]]; then
    C_GREEN='\033[0;32m'; C_BLUE='\033[0;34m'
    C_YELLOW='\033[1;33m'; C_RED='\033[0;31m'; C_RESET='\033[0m'
else
    C_GREEN=''; C_BLUE=''; C_YELLOW=''; C_RED=''; C_RESET=''
fi

log_info()    { echo -e "${C_BLUE}[INFO]${C_RESET} $*"; }
log_success() { echo -e "${C_GREEN}[OK]${C_RESET} $*"; }
log_warning() { echo -e "${C_YELLOW}[AVISO]${C_RESET} $*"; }
log_error()   { echo -e "${C_RED}[ERRO]${C_RESET} $*" >&2; }

################################################################################
# VALIDAÇÕES
################################################################################

validate() {
    local errors=0

    if [[ ! "$APP_NAME" =~ ^[a-z][a-z0-9-]{1,62}$ ]]; then
        log_error "APP_NAME inválido: '${APP_NAME}'. Use letras minúsculas, números e hífens."
        (( errors++ ))
    fi

    if [[ ! "$REPO_URL" =~ ^https?:// ]]; then
        log_error "REPO_URL inválida: '${REPO_URL}'. Deve começar com http:// ou https://"
        (( errors++ ))
    fi

    if [[ $errors -gt 0 ]]; then
        echo ""
        log_error "Corrija os erros acima e tente novamente."
        exit 1
    fi
}

################################################################################
# RENDERIZAÇÃO DE TEMPLATES
# Substitui placeholders Jinja simples ({{ var }}) usando envsubst.
# Placeholders duplos ({{- ... }}) são sintaxe Helm e são preservados.
################################################################################

render_template() {
    local src="$1"
    local dst="$2"

    mkdir -p "$(dirname "$dst")"

    # Exporta variáveis para envsubst
    export APP_NAME REPO_URL REGISTRY_URL ARGOCD_NAMESPACE
    export GATEWAY_NAME GATEWAY_NAMESPACE
    export TARGET_REVISION_PRODUCTION TARGET_REVISION_STAGING
    export HOSTNAME_PRODUCTION HOSTNAME_STAGING
    export REPLICAS_PRODUCTION REPLICAS_STAGING
    export AUTOSCALING_ENABLED MAINTAINER

    # Substitui apenas os placeholders Copier ({{ var }})
    # preserva sintaxe Helm ({{ .Values.* }}, {{- if ... }}, etc.)
    sed \
        -e "s|{{ app_name }}|${APP_NAME}|g" \
        -e "s|{{ repo_url }}|${REPO_URL}|g" \
        -e "s|{{ registry_url }}|${REGISTRY_URL}|g" \
        -e "s|{{ argocd_namespace }}|${ARGOCD_NAMESPACE}|g" \
        -e "s|{{ gateway_name }}|${GATEWAY_NAME}|g" \
        -e "s|{{ gateway_namespace }}|${GATEWAY_NAMESPACE}|g" \
        -e "s|{{ target_revision_production }}|${TARGET_REVISION_PRODUCTION}|g" \
        -e "s|{{ target_revision_staging }}|${TARGET_REVISION_STAGING}|g" \
        -e "s|{{ hostname_production }}|${HOSTNAME_PRODUCTION}|g" \
        -e "s|{{ hostname_staging }}|${HOSTNAME_STAGING}|g" \
        -e "s|{{ replicas_production }}|${REPLICAS_PRODUCTION}|g" \
        -e "s|{{ replicas_staging }}|${REPLICAS_STAGING}|g" \
        -e "s|{{ autoscaling_enabled }}|${AUTOSCALING_ENABLED}|g" \
        -e "s|{{ maintainer }}|${MAINTAINER}|g" \
        -e "s|{% now 'utc', '%Y-%m-%d' %}|$(date -u '+%Y-%m-%d')|g" \
        -e "/^{%/d" \
        "$src" > "$dst"

    log_info "Renderizado: ${dst#${OUTPUT_DIR}/}"
}

################################################################################
# CÓPIA E RENDERIZAÇÃO DOS TEMPLATES
################################################################################

render_all() {
    log_info "Renderizando templates em: ${OUTPUT_DIR}"
    echo ""

    if [[ ! -d "$TEMPLATE_DIR" ]]; then
        log_error "Diretório de templates não encontrado: ${TEMPLATE_DIR}"
        log_error "Execute este script a partir da raiz do repositório gitops-template."
        exit 1
    fi

    # Itera sobre todos os arquivos no diretório template/
    while IFS= read -r -d '' src; do
        local rel="${src#${TEMPLATE_DIR}/}"
        local dst="${OUTPUT_DIR}/${rel}"
        render_template "$src" "$dst"
    done < <(find "$TEMPLATE_DIR" -type f -print0 | sort -z)
}

################################################################################
# SUMÁRIO
################################################################################

print_summary() {
    local dirs files
    dirs=$(find "$OUTPUT_DIR" -type d | wc -l)
    files=$(find "$OUTPUT_DIR" -type f | wc -l)

    echo ""
    log_success "Estrutura gerada: ${dirs} diretórios, ${files} arquivos"
    echo ""
    log_info "Próximos passos:"
    echo "  1. Revise os arquivos em: ${OUTPUT_DIR}/"
    echo "  2. Configure o secret em argocd/repositories/repo-secret.yaml"
    echo "     (use Sealed Secrets ou ESO — nunca versione credenciais reais)"
    echo "  3. Aplique: kubectl apply -k ${OUTPUT_DIR}/argocd/"
    echo ""
    log_warning "Considere migrar para Copier para facilitar atualizações futuras:"
    echo "  pip install copier"
    echo "  copier copy gh:sua-org/gitops-template ./"
}

################################################################################
# MAIN
################################################################################

main() {
    echo ""
    log_info "Bootstrap GitOps — APP_NAME=${APP_NAME}"
    echo ""

    validate

    if [[ -d "$OUTPUT_DIR" ]] && [[ -n "$(ls -A "$OUTPUT_DIR" 2>/dev/null)" ]]; then
        log_warning "Diretório de saída já existe e não está vazio: ${OUTPUT_DIR}"
        read -rp "Sobrescrever? (s/N): " confirm
        if [[ ! "$confirm" =~ ^[sS]$ ]]; then
            log_info "Operação cancelada."
            exit 0
        fi
    fi

    render_all
    print_summary
}

main
exit 0
