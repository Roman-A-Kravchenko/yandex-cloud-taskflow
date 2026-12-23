resource "yandex_lockbox_secret" "database" {
  name = "${var.prefix}-postgres"

  password_payload_specification {
    password_key        = "password"
    length              = 36
    include_punctuation = false
  }
}

resource "yandex_lockbox_secret" "credentials" {
  for_each = toset(["reader", "publisher", "function"])
  name     = "${var.prefix}-${each.key}-credentials"
}

resource "yandex_iam_service_account_static_access_key" "credentials" {
  for_each           = yandex_lockbox_secret.credentials
  service_account_id = yandex_iam_service_account.this[each.key].id

  output_to_lockbox {
    secret_id            = each.value.id
    entry_for_access_key = "AWS_ACCESS_KEY_ID"
    entry_for_secret_key = "AWS_SECRET_ACCESS_KEY"
  }
}

locals {
  secret_readers = {
    database  = { id = yandex_lockbox_secret.database.id, account = "backend" }
    reader    = { id = yandex_lockbox_secret.credentials["reader"].id, account = "backend" }
    publisher = { id = yandex_lockbox_secret.credentials["publisher"].id, account = "backend" }
    function  = { id = yandex_lockbox_secret.credentials["function"].id, account = "function" }
  }
}

resource "yandex_lockbox_secret_iam_member" "read" {
  for_each  = local.secret_readers
  secret_id = each.value.id
  role      = "lockbox.payloadViewer"
  member    = "serviceAccount:${yandex_iam_service_account.this[each.value.account].id}"
}
