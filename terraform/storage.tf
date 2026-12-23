locals {
  assets = {
    "style.css" = "text/css"
    "app.js"    = "application/javascript"
    "logo.svg"  = "image/svg+xml"
  }
}

resource "yandex_storage_bucket" "this" {
  for_each      = toset(["static", "history"])
  bucket        = "${var.prefix}-${each.key}-${yandex_vpc_network.main.id}"
  folder_id     = var.folder_id
  force_destroy = true

  anonymous_access_flags {
    read        = each.key == "static"
    list        = false
    config_read = false
  }
}

resource "yandex_storage_bucket_iam_binding" "history" {
  for_each = {
    reader   = "storage.viewer"
    function = "storage.uploader"
  }
  bucket  = yandex_storage_bucket.this["history"].bucket
  role    = each.value
  members = ["serviceAccount:${yandex_iam_service_account.this[each.key].id}"]
}

resource "yandex_storage_object" "asset" {
  for_each     = local.assets
  bucket       = yandex_storage_bucket.this["static"].bucket
  key          = each.key
  source       = "${path.module}/../static/${each.key}"
  source_hash  = filemd5("${path.module}/../static/${each.key}")
  content_type = each.value
}

output "bucket_names" {
  value = { for k, b in yandex_storage_bucket.this : k => b.bucket }
}
