#/bin/sh

#ansible -i inventory.ini  multi --list-hosts
ansible-playbook -i inventory.local.ini playbook-uninstall-nginx.yml
