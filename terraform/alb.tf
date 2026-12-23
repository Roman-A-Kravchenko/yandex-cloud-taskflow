resource "yandex_alb_backend_group" "api" {
  count = local.instances
  name  = "${var.prefix}-backends"

  http_backend {
    name             = "flask"
    port             = 8080
    weight           = 1
    target_group_ids = [one(yandex_compute_instance_group.app[0].application_load_balancer).target_group_id]

    load_balancing_config {
      panic_threshold = 0
    }
    healthcheck {
      interval            = "5s"
      timeout             = "4s"
      healthy_threshold   = 2
      unhealthy_threshold = 3
      http_healthcheck {
        path = "/health"
      }
    }
  }
}

resource "yandex_alb_http_router" "router" {
  count = local.instances
  name  = "${var.prefix}-router"
}

resource "yandex_alb_virtual_host" "site" {
  count          = local.instances
  name           = "${var.prefix}-site"
  http_router_id = yandex_alb_http_router.router[0].id

  dynamic "route" {
    for_each = [{ name = "api", prefix = "/api/" }, { name = "web", prefix = "/" }]
    content {
      name = route.value.name
      http_route {
        http_match {
          path {
            prefix = route.value.prefix
          }
        }
        http_route_action {
          backend_group_id = yandex_alb_backend_group.api[0].id
          timeout          = "20s"
        }
      }
    }
  }
}

resource "yandex_alb_load_balancer" "public" {
  count              = local.instances
  name               = "${var.prefix}-alb"
  network_id         = yandex_vpc_network.main.id
  security_group_ids = [yandex_vpc_security_group.this["alb"].id]

  allocation_policy {
    dynamic "location" {
      for_each = toset(local.zones)
      content {
        zone_id   = local.subnets["alb-${location.key}"].zone
        subnet_id = yandex_vpc_subnet.this["alb-${location.key}"].id
      }
    }
  }

  listener {
    name = "http"
    endpoint {
      ports = [80]
      address {
        external_ipv4_address {}
      }
    }
    http {
      handler {
        http_router_id = yandex_alb_http_router.router[0].id
      }
    }
  }

  depends_on = [yandex_alb_virtual_host.site]
}

output "application_url" {
  value = local.enabled ? "http://${yandex_alb_load_balancer.public[0].listener[0].endpoint[0].address[0].external_ipv4_address[0].address}" : null
}

output "alb_id" {
  value = one(yandex_alb_load_balancer.public[*].id)
}
