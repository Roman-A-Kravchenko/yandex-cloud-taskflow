mock_provider "yandex" {}

variables {
  cloud_id  = "aaaaaaaaaaaaaaaaaaaa"
  folder_id = "bbbbbbbbbbbbbbbbbbbb"
}

run "topology" {
  command = apply

  assert {
    condition = (
      length(yandex_vpc_subnet.this) == 5 &&
      yandex_vpc_subnet.this["app-a"].zone != yandex_vpc_subnet.this["app-b"].zone &&
      length(distinct([for s in local.subnets : s.cidr])) == 5 &&
      alltrue([for k, s in yandex_vpc_subnet.this :
        startswith(k, "app-") ? s.route_table_id == yandex_vpc_route_table.app.id : s.route_table_id != yandex_vpc_route_table.app.id
      ])
    )
    error_message = "Two application zones and a NAT route exclusive to those subnets are required."
  }

  assert {
    condition = (
      toset([for k, r in yandex_vpc_security_group_rule.this : k if r.direction == "ingress"]) == toset(["public_http", "alb_probes", "from_alb", "from_app"]) &&
      yandex_vpc_security_group_rule.this["alb_probes"].predefined_target == "loadbalancer_healthchecks" &&
      yandex_vpc_security_group_rule.this["alb_probes"].port == 30080 &&
      yandex_vpc_security_group_rule.this["from_alb"].security_group_id == yandex_vpc_security_group.this["alb"].id &&
      yandex_vpc_security_group_rule.this["from_alb"].port == 8080 &&
      yandex_vpc_security_group_rule.this["from_app"].security_group_id == yandex_vpc_security_group.this["backend"].id &&
      yandex_vpc_security_group_rule.this["from_app"].port == 6432 &&
      alltrue([for r in yandex_vpc_security_group_rule.this : r.port != 22])
    )
    error_message = "Only the ALB may accept public HTTP. Check probe, backend and PostgreSQL rules."
  }

  assert {
    condition = (
      length(yandex_iam_service_account_static_access_key.credentials) == 3 &&
      length(yandex_lockbox_secret_iam_member.read) == 4 &&
      alltrue([for k, r in yandex_lockbox_secret_iam_member.read :
        r.role == "lockbox.payloadViewer" &&
        r.member == format("serviceAccount:%s", yandex_iam_service_account.this[k == "function" ? "function" : "backend"].id)
      ]) &&
      alltrue([for r in yandex_resourcemanager_folder_iam_member.this : !contains(["admin", "editor", "lockbox.payloadViewer"], r.role)])
    )
    error_message = "Keep secret reads scoped to specific secrets and avoid general editor/admin grants."
  }
}

run "invalid_name" {
  command = plan
  variables {
    prefix = "Bad_Name"
  }
  expect_failures = [var.prefix]
}
