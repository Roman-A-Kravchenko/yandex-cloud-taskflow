resource "yandex_iam_service_account" "this" {
  for_each = toset(["ig", "backend", "reader", "publisher", "trigger", "function"])
  name     = "${var.prefix}-${each.key}-sa"
}

locals {
  folder_roles = {
    compute = { account = "ig", role = "compute.editor" }
    alb     = { account = "ig", role = "alb.editor" }
    send    = { account = "publisher", role = "ymq.writer" }
    receive = { account = "trigger", role = "ymq.reader" }
  }
}

resource "yandex_resourcemanager_folder_iam_member" "this" {
  for_each  = local.folder_roles
  folder_id = var.folder_id
  role      = each.value.role
  member    = "serviceAccount:${yandex_iam_service_account.this[each.value.account].id}"
}

resource "yandex_iam_service_account_iam_member" "attach_backend" {
  service_account_id = yandex_iam_service_account.this["backend"].id
  role               = "iam.serviceAccounts.user"
  member             = "serviceAccount:${yandex_iam_service_account.this["ig"].id}"
}
