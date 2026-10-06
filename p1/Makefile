VAGRANT_HOME := /goinfre/$(USER)/vagrant/.vagrant.d
VBOX_USER_HOME := /goinfre/$(USER)/virtualbox-config
VBOX_DIR := /goinfre/$(USER)/VirtualBox VMs

export VAGRANT_HOME
export VBOX_USER_HOME

all: prepare
	@echo
	@echo "======================================"
	@echo "===        LANCEMENT VAGRANT        ==="
	@echo "======================================"
	@vagrant up

prepare:
	@echo "======================================"
	@echo "===     PRÉPARATION ENVIRONNEMENT   ==="
	@echo "======================================"

	@mkdir -p "$(VAGRANT_HOME)"
	@mkdir -p "$(VBOX_USER_HOME)"
	@mkdir -p "$(VBOX_DIR)"

	@VBoxManage setproperty machinefolder "$(VBOX_DIR)"

	@echo
	@echo "Vagrant Home    : $(VAGRANT_HOME)"
	@echo "VirtualBox Home : $(VBOX_USER_HOME)"
	@echo "VirtualBox VMs  : $(VBOX_DIR)"

	@echo
	@echo "---------- Vérification de l'état Vagrant"

	@if [ -d ".vagrant/machines" ]; then \
		for idfile in .vagrant/machines/*/virtualbox/id; do \
			[ -f "$$idfile" ] || continue; \
			id=$$(cat "$$idfile"); \
			machine_dir=$$(dirname "$$(dirname "$$idfile")"); \
			if ! VBoxManage showvminfo "$$id" --machinereadable >/dev/null 2>&1; then \
				echo "Ancienne référence invalide détectée : $$id"; \
				rm -rf "$$machine_dir"; \
			fi; \
		done; \
	fi

	@echo "Environnement prêt."

clean: prepare
	@echo
	@echo "---------- Arrêt des VM"
	@vagrant halt || true

fclean: prepare
	@echo
	@echo "---------- Suppression des VM"
	@vagrant destroy -f || true
	@rm -rf .vagrant
	@rm -f k3s_token

re: fclean all

.PHONY: all prepare clean fclean re