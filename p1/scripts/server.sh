#!/bin/bash

set -e

SERVER_IP="192.168.56.110"
TOKEN_FILE="/var/lib/rancher/k3s/server/node-token"
SHARED_TOKEN_FILE="/vagrant/k3s_token"

echo "---------- Configuration réseau"

# Désactiver IPv6 dans cette VM.
cat >> /etc/sysctl.conf <<EOF
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
EOF

sysctl -p

# Forcer APT à utiliser IPv4.
echo 'Acquire::ForceIPv4 "true";' \
    > /etc/apt/apt.conf.d/99force-ipv4


echo "---------- Installation des prérequis"

export DEBIAN_FRONTEND=noninteractive

apt-get update -o Acquire::ForceIPv4=true
apt-get install -y curl ca-certificates


echo "---------- Désactivation du swap"

swapoff -a
sed -i '/ swap / s/^/#/' /etc/fstab


echo "---------- Détection de l'interface privée"

IFACE=$(ip -o -4 addr show |
    awk -v ip="$SERVER_IP" '$4 ~ "^" ip "/" {print $2}')

if [ -z "$IFACE" ]; then
    echo "ERREUR : interface associée à $SERVER_IP introuvable"
    ip -4 addr show
    exit 1
fi

echo "Interface détectée : $IFACE"


echo "---------- Installation de K3s Server"

curl -sfL https://get.k3s.io | sh -s - server \
    --node-ip="$SERVER_IP" \
    --flannel-iface="$IFACE" \
    --write-kubeconfig-mode=644 \
    --disable=traefik


echo "---------- Attente de K3s Server"

attempt=0
max_attempts=30

until k3s kubectl get nodes --no-headers 2>/dev/null |
    grep -q "Ready"; do

    if [ "$attempt" -ge "$max_attempts" ]; then
        echo "ERREUR : K3s Server ne devient pas Ready"
        journalctl -u k3s.service -n 50 --no-pager
        exit 1
    fi

    echo "K3s Server pas encore prêt ($attempt/$max_attempts)"
    sleep 2
    attempt=$((attempt + 1))
done


echo "---------- Partage du token"

until [ -s "$TOKEN_FILE" ]; do
    sleep 2
done

cp "$TOKEN_FILE" "$SHARED_TOKEN_FILE"
chmod 644 "$SHARED_TOKEN_FILE"


echo "---------- K3s Server installé"

k3s kubectl get nodes -o wide