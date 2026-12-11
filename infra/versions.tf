terraform {
  required_version = ">= 1.6"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.20"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.12"
    }
  }

  # Remote state in an Azure Storage account created by scripts/bootstrap.sh.
  # The account, container and key are passed with -backend-config (see README).
  # Access uses Microsoft Entra ID (no storage keys).
  backend "azurerm" {
    use_azuread_auth = true
  }
}

provider "azurerm" {
  # The subscription comes from ARM_SUBSCRIPTION_ID (pipeline) or `az login` (local).
  # Resource providers are registered once by bootstrap.sh, so the deployment
  # identity does not need subscription-wide permissions.
  resource_provider_registrations = "none"

  features {
    key_vault {
      purge_soft_delete_on_destroy    = true
      recover_soft_deleted_key_vaults = true
    }
  }
}
