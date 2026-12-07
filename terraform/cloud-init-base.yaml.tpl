#cloud-config
# Minimal cloud-init for nixos-anywhere
# Just sets up SSH access - nixos-anywhere handles the rest

users:
  - name: root
    ssh_authorized_keys:
%{ for key in ssh_pub_keys ~}
      - "${key}"
%{ endfor ~}

# Ensure SSH is running and accessible
runcmd:
  - systemctl enable ssh || systemctl enable sshd || true
  - systemctl start ssh || systemctl start sshd || true
