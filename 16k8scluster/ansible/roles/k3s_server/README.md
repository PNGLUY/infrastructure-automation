# k3s_server
## Purpose
Install a K3s Control Plane node.
---
## Workflow
precheck
↓
prepare
↓
install
↓
configure
↓
verify
---
## Variables
Cluster variables are managed from:
group_vars/
Role internal constants:
vars/main.yml
Role default values:
defaults/main.yml
---
## Playbook
```yaml
roles:
- common
- k3s_server