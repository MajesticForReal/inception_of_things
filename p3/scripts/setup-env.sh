#!/bin/bash

set -e

TARGET_USER="${1:-iot}"

echo "======================================"
echo "===     INSTALLATION ENV P3         ==="
echo "======================================"

if [ "$(id -u)" -ne 0 ]; then
    echo "ERREUR : setup-env.sh doit être lancé en root."
    exit 1
fi


# =========================
# PACKAGES
# =========================

echo
echo "---------- Packages de base"

apt-get update

apt-get install -y \
    curl \
    ca-certificates \
    docker.io \
    openssh-server


# =========================
# DOCKER
# =========================

echo
echo "---------- Docker"

systemctl enable docker
systemctl start docker

if ! id -nG "$TARGET_USER" | grep -qw docker; then
    usermod -aG docker "$TARGET_USER"
fi

docker --version


# =========================
# SSH
# =========================

echo
echo "---------- SSH"

systemctl enable ssh
systemctl start ssh

mkdir -p /etc/ssh/sshd_config.d

cat > /etc/ssh/sshd_config.d/99-iot.conf <<EOF
PasswordAuthentication yes
KbdInteractiveAuthentication yes
UsePAM yes
EOF

systemctl restart ssh

systemctl is-active --quiet ssh

echo "SSH actif."


# =========================
# KUBECTL
# =========================

echo
echo "---------- kubectl"

if ! command -v kubectl >/dev/null 2>&1; then

    KUBECTL_VERSION="$(
        curl -L -s https://dl.k8s.io/release/stable.txt
    )"

    curl -Lo /tmp/kubectl \
        "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl"

    install \
        -o root \
        -g root \
        -m 0755 \
        /tmp/kubectl \
        /usr/local/bin/kubectl

    rm -f /tmp/kubectl
fi

kubectl version --client


# =========================
# K3D
# =========================

echo
echo "---------- K3d"

if ! command -v k3d >/dev/null 2>&1; then

    curl -s \
        https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh \
        | bash
fi

k3d version


echo
echo "======================================"
echo "Environnement P3 installé."
echo "======================================"