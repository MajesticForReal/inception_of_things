#!/bin/bash

set -e

CLUSTER_NAME="iot-cluster"
ARGOCD_NAMESPACE="argocd"
DEV_NAMESPACE="dev"

echo "---------- Vérification de Docker"

if ! command -v docker >/dev/null 2>&1; then
    echo "Docker n'est pas installé"
    echo "---------- Installation de Docker"

    sudo apt-get update
    sudo apt-get install -y docker.io

    sudo systemctl enable docker
    sudo systemctl start docker
else
    echo "Docker est déjà installé"
fi


echo "---------- Vérification de kubectl"

if ! command -v kubectl >/dev/null 2>&1; then
    echo "---------- Installation de kubectl"

    curl -LO "https://dl.k8s.io/release/$(curl -L -s \
        https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"

    chmod +x kubectl

    sudo mv kubectl /usr/local/bin/kubectl
else
    echo "kubectl est déjà installé"
fi


echo "---------- Vérification de K3d"

if ! command -v k3d >/dev/null 2>&1; then
    echo "---------- Installation de K3d"

    curl -s https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash
else
    echo "K3d est déjà installé"
fi


echo "---------- Création du cluster K3d"

if ! k3d cluster list | grep -q "$CLUSTER_NAME"; then

    k3d cluster create "$CLUSTER_NAME" \
        --port "8888:30080@loadbalancer"

else
    echo "Le cluster $CLUSTER_NAME existe déjà"
fi


echo "---------- Attente de Kubernetes"

attempt=0
max_attempts=60

until kubectl get nodes >/dev/null 2>&1; do

    if [ "$attempt" -ge "$max_attempts" ]; then
        echo "ERREUR : Kubernetes ne répond pas"
        exit 1
    fi

    echo "Kubernetes pas encore prêt ($attempt/$max_attempts)"

    sleep 2

    attempt=$((attempt + 1))
done


echo "---------- Création du namespace Argo CD"

kubectl create namespace "$ARGOCD_NAMESPACE" \
    --dry-run=client \
    -o yaml | kubectl apply -f -


echo "---------- Création du namespace dev"

kubectl create namespace "$DEV_NAMESPACE" \
    --dry-run=client \
    -o yaml | kubectl apply -f -


echo "---------- Installation de Argo CD"

kubectl apply \
    --server-side \
    --force-conflicts \
    -n "$ARGOCD_NAMESPACE" \
    -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml


echo "---------- Attente de Argo CD"

kubectl wait \
    --for=condition=Ready \
    pods \
    --all \
    -n "$ARGOCD_NAMESPACE" \
    --timeout=300s


echo "---------- Déploiement de l'application Argo CD"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

kubectl apply \
    -f "$SCRIPT_DIR/../confs/argocd-app.yaml"


echo "---------- Vérification finale"

kubectl get namespaces

echo "---------- Pods Argo CD"
kubectl get pods -n "$ARGOCD_NAMESPACE"

echo "---------- Applications Argo CD"
kubectl get applications -n "$ARGOCD_NAMESPACE"

echo "---------- Pods dev"
kubectl get pods -n "$DEV_NAMESPACE"

echo "---------- P3 installée avec succès"