resource "yandex_message_queue" "dead" {
  count                     = local.instances
  name                      = "${var.prefix}-events-dlq"
  message_retention_seconds = 1209600
}

resource "yandex_message_queue" "events" {
  count                      = local.instances
  name                       = "${var.prefix}-events"
  visibility_timeout_seconds = 90
  message_retention_seconds  = 345600
  redrive_policy = jsonencode({
    deadLetterTargetArn = yandex_message_queue.dead[0].arn
    maxReceiveCount     = 5
  })
}

locals {
  function_zip = "${path.module}/../history-writer.zip"
}

resource "yandex_function" "writer" {
  count              = local.instances
  name               = "${var.prefix}-history-writer"
  runtime            = "python312"
  entrypoint         = "index.handler"
  memory             = 256
  execution_timeout  = "30"
  service_account_id = yandex_iam_service_account.this["function"].id
  user_hash          = filesha256(local.function_zip)
  environment = {
    HISTORY_BUCKET = yandex_storage_bucket.this["history"].bucket
  }

  content {
    zip_filename = local.function_zip
  }

  dynamic "secrets" {
    for_each = toset(["AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY"])
    content {
      id                   = yandex_lockbox_secret.credentials["function"].id
      version_id           = yandex_iam_service_account_static_access_key.credentials["function"].output_to_lockbox_version_id
      key                  = secrets.value
      environment_variable = secrets.value
    }
  }

  depends_on = [yandex_lockbox_secret_iam_member.read, yandex_storage_bucket_iam_binding.history]
}

resource "yandex_function_iam_member" "invoke" {
  count       = local.instances
  function_id = yandex_function.writer[0].id
  role        = "functions.functionInvoker"
  member      = "serviceAccount:${yandex_iam_service_account.this["trigger"].id}"
}

resource "yandex_function_trigger" "events" {
  count = local.instances
  name  = "${var.prefix}-history-trigger"

  message_queue {
    queue_id           = yandex_message_queue.events[0].arn
    service_account_id = yandex_iam_service_account.this["trigger"].id
    batch_size         = "1"
    batch_cutoff       = "1"
  }

  function {
    id                 = yandex_function.writer[0].id
    service_account_id = yandex_iam_service_account.this["trigger"].id
  }

  depends_on = [yandex_function_iam_member.invoke, yandex_resourcemanager_folder_iam_member.this]
}

output "function_id" {
  value = one(yandex_function.writer[*].id)
}

output "queue_arn" {
  value = one(yandex_message_queue.events[*].arn)
}
