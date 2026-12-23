resource "yandex_mdb_postgresql_cluster" "db" {
  count              = local.instances
  name               = "${var.prefix}-postgres"
  environment        = "PRODUCTION"
  network_id         = yandex_vpc_network.main.id
  security_group_ids = [yandex_vpc_security_group.this["postgres"].id]

  config {
    version = "16"
    resources {
      resource_preset_id = "c3-c2-m4"
      disk_type_id       = "network-ssd"
      disk_size          = 16
    }
  }

  host {
    zone             = local.subnets["db-a"].zone
    subnet_id        = yandex_vpc_subnet.this["db-a"].id
    assign_public_ip = false
  }
}

resource "yandex_mdb_postgresql_user" "app" {
  count               = local.instances
  cluster_id          = yandex_mdb_postgresql_cluster.db[0].id
  name                = "taskflow"
  password_wo         = var.db_password
  password_wo_version = 1
}

resource "yandex_mdb_postgresql_database" "app" {
  count      = local.instances
  cluster_id = yandex_mdb_postgresql_cluster.db[0].id
  name       = "taskflow"
  owner      = yandex_mdb_postgresql_user.app[0].name
}
