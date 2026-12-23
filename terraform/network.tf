locals {
  subnets = {
    alb-a = { zone = "ru-central1-a", cidr = "10.10.1.0/24", nat = false }
    alb-b = { zone = "ru-central1-b", cidr = "10.10.2.0/24", nat = false }
    app-a = { zone = "ru-central1-a", cidr = "10.10.11.0/24", nat = true }
    app-b = { zone = "ru-central1-b", cidr = "10.10.12.0/24", nat = true }
    db-a  = { zone = "ru-central1-a", cidr = "10.10.21.0/24", nat = false }
  }
  resolvers = [for s in local.subnets : "${cidrhost(s.cidr, 2)}/32" if s.nat]
}

resource "yandex_vpc_network" "main" {
  name = "${var.prefix}-network"
}

resource "yandex_vpc_gateway" "nat" {
  name = "${var.prefix}-nat"
  shared_egress_gateway {}
}

resource "yandex_vpc_route_table" "app" {
  name       = "${var.prefix}-app-egress"
  network_id = yandex_vpc_network.main.id

  static_route {
    destination_prefix = "0.0.0.0/0"
    gateway_id         = yandex_vpc_gateway.nat.id
  }
}

resource "yandex_vpc_subnet" "this" {
  for_each       = local.subnets
  name           = "${var.prefix}-${each.key}"
  zone           = each.value.zone
  network_id     = yandex_vpc_network.main.id
  v4_cidr_blocks = [each.value.cidr]
  route_table_id = each.value.nat ? yandex_vpc_route_table.app.id : null
}
