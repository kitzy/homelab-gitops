# Debian 13 cloud image, pinned to a dated build. It only seeds new VMs; running
# ones update themselves, so there is no need to keep this current.
resource "proxmox_download_file" "debian_13" {
  node_name    = "pve1"
  datastore_id = "local"
  content_type = "import"

  url                = "https://cloud.debian.org/images/cloud/trixie/20261217-2695/debian-13-genericcloud-amd64-20261217-2695.qcow2"
  checksum           = "95353a3ba8480eb3560ccbb6cff82738d9d0fb066cc30fff9ce8d6978468f8cb82d5b935b8f150d3f481f33dba62be6b2236e7a79111e33569762269867a2e42"
  checksum_algorithm = "sha512"
}
