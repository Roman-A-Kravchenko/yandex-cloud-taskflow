locals {
  probe_zip = "${path.module}/../probe.zip"
  alb_ip    = local.enabled ? yandex_alb_load_balancer.public[0].listener[0].endpoint[0].address[0].external_ipv4_address[0].address : null
}

resource "yandex_iam_service_account" "probe" {
  count = local.instances
  name  = "${var.prefix}-probe-sa"
}

resource "yandex_resourcemanager_folder_iam_member" "observe" {
  for_each = local.enabled ? toset(["alb", "probe", "vm"]) : toset([])

  folder_id = var.folder_id
  role      = each.key == "alb" ? "alb.viewer" : "monium.metrics.writer"
  member    = "serviceAccount:${each.key == "vm" ? yandex_iam_service_account.this["backend"].id : yandex_iam_service_account.probe[0].id}"
}

resource "yandex_function" "probe" {
  count              = local.instances
  name               = "${var.prefix}-probe"
  runtime            = "python312"
  entrypoint         = "probe.handler"
  memory             = 128
  execution_timeout  = "25"
  service_account_id = yandex_iam_service_account.probe[0].id
  user_hash          = filesha256(local.probe_zip)
  environment = {
    FOLDER_ID  = var.folder_id
    DEPLOYMENT = var.prefix
    HEALTH_URL = "http://${local.alb_ip}/health"
    ALB_ID     = yandex_alb_load_balancer.public[0].id
    BACKEND_ID = yandex_alb_backend_group.api[0].id
    TARGET_ID  = one(yandex_compute_instance_group.app[0].application_load_balancer).target_group_id
  }
  content {
    zip_filename = local.probe_zip
  }
  depends_on = [yandex_resourcemanager_folder_iam_member.observe]
}

resource "yandex_function_iam_member" "probe" {
  count       = local.instances
  function_id = yandex_function.probe[0].id
  role        = "functions.functionInvoker"
  member      = "serviceAccount:${yandex_iam_service_account.this["trigger"].id}"
}

resource "yandex_function_trigger" "minute" {
  count = local.instances
  name  = "${var.prefix}-minute"

  timer {
    cron_expression = "* * * * ? *"
  }

  function {
    id                 = yandex_function.probe[0].id
    service_account_id = yandex_iam_service_account.this["trigger"].id
  }
  depends_on = [yandex_function_iam_member.probe]
}
