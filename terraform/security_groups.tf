# Rules are separate resources to avoid a dependency cycle between the groups.
resource "yandex_vpc_security_group" "this" {
  for_each   = toset(["alb", "backend", "postgres"])
  name       = "${var.prefix}-sg-${each.key}"
  network_id = yandex_vpc_network.main.id
}

locals {
  rules = {
    public_http = { group = "alb", direction = "ingress", port = 80, cidrs = ["0.0.0.0/0"] }
    alb_probes  = { group = "alb", direction = "ingress", port = 30080, target = "loadbalancer_healthchecks" }
    alb_to_app  = { group = "alb", direction = "egress", port = 8080, peer = "backend" }
    from_alb    = { group = "backend", direction = "ingress", port = 8080, peer = "alb" }
    app_to_db   = { group = "backend", direction = "egress", port = 6432, peer = "postgres" }
    from_app    = { group = "postgres", direction = "ingress", port = 6432, peer = "backend" }
    metadata    = { group = "backend", direction = "egress", port = 80, cidrs = ["169.254.169.254/32"] }
    dns_udp     = { group = "backend", direction = "egress", port = 53, protocol = "UDP", cidrs = local.resolvers }
    dns_tcp     = { group = "backend", direction = "egress", port = 53, cidrs = local.resolvers }
    https       = { group = "backend", direction = "egress", port = 443, cidrs = ["0.0.0.0/0"] }
    ntp         = { group = "backend", direction = "egress", port = 123, protocol = "UDP", cidrs = ["0.0.0.0/0"] }
  }
}

resource "yandex_vpc_security_group_rule" "this" {
  for_each               = local.rules
  security_group_binding = yandex_vpc_security_group.this[each.value.group].id
  direction              = each.value.direction
  description            = each.key
  protocol               = try(each.value.protocol, "TCP")
  port                   = each.value.port
  v4_cidr_blocks         = try(each.value.cidrs, null)
  predefined_target      = try(each.value.target, null)
  security_group_id      = try(yandex_vpc_security_group.this[each.value.peer].id, null)
}
