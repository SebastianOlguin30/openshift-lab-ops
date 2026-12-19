#!/usr/bin/env bash
# Librería compartida de utilidades y validaciones para el Laboratorio OpenShift Local

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

log_header() {
  echo -e "\n${CYAN}${BOLD}=== $1 ===${NC}"
}

log_ok() {
  echo -e "${GREEN}[OK]${NC} $1"
}

log_warn() {
  echo -e "${YELLOW}[WARN]${NC} $1"
}

log_err() {
  echo -e "${RED}[ERROR]${NC} $1"
}

load_oc_env() {
  if ! command -v oc >/dev/null 2>&1; then
    if command -v crc >/dev/null 2>&1; then
      eval "$(crc oc-env)"
    else
      log_err "No se encontró 'oc' ni 'crc' en el PATH."
      exit 1
    fi
  fi

  if ! oc whoami >/dev/null 2>&1; then
    log_err "No hay sesión activa en OpenShift. Inicia sesión con 'oc login' o verifica 'crc start'."
    exit 1
  fi
}

check_http_health() {
  local name="$1"
  local url="$2"
  local code="000"

  # Hasta 3 intentos con 2s de pausa para absorber la sincronización de HAProxy tras un rollout
  for _ in 1 2 3; do
    code=$(curl -skL -o /dev/null -w "%{http_code}" --max-time 4 "$url" 2>/dev/null) || true
    if [[ "$code" == "200" ]]; then
      log_ok "$name responde HTTP 200 ($url)"
      return 0
    fi
    sleep 2
  done

  log_err "$name no responde correctamente (HTTP $code en $url)"
  return 1
}
