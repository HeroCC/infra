resource "openstack_blockstorage_volume_v3" "etcd" {
  for_each = toset(local.controlplane_nodes)

  name        = "${each.key}-etcd"
  size        = 8
  volume_type = "production"

  lifecycle {
    prevent_destroy = true
  }
}
