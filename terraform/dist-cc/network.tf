data "openstack_networking_network_v2" "csail_inet" {
  name = "inet"
}

resource "openstack_networking_secgroup_v2" "talos" {
  name        = "talos"
  description = "Intra-cluster ingress for Talos nodes"
}

# Management clients reach the Talos and Kubernetes APIs over ZeroTier.
resource "openstack_networking_secgroup_rule_v2" "cluster_internal" {
  direction         = "ingress"
  ethertype         = "IPv4"
  remote_group_id   = openstack_networking_secgroup_v2.talos.id
  security_group_id = openstack_networking_secgroup_v2.talos.id
}
