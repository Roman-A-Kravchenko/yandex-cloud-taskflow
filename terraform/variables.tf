variable "cloud_id" {
  description = "Yandex Cloud ID, not the cloud name."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-z0-9]{20}$", var.cloud_id))
    error_message = "Use the 20-character cloud ID from yc resource-manager cloud list."
  }
}

variable "folder_id" {
  description = "Isolated project folder for TaskFlow."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-z0-9]{20}$", var.folder_id))
    error_message = "Use the 20-character folder ID from yc resource-manager folder list."
  }
}

variable "prefix" {
  description = "Unique deployment name within the folder."
  type        = string
  default     = "taskflow"
  nullable    = false

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,14}[a-z0-9]$", var.prefix))
    error_message = "Use 3 to 16 lowercase characters, digits and internal hyphens, starting with a letter."
  }
}
