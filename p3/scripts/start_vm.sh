#!/bin/bash

set -e

# =========================
# CONFIGURATION
# =========================

CURRENT_USER="${USER:-$(id -un)}"

VM_NAME="iot-p3"
VM_USER="iot"
VM_PASSWORD="iot42"
VM_HOSTNAME="iot-p3"

VM_MEMORY=4096
VM_CPUS=2
VM_DISK_SIZE=30000

SSH_HOST_PORT=2223
APP_HOST_PORT=8888
ARGOCD_HOST_PORT=8080


SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

GOINFRE_USER_DIR="/goinfre/$CURRENT_USER"
WORK_DIR="$GOINFRE_USER_DIR/iot-p3"

VM_DIR="$WORK_DIR/vm"
SSH_DIR="$WORK_DIR/ssh"
AUTOINSTALL_DIR="$WORK_DIR/autoinstall"

ISO_PATH="/sgoinfre/goinfre/ISO/ubuntu/26.04/ubuntu-26.04.1-live-server-amd64.iso"

SSH_PRIVATE_KEY="$SSH_DIR/id_ed25519"
SSH_PUBLIC_KEY="$SSH_DIR/id_ed25519.pub"

AUTOINSTALL_TEMPLATE="$AUTOINSTALL_DIR/ubuntu-autoinstall-user-data"

VM_ALREADY_EXISTS=false


# =========================
# FONCTIONS
# =========================

wait_for_ssh()
{
    echo
    echo "---------- Attente de SSH"

    local attempt=0
    local max_attempts=240

    while true
    do
        if ssh \
            -i "$SSH_PRIVATE_KEY" \
            -o IdentitiesOnly=yes \
            -o BatchMode=yes \
            -o PasswordAuthentication=no \
            -o KbdInteractiveAuthentication=no \
            -o StrictHostKeyChecking=no \
            -o UserKnownHostsFile=/dev/null \
            -o ConnectTimeout=2 \
            -p "$SSH_HOST_PORT" \
            "$VM_USER@127.0.0.1" \
            "true" \
            >/dev/null 2>&1
        then
            break
        fi

        if [ "$attempt" -ge "$max_attempts" ]; then
            echo
            echo "ERREUR : SSH n'est pas devenu disponible."
            exit 1
        fi

        echo "En attente de SSH dans la VM ($attempt/$max_attempts)"

        sleep 2
        attempt=$((attempt + 1))
    done

    echo
    echo "SSH disponible."
}


run_ssh()
{
    ssh \
        -i "$SSH_PRIVATE_KEY" \
        -o StrictHostKeyChecking=no \
        -o UserKnownHostsFile=/dev/null \
        -p "$SSH_HOST_PORT" \
        "$VM_USER@127.0.0.1" \
        "$@"
}


# =========================
# AFFICHAGE
# =========================

echo "======================================"
echo "===          IOT - P3 SETUP         ==="
echo "======================================"

echo
echo "Utilisateur : $CURRENT_USER"
echo "Dossier P3  : $PROJECT_DIR"
echo "Goinfre     : $WORK_DIR"


# =========================
# GOINFRE
# =========================

echo
echo "---------- Vérification de Goinfre"

if [ ! -d "/goinfre" ]; then
    echo "ERREUR : /goinfre n'existe pas."
    exit 1
fi

mkdir -p "$GOINFRE_USER_DIR"

if [ ! -w "$GOINFRE_USER_DIR" ]; then
    echo "ERREUR : $GOINFRE_USER_DIR n'est pas accessible en écriture."
    exit 1
fi

mkdir -p \
    "$VM_DIR" \
    "$SSH_DIR" \
    "$AUTOINSTALL_DIR"


# =========================
# VIRTUALBOX
# =========================

echo
echo "---------- Vérification de VirtualBox"

if ! command -v VBoxManage >/dev/null 2>&1; then
    echo "ERREUR : VBoxManage n'est pas installé."
    exit 1
fi

VBoxManage --version


# =========================
# ARCHITECTURE
# =========================

echo
echo "---------- Vérification architecture"

ARCH="$(uname -m)"

if [ "$ARCH" != "x86_64" ]; then
    echo "ERREUR : architecture non supportée : $ARCH"
    exit 1
fi

echo "Architecture : $ARCH"


# =========================
# CLÉ SSH
# =========================

echo
echo "---------- Clé SSH P3"

if ! command -v ssh-keygen >/dev/null 2>&1; then
    echo "ERREUR : ssh-keygen n'est pas disponible."
    exit 1
fi

if [ ! -f "$SSH_PRIVATE_KEY" ]; then

    echo "Création d'une clé SSH..."

    ssh-keygen \
        -t ed25519 \
        -N "" \
        -f "$SSH_PRIVATE_KEY" \
        >/dev/null
else
    echo "Clé SSH déjà présente."
fi


# =========================
# TEMPLATE AUTOINSTALL
# =========================

echo
echo "---------- Configuration Ubuntu autoinstall"

SSH_KEY_CONTENT="$(cat "$SSH_PUBLIC_KEY")"

cat > "$AUTOINSTALL_TEMPLATE" <<EOF
#cloud-config

autoinstall:
  version: 1

  apt:
    fallback: offline-install

  locale: @@VBOX_INSERT_LOCALE@@

  keyboard:
    layout: us

  shutdown: reboot

  storage:
    layout:
      name: direct

  swap:
    size: 0

  identity:
    hostname: '@@VBOX_INSERT_HOSTNAME_WITHOUT_DOMAIN@@'
    username: '@@VBOX_INSERT_USER_LOGIN@@'
    realname: '@@VBOX_INSERT_USER_FULL_NAME@@'
    password: '@@VBOX_INSERT_USER_PASSWORD_SHACRYPT512@@'

  ssh:
    install-server: true
    allow-pw: true
    authorized-keys:
      - '$SSH_KEY_CONTENT'

  user-data:
    timezone: @@VBOX_INSERT_TIME_ZONE_UX@@
    ntp:
      enabled: true

  late-commands:
    @@VBOX_COND_IS_ROOT_PASSWORD_SET@@
    - curtin in-target --target=/target -- sh -c 'printf "%s\n" '\''root:@@VBOX_INSERT_ROOT_PASSWORD_SHACRYPT512@@'\'' | chpasswd -e'
    @@VBOX_COND_END@@
    - cp /cdrom/vboxpostinstall.sh /target/root/vboxpostinstall.sh
    - chmod +x /target/root/vboxpostinstall.sh
    - curtin in-target --target=/target -- /bin/bash /root/vboxpostinstall.sh --direct
EOF


# =========================
# FCLEAN
# =========================

if [ "${1:-}" = "--fclean" ]; then

    echo
    echo "---------- Suppression complète de la P3"

    if VBoxManage list runningvms |
        grep -Fq "\"$VM_NAME\""
    then
        VBoxManage controlvm "$VM_NAME" poweroff || true
    fi

    if VBoxManage list vms |
        grep -Fq "\"$VM_NAME\""
    then
        VBoxManage unregistervm "$VM_NAME" --delete || true
    fi

    rm -rf "$VM_DIR"

    # Supprime l'ancienne empreinte SSH de la VM
    ssh-keygen -R "[127.0.0.1]:$SSH_HOST_PORT" >/dev/null 2>&1 || true

    echo
    echo "VM supprimée."
    echo "ISO partagée 42 inchangée."

    exit 0
fi


# =========================
# CLEAN
# =========================

if [ "${1:-}" = "--clean" ]; then

    echo
    echo "---------- Nettoyage du cluster P3"

    if ! VBoxManage list vms |
        grep -Fq "\"$VM_NAME\""
    then
        echo "Aucune VM P3."
        exit 0
    fi

    VM_STATE="$(
        VBoxManage showvminfo "$VM_NAME" \
            --machinereadable |
        grep '^VMState=' |
        cut -d'"' -f2
    )"

    if [ "$VM_STATE" != "running" ]; then

        echo "Démarrage de la VM..."

        VBoxManage startvm "$VM_NAME" \
            --type headless
    fi

    wait_for_ssh

    run_ssh \
        "k3d cluster delete p3 2>/dev/null || true"

    echo
    echo "Cluster P3 supprimé."

    exit 0
fi

# =========================
# ISO UBUNTU
# =========================

echo
echo "---------- Vérification ISO Ubuntu"

if [ ! -r "$ISO_PATH" ]; then
    echo "ERREUR : ISO Ubuntu introuvable ou inaccessible :"
    echo "$ISO_PATH"
    exit 1
fi

echo "ISO Ubuntu disponible :"
echo "$ISO_PATH"


# =========================
# VÉRIFICATION VM
# =========================

echo
echo "---------- Vérification de la VM"

if VBoxManage list vms |
    grep -Fq "\"$VM_NAME\""
then

    if VBoxManage showvminfo \
        "$VM_NAME" \
        >/dev/null 2>&1
    then

        echo "VM $VM_NAME trouvée."
        VM_ALREADY_EXISTS=true

    else

        echo "VM inaccessible."
        echo "La Goinfre a probablement été nettoyée."

        VBoxManage unregistervm \
            "$VM_NAME" \
            2>/dev/null || true
    fi
fi


# =========================
# CRÉATION VM
# =========================

if [ "$VM_ALREADY_EXISTS" = "false" ]; then

    echo
    echo "---------- Création de la VM"

    VBoxManage createvm \
        --name "$VM_NAME" \
        --ostype "Ubuntu_64" \
        --basefolder "$VM_DIR" \
        --register


    # =========================
    # CPU / RAM
    # =========================

    echo
    echo "---------- CPU / RAM"

    VBoxManage modifyvm "$VM_NAME" \
        --memory "$VM_MEMORY" \
        --cpus "$VM_CPUS" \
        --ioapic on \
        --boot1 dvd \
        --boot2 disk \
        --boot3 none \
        --boot4 none


    # =========================
    # RÉSEAU
    # =========================

    echo
    echo "---------- Réseau"

    VBoxManage modifyvm "$VM_NAME" \
        --nic1 nat


    echo
    echo "---------- Redirection SSH"

    VBoxManage modifyvm "$VM_NAME" \
        --natpf1 \
        "ssh,tcp,127.0.0.1,$SSH_HOST_PORT,,22"


    echo
    echo "---------- Redirection application"

    VBoxManage modifyvm "$VM_NAME" \
        --natpf1 \
        "app,tcp,127.0.0.1,$APP_HOST_PORT,,$APP_HOST_PORT"


    echo
    echo "---------- Redirection Argo CD"

    VBoxManage modifyvm "$VM_NAME" \
        --natpf1 \
        "argocd,tcp,127.0.0.1,$ARGOCD_HOST_PORT,,$ARGOCD_HOST_PORT"


    # =========================
    # DISQUE
    # =========================

    echo
    echo "---------- Disque"

    VM_FOLDER="$(
        VBoxManage showvminfo "$VM_NAME" \
            --machinereadable |
        grep '^CfgFile=' |
        cut -d'"' -f2 |
        xargs dirname
    )"

    DISK_PATH="$VM_FOLDER/$VM_NAME.vdi"

    VBoxManage createmedium disk \
        --filename "$DISK_PATH" \
        --size "$VM_DISK_SIZE" \
        --format VDI


    echo
    echo "---------- Contrôleur SATA"

    VBoxManage storagectl "$VM_NAME" \
        --name "SATA Controller" \
        --add sata \
        --controller IntelAHCI


    VBoxManage storageattach "$VM_NAME" \
        --storagectl "SATA Controller" \
        --port 0 \
        --device 0 \
        --type hdd \
        --medium "$DISK_PATH"


    # =========================
    # INSTALLATION UBUNTU
    # =========================

    echo
    echo "---------- Installation Ubuntu"

    VBoxManage unattended install "$VM_NAME" \
        --iso="$ISO_PATH" \
        --user="$VM_USER" \
        --full-user-name="IoT User" \
        --user-password="$VM_PASSWORD" \
        --admin-password="$VM_PASSWORD" \
        --hostname="$VM_HOSTNAME.local" \
        --time-zone="Europe/Paris" \
        --no-install-additions \
        --script-template="$AUTOINSTALL_TEMPLATE" \
        --start-vm=headless

    echo
    echo "Installation Ubuntu lancée."

else

    # =========================
    # VM EXISTANTE
    # =========================

    VM_STATE="$(
        VBoxManage showvminfo "$VM_NAME" \
            --machinereadable |
        grep '^VMState=' |
        cut -d'"' -f2
    )"

    if [ "$VM_STATE" != "running" ]; then

        echo
        echo "---------- Démarrage de la VM"

        VBoxManage startvm "$VM_NAME" \
            --type headless

    else
        echo "La VM est déjà démarrée."
    fi
fi


# =========================
# ATTENTE SSH
# =========================

wait_for_ssh


# =========================
# COPIE DU P3
# =========================

echo
echo "---------- Copie de la P3 dans Ubuntu"

run_ssh \
    "rm -rf ~/p3 && mkdir -p ~/p3"

scp \
    -i "$SSH_PRIVATE_KEY" \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    -P "$SSH_HOST_PORT" \
    -r \
    "$PROJECT_DIR/scripts" \
    "$PROJECT_DIR/confs" \
    "$VM_USER@127.0.0.1:~/p3/"


# =========================
# SETUP ENV
# =========================

echo
echo "---------- Installation de l'environnement"

ssh \
    -i "$SSH_PRIVATE_KEY" \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    -p "$SSH_HOST_PORT" \
    "$VM_USER@127.0.0.1" \
    "cd ~/p3 && \
     echo '$VM_PASSWORD' | sudo -S -p '' \
     ./scripts/setup-env.sh '$VM_USER'"


# =========================
# SETUP P3
# =========================

echo
echo "---------- Installation de la P3"

run_ssh \
    "cd ~/p3 && chmod +x scripts/*.sh && ./scripts/setup.sh"


# =========================
# FIN
# =========================

echo
echo "======================================"
echo "===          P3 TERMINÉE            ==="
echo "======================================"

echo
echo "Connexion manuelle à la VM :"
echo
echo "  ssh -p $SSH_HOST_PORT $VM_USER@127.0.0.1"
echo
echo "Mot de passe : $VM_PASSWORD"

echo
echo "Application :"
echo "  http://localhost:$APP_HOST_PORT"

echo
echo "Argo CD :"
echo "  https://localhost:$ARGOCD_HOST_PORT"

echo
echo "======================================"