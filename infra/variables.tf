variable "resource_group_name" {
  description = "Existing resource group for the app (created by scripts/bootstrap.sh). The deployment identity only has rights inside this group."
  type        = string
}

variable "container_image" {
  description = "Container image to run, for example ghcr.io/<owner>/<repo>:<git-sha>. Set by the deploy pipeline."
  type        = string
}

variable "name_prefix" {
  description = "Short prefix used in resource names."
  type        = string
  default     = "vp"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,7}$", var.name_prefix))
    error_message = "Use 2-8 lowercase letters or digits, starting with a letter."
  }
}

variable "postgres_sku" {
  description = "PostgreSQL Flexible Server size. B_Standard_B1ms is covered by the Azure free services offer for 12 months."
  type        = string
  default     = "B_Standard_B1ms"
}

variable "postgres_version" {
  description = "PostgreSQL major version."
  type        = string
  default     = "16"
}

variable "sync_interval_minutes" {
  description = "How often the app's background job syncs with the simulated store."
  type        = number
  default     = 60
}

variable "tags" {
  description = "Tags added to every resource."
  type        = map(string)
  default = {
    project = "vanillapura"
    course  = "IT3200"
  }
}
