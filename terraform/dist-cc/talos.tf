resource "talos_machine_secrets" "cluster" {
  talos_version = var.talos_version

  # The version is a creation-time secrets format, not an OS upgrade target.
  lifecycle {
    ignore_changes = [talos_version]
  }
}

data "talos_machine_configuration" "node" {
  for_each = var.nodes

  cluster_name       = var.cluster_name
  machine_type       = each.value.role
  cluster_endpoint   = local.cluster_endpoint
  machine_secrets    = talos_machine_secrets.cluster.machine_secrets
  talos_version      = var.talos_version
  kubernetes_version = var.kubernetes_version

  config_patches = concat([
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "UnattendedInstallConfig"
      installer = {
        image = data.talos_image_factory_urls.talos.urls.installer
      }
      provisioning = {
        diskSelector = {
          match = "disk.dev_path == ${jsonencode(var.talos_install_disk)}"
        }
      }
    }),
    # The 1.14 generator supplies DiscoveryServiceConfig and its identity.
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeSpanConfig"
      enabled    = true
    }),
    # Keep storage scheduling scoped to each node's configured topology.
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeNodeConfig"
      labels = {
        "topology.kubernetes.io/region" = each.value.region
        "topology.kubernetes.io/zone"   = each.value.zone
      }
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "ExtensionServiceConfig"
      name       = "zerotier"
      environment = [
        "ZEROTIER_NETWORK=${zerotier_network.zt_homelab.id}",
        "ZEROTIER_IDENTITY_SECRET=${zerotier_identity.zerotier_node_identity[each.key].private_key}",
      ]
    })
    ], each.value.role == "controlplane" ? concat([
      yamlencode({
        apiVersion = "v1alpha1"
        kind       = "KubeFlannelCNIConfig"
        "$patch"   = "delete"
      }),
      yamlencode({
        apiVersion = "v1alpha1"
        kind       = "KubeProxyConfig"
        enabled    = false
      }),
      yamlencode({
        apiVersion = "v1alpha1"
        kind       = "KubeInlineManifestConfig"
        name       = "cilium"
        manifest   = data.helm_template.cilium.manifest
      }),
      yamlencode({
        apiVersion = "v1alpha1"
        kind       = "VolumeConfig"
        name       = "ETCD"
        provisioning = {
          diskSelector = {
            # Nova supplies the volume ID as the serial. Virtio-blk keeps its first 20 characters.
            match = "disk.serial.startsWith(${jsonencode(substr(openstack_blockstorage_volume_v3.etcd[each.key].id, 0, 20))})"
          }
          minSize = "2GiB"
        }
      }),
      # Expose authenticated HTTPS metrics to the Datadog node Agent.
      yamlencode({
        apiVersion = "v1alpha1"
        kind       = "KubeControllerManagerConfig"
        extraArgs = {
          bind-address = "0.0.0.0"
        }
      }),
      yamlencode({
        apiVersion = "v1alpha1"
        kind       = "KubeSchedulerConfig"
        extraArgs = {
          bind-address = "0.0.0.0"
        }
      })
  ], local.flux_bootstrap_patches) : [])
}

data "talos_client_configuration" "cluster" {
  cluster_name         = var.cluster_name
  client_configuration = talos_machine_secrets.cluster.client_configuration
  endpoints            = local.talos_controlplane_ips
  nodes                = values(local.zerotier_node_ips)
}

resource "talos_machine" "node" {
  for_each = var.nodes

  depends_on = [
    openstack_compute_instance_v2.csail_nodes,
    zerotier_member.zerotier_node_network_membership,
  ]

  node                            = local.zerotier_node_ips[each.key]
  endpoint                        = local.talos_bootstrap_ip
  client_configuration            = talos_machine_secrets.cluster.client_configuration
  machine_configuration           = data.talos_machine_configuration.node[each.key].machine_configuration
  image                           = data.talos_image_factory_urls.talos.urls.installer
  drain_on_upgrade                = false
  ignore_kubernetes_upgrade_drift = true
}

resource "talos_cluster" "cluster" {
  depends_on = [
    talos_machine.node,
  ]

  node                 = local.talos_bootstrap_ip
  endpoint             = local.talos_bootstrap_ip
  control_plane_nodes  = local.talos_controlplane_ips
  client_configuration = talos_machine_secrets.cluster.client_configuration
  kubernetes_version   = var.kubernetes_version
}

data "talos_cluster_health" "cluster" {
  depends_on = [
    talos_cluster.cluster,
  ]

  endpoints = [
    for name in local.controlplane_nodes : one(zerotier_member.zerotier_node_network_membership[name].ip_assignments)
  ]
  control_plane_nodes = [
    for name in local.controlplane_nodes : one(zerotier_member.zerotier_node_network_membership[name].ip_assignments)
  ]
  worker_nodes = [
    for name in local.worker_nodes : one(zerotier_member.zerotier_node_network_membership[name].ip_assignments)
  ]
  client_configuration = talos_machine_secrets.cluster.client_configuration
}

resource "talos_cluster_kubeconfig" "cluster" {
  depends_on = [
    data.talos_cluster_health.cluster,
  ]

  node                 = local.talos_bootstrap_ip
  endpoint             = local.talos_bootstrap_ip
  client_configuration = talos_machine_secrets.cluster.client_configuration
}
