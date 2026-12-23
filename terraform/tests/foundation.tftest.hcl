mock_provider "yandex" {}

variables {
  cloud_id     = "aaaaaaaaaaaaaaaaaaaa"
  folder_id    = "bbbbbbbbbbbbbbbbbbbb"
  image_digest = "bootstrap"
  db_password  = "only-used-by-the-mock"
}

run "topology" {
  command = apply

  assert {
    condition     = length(yandex_compute_instance_group.app) == 0 && length(yandex_mdb_postgresql_cluster.db) == 0 && length(yandex_storage_object.asset) == 3
    error_message = "Bootstrap should prepare artifacts but never start compute or database resources."
  }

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

run "release" {
  command = apply

  variables {
    image_digest = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  }

  assert {
    condition = (
      one(one(yandex_compute_instance_group.app[0].scale_policy).fixed_scale).size == 2 &&
      length(one(yandex_compute_instance_group.app[0].allocation_policy).zones) == 2 &&
      !one(one(yandex_compute_instance_group.app[0].instance_template).network_interface).nat &&
      !one(yandex_mdb_postgresql_cluster.db[0].host).assign_public_ip &&
      length(one(yandex_alb_load_balancer.public[0].allocation_policy).location) == 2
    )
    error_message = "Check VM count, public IP settings and ALB zones."
  }
  assert {
    condition = (
      one(yandex_storage_bucket.this["static"].anonymous_access_flags).read &&
      !one(yandex_storage_bucket.this["history"].anonymous_access_flags).read &&
      one(yandex_function_trigger.events[0].message_queue).queue_id == yandex_message_queue.events[0].arn &&
      one(yandex_function_trigger.events[0].function).id == yandex_function.writer[0].id &&
      !strcontains(one(yandex_compute_instance_group.app[0].instance_template).metadata["user-data"], "only-used-by-the-mock")
    )
    error_message = "Check queue wiring, secret handling and bucket visibility."
  }
  assert {
    condition = (
      length(yandex_monitoring_dashboard.main[0].widgets) == 16 &&
      length(output.monium_alerts) == 7 &&
      strcontains(output.monium_alerts.errors.query, "__application-load-balancer__") &&
      strcontains(output.monium_alerts.up.query, "service=\"custom\"") &&
      strcontains(output.monium_alerts.function.query, yandex_function.writer[0].id) &&
      one(yandex_function_trigger.minute[0].timer).cron_expression == "* * * * ? *" &&
      length(yandex_alb_virtual_host.site[0].route) == 2
    )
    error_message = "Verify dashboard, alert selectors, timer and default route isolation."
  }
}

run "alert_drill" {
  command = apply
  variables {
    image_digest      = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    enable_alert_test = true
  }
  assert {
    condition = (
      length(yandex_alb_virtual_host.site[0].route) == 3 &&
      one(one(yandex_alb_virtual_host.site[0].route[0].http_route).direct_response_action).status == 503
    )
    error_message = "The isolated 503 route must precede the normal routes during the drill."
  }
}
