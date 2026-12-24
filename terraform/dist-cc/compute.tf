### CSail OpenStack

resource "openstack_compute_instance_v2" "csail_nodes" {
  for_each = var.nodes

  name            = each.key
  image_id        = openstack_images_image_v2.talos.id
  user_data       = data.talos_machine_configuration.node[each.key].machine_configuration
  config_drive    = true
  flavor_name     = each.value.flavor
  security_groups = [openstack_networking_secgroup_v2.talos.name]

  # These are creation-time inputs. Talos manages existing nodes in place;
  # changing the OS version or machine config must not recreate their VMs.
  lifecycle {
    ignore_changes = [image_id, user_data, block_device[0].uuid]
  }

  # Attach etcd storage before the first boot, when Talos chooses its disk layout.
  dynamic "block_device" {
    for_each = each.value.role == "controlplane" ? [
      {
        uuid                  = openstack_images_image_v2.talos.id
        source_type           = "image"
        destination_type      = "local"
        boot_index            = 0
        delete_on_termination = true
      },
      {
        uuid                  = openstack_blockstorage_volume_v3.etcd[each.key].id
        source_type           = "volume"
        destination_type      = "volume"
        boot_index            = -1
        delete_on_termination = false
      },
    ] : []

    content {
      uuid                  = block_device.value.uuid
      source_type           = block_device.value.source_type
      destination_type      = block_device.value.destination_type
      boot_index            = block_device.value.boot_index
      delete_on_termination = block_device.value.delete_on_termination
    }
  }

  network {
    uuid = data.openstack_networking_network_v2.csail_inet.id
  }

  metadata = {
    "csail" = "true"
  }
}
