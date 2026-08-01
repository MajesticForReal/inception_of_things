#!/bin/bash

set -e

SERVER_IP="192.168.56.110"
WORKER_IP="192.168.56.111"
SHARED_TOKEN_FILE="/vagrant/k3s_token"

echo "---------- Configuration réseau"

# Même configuration que sur le Server.
cat >> /etc/sysctl.conf <<EOF
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
EOF

sysctl -p

echo 'Acquire::ForceIPv4 "true";' \
    > /etc/apt/apt.conf.d/99force-ipv4


echo "---------- Installation des prérequis"

export DEBIAN_FRONTEND=noninteractive

apt-get update -o Acquire::ForceIPv4=true
apt-get install -y curl ca-certificates netcat-openbsd


echo "---------- Désactivation du swap"

swapoff -a
sed -i '/ swap / s/^/#/' /etc/fstab


echo "---------- Attente du token"

attempt=0
max_attempts=60

until [ -s "$SHARED_TOKEN_FILE" ]; do
    if [ "$attempt" -ge "$max_attempts" ]; then
        echo "ERREUR : token K3s indisponible"
        exit 1
    fi

    sleep 2
    attempt=$((attempt + 1))
done

K3S_TOKEN=$(cat "$SHARED_TOKEN_FILE")


echo "---------- Attente du Server sur le port 6443"

attempt=0
max_attempts=30

until nc -z -w5 "$SERVER_IP" 6443; do
    if [ "$attempt" -ge "$max_attempts" ]; then
        echo "ERREUR : K3s Server inaccessible sur le port 6443"
        exit 1
    fi

    echo "Server pas encore accessible ($attempt/$max_attempts)"
    sleep 5
    attempt=$((attempt + 1))
done


echo "---------- Détection de l'interface privée"

IFACE=$(ip -o -4 addr show |
    awk -v ip="$WORKER_IP" '$4 ~ "^" ip "/" {print $2}')

if [ -z "$IFACE" ]; then
    echo "ERREUR : interface associée à $WORKER_IP introuvable"
    ip -4 addr show
    exit 1
fi

echo "Interface détectée : $IFACE"


echo "---------- Installation de K3s Agent"

curl -sfL https://get.k3s.io | \
    K3S_URL="https://${SERVER_IP}:6443" \
    K3S_TOKEN="$K3S_TOKEN" \
    sh -s - agent \
        --node-ip="$WORKER_IP" \
        --flannel-iface="$IFACE"


echo "---------- Vérification de K3s Agent"

if ! systemctl is-active --quiet k3s-agent; then
    echo "ERREUR : K3s Agent n'a pas démarré"
    journalctl -u k3s-agent.service -n 50 --no-pager
    exit 1
fi

echo "---------- K3s Agent installé"