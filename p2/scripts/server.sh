#!/bin/bash

set -e

SERVER_IP="192.168.56.110"
APPS_DIR="/vagrant/Apps"

echo "---------- Configuration réseau"

# Désactiver IPv6 dans la VM.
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
    --write-kubeconfig-mode=644

echo "---------- Attente de K3s"

attempt=0
max_attempts=60

until kubectl get nodes --no-headers 2>/dev/null |
    grep -q " Ready"; do

    if [ "$attempt" -ge "$max_attempts" ]; then
        echo "ERREUR : le nœud K3s ne devient pas Ready"
        journalctl -u k3s.service -n 50 --no-pager
        exit 1
    fi

    echo "K3s pas encore prêt ($attempt/$max_attempts)"
    sleep 2
    attempt=$((attempt + 1))
done

echo "---------- Attente de Traefik"

kubectl wait \
    --namespace kube-system \
    --for=condition=Available \
    deployment/traefik \
    --timeout=180s

echo "---------- Vérification des fichiers Kubernetes"

if [ ! -d "$APPS_DIR" ]; then
    echo "ERREUR : dossier $APPS_DIR introuvable"
    exit 1
fi

if [ ! -f "$APPS_DIR/kustomization.yaml" ]; then
    echo "ERREUR : fichier kustomization.yaml introuvable"
    exit 1
fi

echo "---------- Déploiement des applications"

kubectl apply -k "$APPS_DIR"

echo "---------- Attente des Deployments"

kubectl rollout status deployment/app1-deployment --timeout=180s
kubectl rollout status deployment/app2-deployment --timeout=180s
kubectl rollout status deployment/app3-deployment --timeout=180s

echo "---------- Vérification finale"

kubectl get nodes -o wide
kubectl get deployments
kubectl get pods -o wide
kubectl get services
kubectl get ingress

echo "---------- P2 installée avec succès"