# docker-02: a second Docker Compose VM, for the apps that hold private data or
# control other machines. Kept apart from docker-01, which is open to the internet.
# It patches and reboots itself (unattended-upgrades, 04:00).
resource "proxmox_virtual_environment_vm" "docker_02" {
  name        = "docker-02"
  description = "Docker Compose host. Managed in git: kitzy/homelab-gitops, proxmox/terraform."
  tags        = ["debian", "docker", "tofu"]
  node_name   = "pve1"
  vm_id       = 114 # matches the last octet of its address, 10.113.20.14

  on_boot = true

  # Changes that need a restart wait for the next one, not a merge.
  reboot_after_update = false

  scsi_hardware = "virtio-scsi-single"
  boot_order    = ["scsi0"]

  cpu {
    cores = 6
    type  = "host"
  }

  memory {
    dedicated = 16384
  }

  disk {
    interface    = "scsi0"
    datastore_id = "local-zfs"
    import_from  = proxmox_download_file.debian_13.id
    size         = 200
    discard      = "on"
    iothread     = true
    ssd          = true
  }

  network_device {
    bridge = "vmbr0" # untagged = Servers, VLAN 20
  }

  # Installed by cloud-init on first boot. Also gives backups a consistent
  # filesystem.
  agent {
    enabled = true
    trim    = true
  }

  operating_system {
    type = "l26"
  }

  serial_device {}

  initialization {
    datastore_id = "local-zfs"

    # Installed on pve1 by proxmox/host/apply.sh.
    user_data_file_id = "local:snippets/docker-02-user-data.yaml"

    dns {
      servers = ["1.1.1.1", "9.9.9.9"]
    }

    ip_config {
      ipv4 {
        address = "10.113.20.14/24"
        gateway = "10.113.20.1"
      }
    }
  }

  lifecycle {
    # Holds the app data: rebuilding it must be a deliberate act.
    prevent_destroy = true

    ignore_changes = [
      # Only read when the VM is created.
      disk[0].import_from,
      initialization[0].user_data_file_id,
    ]
  }
}
