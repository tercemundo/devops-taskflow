#!/usr/bin/env bash
set -euo pipefail

echo "=== [1/6] Actualizando sistema e instalando utilidades base en Debian 12 ==="
sudo apt-get update && sudo apt-get install -y \
  curl wget git jq unzip gnupg ca-certificates lsb-release \
  apt-transport-https software-properties-common python3-pip python3-venv

echo "=== [2/6] Instalando Docker Engine Oficial ==="
sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/debian/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg --yes
sudo chmod a+r /etc/apt/keyrings/docker.gpg
echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/debian \
  $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \
  sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo usermod -aG docker "$USER"

echo "=== [3/6] Instalando kubectl, Kind y Helm ==="
KUBECTL_VER=$(curl -L -s https://dl.k8s.io/release/stable.txt)
curl -LO "https://dl.k8s.io/release/${KUBECTL_VER}/bin/linux/amd64/kubectl"
sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl && rm kubectl

curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.24.0/kind-linux-amd64
chmod +x ./kind && sudo mv ./kind /usr/local/bin/kind

curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash

echo "=== [4/6] Instalando Trivy, Syft y Cosign (Supply Chain Security) ==="
curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sudo sh -s -- -b /usr/local/bin
curl -sSfL https://raw.githubusercontent.com/anchore/syft/main/install.sh | sudo sh -s -- -b /usr/local/bin
curl -O -L "https://github.com/sigstore/cosign/releases/latest/download/cosign-linux-amd64"
sudo mv cosign-linux-amd64 /usr/local/bin/cosign && sudo chmod +x /usr/local/bin/cosign

echo "=== [5/6] Instalando Ansible y herramientas de calidad ==="
sudo apt-get install -y ansible ansible-lint pre-commit

echo "=== [6/6] Verificando versiones instaladas ==="
git --version
docker --version
docker compose version
kubectl version --client
kind --version
helm version --short
trivy --version | head -n 2
ansible --version | head -n 1

echo ">>> Listo. Cierra sesion y vuelve a entrar para aplicar el grupo docker sin sudo."
