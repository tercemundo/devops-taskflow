#!/usr/bin/env bash
# ============================================================================
# LAB 01 — CI básico con Gitea Actions local y tests Python
# Genera archivos exclusivamente en /tmp/lab-cicd-basico.
# No inicializa repositorios, no ejecuta tests ni contacta Gitea.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-cicd-basico"
EXPECTED_WORK_DIR="/tmp/lab-cicd-basico"
OWNER="01_lab_ci_basico_workflows_y_tests"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}
[[ ! -L "$WORK_DIR" ]] || {
  echo "ERROR: WORK_DIR no puede ser un enlace simbólico: $WORK_DIR" >&2
  exit 1
}
if [[ -e "$WORK_DIR" ]]; then
  [[ -d "$WORK_DIR" ]] || {
    echo "ERROR: WORK_DIR existe y no es un directorio: $WORK_DIR" >&2
    exit 1
  }
  actual_owner="$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)"
  [[ "$actual_owner" == "$OWNER" ]] || {
    echo "ERROR: $WORK_DIR no tiene la guarda de este lab; no se sobrescribe." >&2
    exit 1
  }
fi

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR/tests" "$WORK_DIR/.gitea/workflows"
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

cat <<'EOF' > taskflow.py
"""Lógica mínima de TaskFlow, sin dependencias externas."""


class TaskManager:
    """Administra tareas en memoria para practicar pruebas unitarias."""

    def __init__(self):
        self._tasks = []

    @staticmethod
    def _normalize(title):
        if not isinstance(title, str):
            raise TypeError("el título debe ser texto")
        title = " ".join(title.split())
        if not title:
            raise ValueError("el título no puede estar vacío")
        return title

    def add(self, title):
        title = self._normalize(title)
        if any(task["title"].casefold() == title.casefold()
               for task in self._tasks):
            raise ValueError("la tarea ya existe")
        task = {"title": title, "done": False}
        self._tasks.append(task)
        return dict(task)

    def complete(self, title):
        title = self._normalize(title)
        for task in self._tasks:
            if task["title"].casefold() == title.casefold():
                task["done"] = True
                return dict(task)
        raise KeyError(title)

    def list(self):
        """Devuelve copias para que el llamador no mute el estado interno."""
        return [dict(task) for task in self._tasks]
EOF

cat <<'EOF' > tests/__init__.py
# Permite que unittest discover recorra este directorio desde la raíz.
EOF

cat <<'EOF' > tests/test_taskflow.py
import unittest

from taskflow import TaskManager


class TaskManagerTests(unittest.TestCase):
    def setUp(self):
        self.manager = TaskManager()

    def test_add_normaliza_el_titulo(self):
        task = self.manager.add("  Preparar\n   informe  ")
        self.assertEqual(
            {"title": "Preparar informe", "done": False}, task
        )

    def test_add_rechaza_un_titulo_vacio(self):
        with self.assertRaises(ValueError):
            self.manager.add(" \n ")

    def test_add_rechaza_duplicados_sin_distinguir_mayusculas(self):
        self.manager.add("Revisar CI")
        with self.assertRaises(ValueError):
            self.manager.add("revisar ci")

    def test_complete_marca_la_tarea(self):
        self.manager.add("Probar workflow")
        completed = self.manager.complete("probar workflow")
        self.assertTrue(completed["done"])
        self.assertTrue(self.manager.list()[0]["done"])

    def test_complete_falla_si_la_tarea_no_existe(self):
        with self.assertRaises(KeyError):
            self.manager.complete("inexistente")

    def test_list_devuelve_copias(self):
        self.manager.add("A")
        external_copy = self.manager.list()
        external_copy[0]["done"] = True
        self.assertFalse(self.manager.list()[0]["done"])


if __name__ == "__main__":
    unittest.main()
EOF

cat <<'EOF' > .gitea/workflows/ci.yml
name: taskflow-lab-ci-basico

on:
  push:
  pull_request:
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: ${{ gitea.workflow }}-${{ gitea.ref }}
  cancel-in-progress: true

jobs:
  tests:
    name: unittest
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - name: Descargar el repositorio sin acciones externas
        uses: builtin:checkout

      - name: Comprobar el runtime Python del runner
        shell: bash
        run: python3 --version

      - name: Ejecutar pruebas y conservar el reporte del workspace
        shell: bash
        run: |
          set -euo pipefail
          python3 -m unittest discover -v 2>&1 | tee test-results.txt
EOF

cat <<'EOF' > .gitignore
__pycache__/
*.py[cod]
test-results.txt
.taskflow-lab-owner
.gitea-askpass.sh
EOF

cat <<EOF
=================================================================
ESCENARIO LISTO EN: $WORK_DIR
Sólo se generaron archivos locales; no hubo git init, red ni runs.

CONSIGNA (Gitea Actions local y unittest):
1. Ejecutá: python3 -m unittest discover -v
2. Revisá .gitea/workflows/ci.yml: triggers, job, steps y ubuntu-latest.
3. Comprobá builtin:checkout, contents:read, timeout y concurrency.
4. Ejecutá el answers para tests, checks estáticos y actionlint opcional.
5. El modo live exige RUN_GITEA_LIVE=1 y el runtime local fuera del repo.
   Puede crear taskflow-cicd-01, hacer push y observar un run por API.
=================================================================
EOF
