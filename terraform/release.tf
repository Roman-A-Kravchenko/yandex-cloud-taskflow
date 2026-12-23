variable "image_digest" {
  type        = string
  nullable    = false
  description = "Explicit bootstrap for first apply only, otherwise published linux/amd64 image digest."

  validation {
    condition     = var.image_digest == "bootstrap" || can(regex("^sha256:[0-9a-f]{64}$", var.image_digest))
    error_message = "Use bootstrap on an empty stack or a published SHA-256 digest."
  }
}

variable "db_password" {
  type        = string
  ephemeral   = true
  sensitive   = true
  default     = null
  description = "Read from the database Lockbox secret by the deployment wrapper."
  validation {
    condition     = var.image_digest == "bootstrap" || try(length(var.db_password) >= 16, false)
    error_message = "Export TF_VAR_db_password from Lockbox before planning or applying a release."
  }
}

locals {
  enabled   = var.image_digest != "bootstrap"
  instances = local.enabled ? 1 : 0
  repo      = "registry.yandexcloud.net/${yandex_cloudregistry_registry.app.id}/taskflow"
  zones     = ["a", "b"]
}

resource "yandex_cloudregistry_registry" "app" {
  name      = "${var.prefix}-registry"
  folder_id = var.folder_id
  kind      = "DOCKER"
  type      = "LOCAL"
}

resource "yandex_cloudregistry_registry_iam_member" "pull" {
  registry_id = yandex_cloudregistry_registry.app.id
  role        = "cloud-registry.artifacts.puller"
  member      = "serviceAccount:${yandex_iam_service_account.this["backend"].id}"
}

output "image_repository" {
  value = local.repo
}
