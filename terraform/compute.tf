data "yandex_compute_image" "ubuntu" {
  count     = local.instances
  family    = "ubuntu-2404-lts"
  folder_id = "standard-images"
}

resource "yandex_compute_instance_group" "app" {
  count              = local.instances
  name               = "${var.prefix}-backend"
  folder_id          = var.folder_id
  service_account_id = yandex_iam_service_account.this["ig"].id

  instance_template {
    name               = "${var.prefix}-vm-{instance.index}"
    platform_id        = "standard-v3"
    service_account_id = yandex_iam_service_account.this["backend"].id
    resources {
      cores         = 2
      core_fraction = 20
      memory        = 2
    }
    boot_disk {
      mode = "READ_WRITE"
      initialize_params {
        image_id = data.yandex_compute_image.ubuntu[0].id
        size     = 20
        type     = "network-hdd"
      }
    }
    network_interface {
      network_id         = yandex_vpc_network.main.id
      subnet_ids         = [for z in local.zones : yandex_vpc_subnet.this["app-${z}"].id]
      security_group_ids = [yandex_vpc_security_group.this["backend"].id]
      nat                = false
    }
    metadata = {
      user-data = templatefile("${path.module}/templates/cloud-init.yaml.tftpl", {
        launcher = filebase64("${path.module}/templates/launch.py")
        sampler  = filebase64("${path.module}/../monitoring/probe.py")
        config = base64encode(jsonencode({
          folder     = var.folder_id
          deployment = var.prefix
          image      = "${local.repo}@${var.image_digest}"
          host       = one(yandex_mdb_postgresql_cluster.db[0].host).fqdn
          database   = yandex_lockbox_secret.database.id
          api        = yandex_lockbox_secret.credentials["reader"].id
          worker     = yandex_lockbox_secret.credentials["publisher"].id
          bucket     = yandex_storage_bucket.this["history"].bucket
          static_url = "https://storage.yandexcloud.net/${yandex_storage_bucket.this["static"].bucket}"
          queue      = yandex_message_queue.events[0].id
          queue_name = yandex_message_queue.events[0].name
        }))
      })
    }
  }

  scale_policy {
    fixed_scale {
      size = 2
    }
  }

  allocation_policy {
    zones = [for z in local.zones : local.subnets["app-${z}"].zone]
  }

  deploy_policy {
    max_unavailable = 0
    max_expansion   = 1
    max_creating    = 2
    max_deleting    = 1
  }

  application_load_balancer {
    target_group_name = "${var.prefix}-targets"
  }

  depends_on = [
    yandex_vpc_security_group_rule.this,
    yandex_resourcemanager_folder_iam_member.observe,
    yandex_iam_service_account_iam_member.attach_backend,
    yandex_resourcemanager_folder_iam_member.this,
    yandex_cloudregistry_registry_iam_member.pull,
    yandex_lockbox_secret_iam_member.read,
    yandex_iam_service_account_static_access_key.credentials,
    yandex_mdb_postgresql_database.app,
    yandex_storage_object.asset,
    yandex_function_trigger.events
  ]
}

output "instance_group_id" {
  value = one(yandex_compute_instance_group.app[*].id)
}
