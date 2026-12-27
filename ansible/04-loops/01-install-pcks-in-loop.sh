#/bin/sh

#ansible -i inventory.ini  multi --list-hosts
ansible-playbook -i inventory.local.ini  pkgs-to-install.yaml
