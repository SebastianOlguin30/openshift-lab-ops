# OpenShift Local Lab Ops

Suite modular de scripts en **Bash** para auditar, operar y restablecer en menos de 3 minutos (**RNF-04**) el **Laboratorio Portable de Demostraciones Red Hat OpenShift Local (CRC)** de la Unidad Focus (**Grupo Datco Chile**).

---

## Ecosistema de Repositorios del Proyecto

| Componente | Repositorio | Stack Principal | Propósito |
| :--- | :--- | :--- | :--- |
| **Demo 1 (Stateless)** | [`openshift-stateless-demo`](https://github.com/SebastianOlguin30/openshift-stateless-demo) | Node.js 20 + Express + `node:test` | Balanceo multi-réplica (3 Pods) y Evaluador Cloud-Native. |
| **Demo 2 (Stateful)** | [`openshift-stateful-demo`](https://github.com/SebastianOlguin30/openshift-stateful-demo) | Python 3.12 + Flask + PostgreSQL + `pytest` | Persistencia en PVC (`30 GiB`) y *Self-Healing* ante fallos. |
| **Demo 3 (Quarkus)** | [`openshift-quarkus-demo`](https://github.com/SebastianOlguin30/openshift-quarkus-demo) | Quarkus 3.40 LTS (Java 21) + Mockito + JaCoCo | Microservicio ultra-liviano (`1.07s` inicio, `< 80 MB RAM`). |
| **Operación (Ops)** | [`openshift-lab-ops`](https://github.com/SebastianOlguin30/openshift-lab-ops) | Bash modular + ShellCheck CI | Diagnóstico del Host/clúster y reseteo rápido (`< 3 min`). |

---

## Estructura Modular

```text
openshift-lab-ops/
├── lib/
│   └── common.sh        # Utilidades compartidas (logging, carga de entorno oc, health checks HTTP/TLS con reintentos)
├── status-check.sh      # Auditoría de Host RHEL, VM CRC, DNS wildcard offline, PVCs y 3 demos
├── reset-demos.sh       # Limpieza de Pods fallidos/evicted y recuperación completa o selectiva (< 3 min)
└── .github/workflows/
    └── ci.yml           # Validación de permisos, sintaxis (bash -n) y análisis estático (ShellCheck)
```

---

## Requisitos e Instalación

* **Requisitos:** Linux (RHEL 9.x), Red Hat OpenShift Local (`crc`), CLI `oc`, `curl` y `bash >= 4`.

```bash
git clone [https://github.com/SebastianOlguin30/openshift-lab-ops.git](https://github.com/SebastianOlguin30/openshift-lab-ops.git)
cd openshift-lab-ops
chmod +x lib/common.sh status-check.sh reset-demos.sh
```

---

## Guía de Uso

### 1. Diagnóstico integral del laboratorio (`status-check.sh`)
Verifica margen de RAM libre en el Host (**RNF-02**), estado de la VM y disco de CRC, resolución Wildcard DNS offline `*.apps-crc.testing` (**RNF-03**), PVC `postgresql-pvc` en estado `Bound` (**RF-04**), salud HTTP 200 de las 3 demos y consumo `< 80 MB` de Quarkus (**RF-05**):

```bash
./status-check.sh
```

### 2. Reseteo rápido entre reuniones comerciales (`reset-demos.sh`)
Elimina Pods `Failed`/`Evicted` y `Completed`, asegura estrategia `Recreate` en PostgreSQL (evitando bloqueos *Multi-Attach* en PVC `RWO`), reinicia los despliegues y cronometra el cumplimiento de **RNF-04 (`< 180s`)**:

```bash
# Reseteo completo de las 3 demos (conservando datos en PostgreSQL)
./reset-demos.sh --all

# Reseteo completo purgando registros de prueba previos de Demo 2
./reset-demos.sh --all --purge-db

# Reseteo selectivo por escenario
./reset-demos.sh --stateless
./reset-demos.sh --stateful
./reset-demos.sh --quarkus
```

* **Tiempo verificado en Lenovo ThinkPad X13:** `63 segundos` (`< 180 segundos` comprometidos).

---

## Validación Estática Local (CI)

```bash
bash -n lib/common.sh status-check.sh reset-demos.sh
shellcheck -x -S warning lib/common.sh status-check.sh reset-demos.sh
```
