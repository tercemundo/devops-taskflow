#!/usr/bin/env bash
# ============================================================================
# SETUP INICIAL — Configura sudo para el usuario devops sin password
# ============================================================================
# Este script debe ejecutarse como root o con sudo.
# Agrega el usuario 'devops' al archivo sudoers.d para que pueda ejecutar
# comandos sudo sin que se le pida contraseña.
# ============================================================================
set -euo pipefail

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_info()  { printf "${GREEN}[INFO]${NC} %s\n" "$*"; }
log_warn()  { printf "${YELLOW}[WARN]${NC} %s\n" "$*"; }
log_error() { printf "${RED}[ERROR]${NC} %s\n" "$*" >&2; }

# Verificar que se ejecuta como root
if [[ $EUID -ne 0 ]]; then
   log_error "Este script debe ejecutarse como root (sudo $0)"
   exit 1
fi

# Usuario objetivo
TARGET_USER="devops"

# Verificar que el usuario existe
if ! id "$TARGET_USER" &>/dev/null; then
    log_error "El usuario '$TARGET_USER' no existe en el sistema"
    exit 1
fi

# Verificar que sudo está instalado
if ! command -v sudo &>/dev/null; then
    log_warn "sudo no está instalado. Instalando..."
    apt-get update && apt-get install -y sudo
    log_info "sudo instalado correctamente"
fi

# Archivo de configuración en sudoers.d
SUDOERS_FILE="/etc/sudoers.d/99-devops-nopasswd"

log_info "Configurando sudo sin password para el usuario '$TARGET_USER'..."

# Crear el archivo de configuración
cat > "$SUDOERS_FILE" <<EOF
# Permitir al usuario $TARGET_USER ejecutar cualquier comando sin password
# Generado automáticamente por setup_inicial.sh el $(date)
$TARGET_USER ALL=(ALL) NOPASSWD: ALL
EOF

# Establecer permisos correctos (obligatorio para sudoers.d)
chmod 440 "$SUDOERS_FILE"

# Validar la sintaxis del archivo sudoers
if visudo -c -f "$SUDOERS_FILE" &>/dev/null; then
    log_info "Archivo sudoers válido: $SUDOERS_FILE"
else
    log_error "Error de sintaxis en $SUDOERS_FILE. Revirtiendo..."
    rm -f "$SUDOERS_FILE"
    exit 1
fi

# Verificar que funciona
if sudo -u "$TARGET_USER" sudo -n true 2>/dev/null; then
    log_info "✓ Configuración verificada: '$TARGET_USER' puede usar sudo sin password"
else
    log_warn "La verificación automática falló, pero la configuración es sintácticamente correcta"
    log_warn "Prueba manual: sudo -u $TARGET_USER sudo -n true"
fi

log_info "Setup inicial completado exitosamente"
echo
echo "Resumen:"
echo "  - Usuario: $TARGET_USER"
echo "  - Archivo: $SUDOERS_FILE"
echo "  - Permisos: 440 (solo root puede modificar)"
echo "  - Comando de prueba: sudo -u $TARGET_USER sudo -n true"