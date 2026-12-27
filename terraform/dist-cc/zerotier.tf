resource "zerotier_network" "zt_homelab" {
  name = "CCloud"

  assign_ipv6 {
    rfc4193 = false
  }

  assignment_pool {
    start = "10.242.0.5"
    end   = "10.242.0.20"
  }

  dns {
    domain  = "int.distcc.${var.secret_domain}"
    servers = ["10.242.0.200"] # Cilium VIP of network/internal-dns
  }

  route {
    # The Cilium LoadBalancer pool (10.242.0.200-10.242.0.250) is on this link.
    target = "10.242.0.0/24"
  }
}

resource "zerotier_identity" "zerotier_node_identity" {
  for_each = var.nodes
}

resource "zerotier_member" "zerotier_node_network_membership" {
  for_each       = var.nodes
  name           = each.key
  network_id     = zerotier_network.zt_homelab.id
  member_id      = zerotier_identity.zerotier_node_identity[each.key].id
  authorized     = true
  ip_assignments = [local.zerotier_node_ips[each.key]]

  # ZeroTier sends ARP for unassigned service VIPs to bridge members.
  allow_ethernet_bridging = true
}
