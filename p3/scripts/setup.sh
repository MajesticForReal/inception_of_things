#!/bin/bash

set -e

CLUSTER_NAME="p3"
ARGOCD_NAMESPACE="argocd"
DEV_NAMESPACE="dev"


echo "======================================"
echo "===          SETUP P3               ==="
echo "======================================"


# =========================
# CLUSTER K3D
# =========================

echo
echo "---------- Cluster K3d"

if ! k3d cluster list | grep -q "$CLUSTER_NAME"; then

    k3d cluster create "$CLUSTER_NAME" \
        --port "8888:80@loadbalancer"

else
    echo "Cluster $CLUSTER_NAME déjà présent."
fi


# =========================
# KUBERNETES
# =========================

echo
echo "---------- Attente Kubernetes"

attempt=0
max_attempts=60

until kubectl get nodes >/dev/null 2>&1
do

    if [ "$attempt" -ge "$max_attempts" ]; then
        echo "ERREUR : Kubernetes ne répond pas."
        exit 1
    fi

    sleep 2
    attempt=$((attempt + 1))
done

kubectl get nodes


# =========================
# NAMESPACES
# =========================

echo
echo "---------- Namespaces"

kubectl create namespace "$ARGOCD_NAMESPACE" \
    --dry-run=client \
    -o yaml |
    kubectl apply -f -

kubectl create namespace "$DEV_NAMESPACE" \
    --dry-run=client \
    -o yaml |
    kubectl apply -f -


# =========================
# ARGO CD
# =========================

echo
echo "---------- Installation Argo CD"

kubectl apply \
    --server-side \
    --force-conflicts \
    --namespace "$ARGOCD_NAMESPACE" \
    -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

echo
echo "---------- Attente Argo CD"

kubectl wait \
    --for=condition=Ready \
    pod \
    --all \
    --namespace "$ARGOCD_NAMESPACE" \
    --timeout=300s


# =========================
# APPLICATION
# =========================

echo
echo "---------- Application Argo CD"

kubectl apply \
    -f ./confs/argocd-app.yaml


echo
echo "---------- Attente application Argo CD"

attempt=0
max_attempts=60

until kubectl get application playground \
    --namespace "$ARGOCD_NAMESPACE" \
    >/dev/null 2>&1
do

    if [ "$attempt" -ge "$max_attempts" ]; then
        echo "ERREUR : application Argo CD introuvable."
        exit 1
    fi

    sleep 2
    attempt=$((attempt + 1))
done


# =========================
# ATTENTE DEV
# =========================

echo
echo "---------- Attente application playground"

attempt=0
max_attempts=120

until kubectl get pods \
    --namespace "$DEV_NAMESPACE" \
    --no-headers \
    2>/dev/null |
    grep -q "Running"
do

    if [ "$attempt" -ge "$max_attempts" ]; then
        echo "ERREUR : application playground non disponible."
        exit 1
    fi

    sleep 2
    attempt=$((attempt + 1))
done


# =========================
# ÉTAT FINAL
# =========================

echo
echo "======================================"
echo "===            ÉTAT FINAL           ==="
echo "======================================"

echo
echo "Namespaces :"
kubectl get namespaces

echo
echo "Pods Argo CD :"
kubectl get pods \
    --namespace "$ARGOCD_NAMESPACE"

echo
echo "Application Argo CD :"
kubectl get applications \
    --namespace "$ARGOCD_NAMESPACE"

echo
echo "Ressources dev :"
kubectl get all \
    --namespace "$DEV_NAMESPACE"

echo
echo "Ingress dev :"
kubectl get ingress \
    --namespace "$DEV_NAMESPACE"


# =========================
# PASSWORD ARGO CD
# =========================

echo
echo "Mot de passe admin Argo CD :"

kubectl \
    --namespace "$ARGOCD_NAMESPACE" \
    get secret argocd-initial-admin-secret \
    -o jsonpath="{.data.password}" |
    base64 -d

echo
echo


# =========================
# UI ARGO CD
# =========================

if ! pgrep -f \
    "kubectl.*port-forward.*argocd-server" \
    >/dev/null 2>&1
then

    nohup kubectl port-forward \
        --address 0.0.0.0 \
        svc/argocd-server \
        --namespace "$ARGOCD_NAMESPACE" \
        8080:443 \
        >/tmp/argocd-port-forward.log \
        2>&1 \
        </dev/null &
fi


echo
echo "======================================"
echo "Argo CD UI : https://localhost:8080"
echo "Application: http://localhost:8888"
echo "======================================"