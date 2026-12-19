#!/usr/bin/env bash
# Script de verificación rápida de salud del Host RHEL, CRC y las 3 Demos (RNF-02, RNF-03)

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/common.sh"

ERRORS=0

echo -e "${BOLD}==============================================================${NC}"
echo -e "${BOLD}  LABORATORIO PORTABLE OPENSHIFT LOCAL - STATUS CHECK${NC}"
echo -e "${BOLD}  Fecha: $(date '+%Y-%m-%d %H:%M:%S') | Host: $(hostname)${NC}"
echo -e "${BOLD}==============================================================${NC}"

# 1. Validación de Memoria RAM del Host (RNF-02)
log_header "1. Recursos del Sistema Host (Lenovo ThinkPad X13)"
read -r MEM_TOTAL_MB MEM_AVAIL_MB <<< "$(free -m | awk '/^Mem:/ {print $2, $7}')"
MEM_AVAIL_GB=$(awk "BEGIN {printf \"%.2f\", $MEM_AVAIL_MB/1024}")
MEM_TOTAL_GB=$(awk "BEGIN {printf \"%.2f\", $MEM_TOTAL_MB/1024}")

if (( MEM_AVAIL_MB >= 4096 )); then
  log_ok "RAM disponible en Host: ${MEM_AVAIL_GB} GB de ${MEM_TOTAL_GB} GB totales."
else
  log_warn "RAM disponible ajustada en Host: ${MEM_AVAIL_GB} GB de ${MEM_TOTAL_GB} GB (revisar apps abiertas)."
fi

# 2. Estado de OpenShift Local (CRC)
log_header "2. Estado de la Máquina Virtual CRC y Sesión OpenShift"
if command -v crc >/dev/null 2>&1; then
  CRC_OUT=$(crc status 2>&1)
  echo "$CRC_OUT" | grep -E "CRC VM:|OpenShift:|RAM Usage:|Disk Usage:" || true
  if echo "$CRC_OUT" | grep -q "OpenShift:.*Running"; then
    log_ok "Clúster OpenShift Local en estado Running."
  else
    log_err "OpenShift Local no está Running."
    ((ERRORS++))
  fi
else
  log_warn "Comando 'crc' no disponible en PATH."
fi

load_oc_env
log_ok "Conectado a API OpenShift como usuario: $(oc whoami)"

# 3. Resolución DNS Local Offline (RNF-03)
log_header "3. Resolución DNS Wildcard Offline (*.apps-crc.testing)"
if getent hosts console-openshift-console.apps-crc.testing >/dev/null 2>&1; then
  RESOLVED_IP=$(getent hosts console-openshift-console.apps-crc.testing | awk '{print $1}')
  log_ok "Wildcard DNS operativo (*.apps-crc.testing -> $RESOLVED_IP)."
else
  log_err "Falla en resolución local de *.apps-crc.testing."
  ((ERRORS++))
fi

# 4. Estado de Pods y Almacenamiento por Demo
log_header "4. Salud de Cargas de Trabajo (3 Demos)"

check_namespace_pods() {
  local ns="$1"
  local running failed
  running=$(oc get pods -n "$ns" --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l)
  failed=$(oc get pods -n "$ns" --field-selector=status.phase=Failed --no-headers 2>/dev/null | wc -l)
  if (( running > 0 )); then
    log_ok "Namespace '$ns': $running Pod(s) Running."
  else
    log_err "Namespace '$ns': 0 Pods Running."
    ((ERRORS++))
  fi
  if (( failed > 0 )); then
    log_warn "Namespace '$ns': $failed Pod(s) en estado Failed/Evicted (ejecutar reset-demos.sh)."
  fi
}

check_namespace_pods "demo-stateless"
check_namespace_pods "demo-stateful"
check_namespace_pods "demo-quarkus"

# Validar PVC Bound en Demo 2 (RF-04)
PVC_STATUS=$(oc get pvc postgresql-pvc -n demo-stateful -o jsonpath='{.status.phase}' 2>/dev/null || echo "Missing")
if [[ "$PVC_STATUS" == "Bound" ]]; then
  log_ok "Demo 2 PVC 'postgresql-pvc' en estado Bound."
else
  log_err "Demo 2 PVC 'postgresql-pvc' en estado: $PVC_STATUS"
  ((ERRORS++))
fi

# 5. Pruebas HTTP en vivo y métricas de Quarkus (RF-03, RF-04, RF-05)
log_header "5. Endpoints HTTP y Verificación de Eficiencia"
check_http_health "Demo 1 (Stateless Node.js)" "http://openshift-stateless-demo-demo-stateless.apps-crc.testing/api/v1/health" || ((ERRORS++))
check_http_health "Demo 2 (Stateful Python+PG)" "http://web-stateful-demo-stateful.apps-crc.testing/api/v1/health" || ((ERRORS++))
check_http_health "Demo 3 (Quarkus Ready)"     "http://openshift-quarkus-demo-demo-quarkus.apps-crc.testing/q/health/ready" || ((ERRORS++))

QUARKUS_RUNTIME=$(curl -s --max-time 4 "http://openshift-quarkus-demo-demo-quarkus.apps-crc.testing/api/v1/runtime" || true)
if [[ -n "$QUARKUS_RUNTIME" ]]; then
  Q_RAM=$(echo "$QUARKUS_RUNTIME" | grep -oE '"usedMemoryMb":[0-9]+' | cut -d':' -f2 || echo "")
  if [[ -n "$Q_RAM" ]] && (( Q_RAM < 80 )); then
    log_ok "Demo 3 Quarkus consumo actual de memoria: ${Q_RAM} MB (< 80 MB - RF-05 CUMPLIDO)."
  elif [[ -n "$Q_RAM" ]]; then
    log_warn "Demo 3 Quarkus consumo actual de memoria: ${Q_RAM} MB."
  fi
fi

# Resumen final
echo -e "\n${BOLD}--------------------------------------------------------------${NC}"
if (( ERRORS == 0 )); then
  log_ok "LABORATORIO 100% OPERATIVO Y LISTO PARA DEMOSTRACIÓN COMERCIAL."
  exit 0
else
  log_err "Se detectaron $ERRORS problema(s). Ejecuta './reset-demos.sh' para recuperar el entorno."
  exit 1
fi
