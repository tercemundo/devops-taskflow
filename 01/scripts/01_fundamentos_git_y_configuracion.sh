#!/usr/bin/env bash
# ============================================================================
# ESCENARIO — Ejercicio 01: fundamentos de Git, terminal y configuración
# Módulo: 01 (Git y Gitea Local desde Cero) · Bloque 01 · Fundamentos
#
# Deja armado:
#   /tmp/lab-git-01-fundamentos/home     HOME aislado (sin .gitconfig)
#   /tmp/lab-git-01-fundamentos/equipo   proyecto de práctica, SIN git init
#
# IMPORTANTE: el HOME aislado es a propósito. El ejercicio escribe con
# `git config --global` y no debe tocar ~/.gitconfig de quien corre el lab.
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-git-01-fundamentos"
HOME_LAB="$WORK_DIR/home"
PROYECTO="$WORK_DIR/equipo"

rm -rf "$WORK_DIR"
mkdir -p "$HOME_LAB" "$PROYECTO/src"

cat << 'EOF' > "$PROYECTO/README.md"
# mi-app-gitea

Proyecto de práctica del Bloque 01 del módulo 01.
EOF

cat << 'EOF' > "$PROYECTO/notas.txt"
- verificar la version de git
- configurar identidad global
- probar el alias tree
EOF

chmod 700 "$HOME_LAB"

cat << EOF
=================================================================
ESCENARIO LISTO EN: $WORK_DIR
  HOME aislado     : $HOME_LAB   (vacio, sin .gitconfig)
  proyecto         : $PROYECTO  (archivos listos, todavia sin git)

CONSIGNA (instalacion, terminal, identidad y alcances de configuracion):
0. Aisla tu HOME para no tocar tu configuracion real:
   export HOME=$HOME_LAB
1. Verifica la instalación y movete por el proyecto:
   git --version
   cd $PROYECTO ; pwd ; ls -la
   mkdir -p src ; touch src/main.py
2. Configura tu identidad y la rama por defecto (alcance --global):
   git config --global user.name "Ana Dev"
   git config --global user.email "ana@local.dev"
   git config --global init.defaultBranch main
   git config --global alias.tree "log --graph --decorate --all --oneline"
   cat \$HOME/.gitconfig
3. Mirá los tres alcances:
   git config --system --list     # /etc/gitconfig, de la maquina
   git config --global --list     # ~/.gitconfig, tuyo
4. Creá el repositorio y fijá un valor SOLO para este proyecto (--local):
   git init -b main
   git config --local user.name "Ana Local"
   git config --local --list
   git config --list --show-origin   # de donde viene cada clave
5. Probá el alias sobre el historial:
   git add -A && git commit -m "docs: notas iniciales del bloque 01"
   git tree
=================================================================
EOF
