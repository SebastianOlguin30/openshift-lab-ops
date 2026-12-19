#!/usr/bin/env bash
# Script de reseteo ágil de demostraciones (< 3 minutos - RNF-04)

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/common.sh"

RESET_STATELESS=false
RESET_STATEFUL=false
RESET_QUARKUS=false
PURGE_DB=false

usage() {
  cat << USAGE
Uso: ./reset-demos.sh [opciones]

Opciones:
  --all         Resetea las 3 demostraciones (opción por defecto si no se pasan filtros)
  --stateless   Resetea únicamente Demo 1 (Node.js - 3 réplicas)
  --stateful    Resetea únicamente Demo 2 (Python Flask + PostgreSQL + estrategia Recreate)
  --quarkus     Resetea únicamente Demo 3 (Quarkus Cloud-Native)
  --purge-db    Limpia los registros de prueba en PostgreSQL (TRUNCATE registros_persistencia)
  -h, --help    Muestra esta ayuda
USAGE
}

if [[ $# -eq 0 ]]; then
  RESET_STATELESS=true
  RESET_STATEFUL=true
  RESET_QUARKUS=true
else
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --all)       RESET_STATELESS=true; RESET_STATEFUL=true; RESET_QUARKUS=true ;;
      --stateless) RESET_STATELESS=true ;;
      --stateful)  RESET_STATEFUL=true ;;
      --quarkus)   RESET_QUARKUS=true ;;
      --purge-db)  PURGE_DB=true; RESET_STATEFUL=true ;;
      -h|--help)   usage; exit 0 ;;
      *)           log_err "Opción desconocida: $1"; usage; exit 1 ;;
    esac
    shift
  done
fi

START_TS=$(date +%s)
load_oc_env

cleanup_namespace() {
  local ns="$1"
  log_ok "Limpiando Pods Failed/Evicted y Completed en '$ns'..."
  oc delete pod --field-selector=status.phase==Failed -n "$ns" --ignore-not-found >/dev/null 2>&1 || true
  oc delete pod --field-selector=status.phase==Succeeded -n "$ns" --ignore-not-found >/dev/null 2>&1 || true
}

# --- DEMO 1: STATELESS (Node.js - 3 réplicas para balanceo) ---
if [[ "$RESET_STATELESS" == true ]]; then
  log_header "Reseteando Demo 1: Stateless (demo-stateless)"
  cleanup_namespace "demo-stateless"
  oc scale deployment/openshift-stateless-demo --replicas=3 -n demo-stateless >/dev/null
  oc rollout restart deployment/openshift-stateless-demo -n demo-stateless >/dev/null
  oc rollout status deployment/openshift-stateless-demo -n demo-stateless --timeout=120s
  log_ok "Demo 1 restablecida con 3 réplicas activas."
fi

# --- DEMO 2: STATEFUL (Python Flask + PostgreSQL con PVC RWO) ---
if [[ "$RESET_STATEFUL" == true ]]; then
  log_header "Reseteando Demo 2: Stateful (demo-stateful)"
  cleanup_namespace "demo-stateful"

  # Garantizar 1 réplica y estrategia Recreate para evitar bloqueo Multi-Attach en PVC RWO
  oc patch deployment/postgresql-stateful -n demo-stateful \
    -p '{"spec":{"replicas":1,"strategy":{"type":"Recreate"}}}' >/dev/null
  oc rollout status deployment/postgresql-stateful -n demo-stateful --timeout=120s

  if [[ "$PURGE_DB" == true ]]; then
    PG_POD=$(oc get pods -n demo-stateful -l app=postgresql-stateful --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}')
    if [[ -n "$PG_POD" ]]; then
      log_ok "Purgando registros de prueba previos en PostgreSQL ($PG_POD)..."
      oc exec "$PG_POD" -n demo-stateful -- bash -c \
        'psql -U "${POSTGRESQL_USER:-postgres}" -d "${POSTGRESQL_DATABASE:-openshift_demo}" -c "TRUNCATE TABLE registros_persistencia RESTART IDENTITY;"' >/dev/null
      log_ok "Tabla registros_persistencia limpia y lista para el próximo cliente."
    else
      log_warn "No se encontró Pod PostgreSQL Running para purgar datos."
    fi
  fi

  oc scale deployment/web-stateful --replicas=1 -n demo-stateful >/dev/null
  oc rollout restart deployment/web-stateful -n demo-stateful >/dev/null
  oc rollout status deployment/web-stateful -n demo-stateful --timeout=120s
  log_ok "Demo 2 restablecida y conectada a PostgreSQL."
fi

# --- DEMO 3: QUARKUS CLOUD-NATIVE ---
if [[ "$RESET_QUARKUS" == true ]]; then
  log_header "Reseteando Demo 3: Quarkus Cloud-Native (demo-quarkus)"
  cleanup_namespace "demo-quarkus"
  oc scale deployment/openshift-quarkus-demo --replicas=1 -n demo-quarkus >/dev/null
  oc rollout restart deployment/openshift-quarkus-demo -n demo-quarkus >/dev/null
  oc rollout status deployment/openshift-quarkus-demo -n demo-quarkus --timeout=120s

  START_LOG=$(oc logs deployment/openshift-quarkus-demo -n demo-quarkus 2>/dev/null | grep "started in" | tail -n 1 || true)
  [[ -n "$START_LOG" ]] && log_ok "Arranque Quarkus: $START_LOG"
fi

# Medición de tiempo total (RNF-04: < 180 segundos)
END_TS=$(date +%s)
ELAPSED=$(( END_TS - START_TS ))

log_header "Resultado de Recuperación (RNF-04)"
if (( ELAPSED < 180 )); then
  log_ok "Reseteo completado en ${ELAPSED} segundos (< 180s / 3 min - RNF-04 CUMPLIDO)."
else
  log_warn "Reseteo completado en ${ELAPSED} segundos (superó el umbral de 180s)."
fi

echo ""
sleep 4
"$SCRIPT_DIR/status-check.sh"
