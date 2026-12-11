data "azurerm_client_config" "current" {}

data "azurerm_resource_group" "app" {
  name = var.resource_group_name
}

resource "random_string" "suffix" {
  length  = 5
  upper   = false
  special = false
}

locals {
  location = data.azurerm_resource_group.app.location
  suffix   = random_string.suffix.result
  db_name  = "vanillapura"
  db_admin = "vpadmin"

  # Built-in Azure role definition IDs (the same in every tenant)
  role_key_vault_secrets_user    = "4633458b-17de-408a-b874-0445c86b69e6"
  role_key_vault_secrets_officer = "b86a8fe4-44ce-4948-aee5-eccb2c155cd7"
}

# ---------------------------------------------------------------------------
# Generated credentials. Nobody types or sees these passwords: they go straight
# into Key Vault. (They are also in the Terraform state, which is why the state
# is kept in a private storage account that only the deployment identity can read.)
# ---------------------------------------------------------------------------
resource "random_password" "postgres_admin" {
  length  = 32
  special = false
}

resource "random_password" "app_db" {
  length  = 32
  special = false
}

resource "random_password" "demo_staff" {
  length           = 20
  override_special = "!#%*-_"
}

resource "random_password" "demo_leadership" {
  length           = 20
  override_special = "!#%*-_"
}

# ---------------------------------------------------------------------------
# Monitoring: Log Analytics (container logs) + Application Insights (requests,
# SQL dependencies, exceptions)
# ---------------------------------------------------------------------------
resource "azurerm_log_analytics_workspace" "this" {
  name                = "log-${var.name_prefix}-${local.suffix}"
  location            = local.location
  resource_group_name = data.azurerm_resource_group.app.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  daily_quota_gb      = 0.5 # cost guard: stays inside the free 5 GB/month
  tags                = var.tags
}

resource "azurerm_application_insights" "this" {
  name                = "appi-${var.name_prefix}-${local.suffix}"
  location            = local.location
  resource_group_name = data.azurerm_resource_group.app.name
  workspace_id        = azurerm_log_analytics_workspace.this.id
  application_type    = "web"
  tags                = var.tags
}

# ---------------------------------------------------------------------------
# Key Vault: holds every secret. Uses Azure RBAC, not access policies.
# ---------------------------------------------------------------------------
resource "azurerm_key_vault" "this" {
  name                       = "kv-${var.name_prefix}-${local.suffix}"
  location                   = local.location
  resource_group_name        = data.azurerm_resource_group.app.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  enable_rbac_authorization  = true
  purge_protection_enabled   = false
  soft_delete_retention_days = 7
  tags                       = var.tags
}

# Whoever runs Terraform (the GitHub Actions identity, or you locally) can
# write the secrets...
resource "azurerm_role_assignment" "deployer_secrets_officer" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# ...while the app's identity can only read them.
resource "azurerm_user_assigned_identity" "app" {
  name                = "id-${var.name_prefix}-app-${local.suffix}"
  location            = local.location
  resource_group_name = data.azurerm_resource_group.app.name
  tags                = var.tags
}

resource "azurerm_role_assignment" "app_secrets_user" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.app.principal_id
  principal_type       = "ServicePrincipal"
}

# New role assignments take a minute to take effect in Azure.
resource "time_sleep" "wait_for_rbac" {
  depends_on      = [azurerm_role_assignment.deployer_secrets_officer, azurerm_role_assignment.app_secrets_user]
  create_duration = "90s"
}

# ---------------------------------------------------------------------------
# PostgreSQL Flexible Server
# ---------------------------------------------------------------------------
resource "azurerm_postgresql_flexible_server" "this" {
  name                          = "psql-${var.name_prefix}-${local.suffix}"
  location                      = local.location
  resource_group_name           = data.azurerm_resource_group.app.name
  version                       = var.postgres_version
  sku_name                      = var.postgres_sku
  storage_mb                    = 32768
  backup_retention_days         = 7
  geo_redundant_backup_enabled  = false
  public_network_access_enabled = true
  administrator_login           = local.db_admin
  administrator_password        = random_password.postgres_admin.result
  tags                          = var.tags

  lifecycle {
    ignore_changes = [zone]
  }
}

# Allow the pgcrypto extension (bcrypt password hashing)
resource "azurerm_postgresql_flexible_server_configuration" "extensions" {
  name      = "azure.extensions"
  server_id = azurerm_postgresql_flexible_server.this.id
  value     = "PGCRYPTO"
}

# Only accept encrypted connections
resource "azurerm_postgresql_flexible_server_configuration" "require_tls" {
  name      = "require_secure_transport"
  server_id = azurerm_postgresql_flexible_server.this.id
  value     = "on"
}

resource "azurerm_postgresql_flexible_server_database" "app" {
  name      = local.db_name
  server_id = azurerm_postgresql_flexible_server.this.id
  charset   = "UTF8"
  collation = "en_US.utf8"
}

# Lets Azure services (the Container App) reach the server. The deploy
# pipeline adds a temporary rule for its own IP while it loads the schema.
resource "azurerm_postgresql_flexible_server_firewall_rule" "azure_services" {
  name             = "AllowAzureServices"
  server_id        = azurerm_postgresql_flexible_server.this.id
  start_ip_address = "0.0.0.0"
  end_ip_address   = "0.0.0.0"
}

# ---------------------------------------------------------------------------
# Secrets
# ---------------------------------------------------------------------------
locals {
  secret_names = [
    "postgres-admin-password",
    "app-db-password",
    "demo-staff-password",
    "demo-leadership-password",
    "db-connection-string",
  ]

  secrets = {
    "postgres-admin-password"  = random_password.postgres_admin.result
    "app-db-password"          = random_password.app_db.result
    "demo-staff-password"      = random_password.demo_staff.result
    "demo-leadership-password" = random_password.demo_leadership.result
    # The app signs in as the least-privilege role created by database/05_app_role.sql
    "db-connection-string" = join(";", [
      "Host=${azurerm_postgresql_flexible_server.this.fqdn}",
      "Database=${local.db_name}",
      "Username=vanillapura_app",
      "Password=${random_password.app_db.result}",
      "SSL Mode=VerifyFull",
    ])
  }
}

resource "azurerm_key_vault_secret" "this" {
  # for_each uses the (non-secret) names; the values are looked up inside
  for_each     = toset(local.secret_names)
  name         = each.key
  value        = local.secrets[each.key]
  key_vault_id = azurerm_key_vault.this.id
  content_type = "text/plain"
  depends_on   = [time_sleep.wait_for_rbac]
}

# ---------------------------------------------------------------------------
# Azure Container Apps
# ---------------------------------------------------------------------------
# A workload-profiles environment (Consumption profile, still scales to zero).
# Without a workload profile, Azure now creates an "express" environment,
# which does not support Key Vault references for secrets.
resource "azurerm_container_app_environment" "this" {
  name                       = "cae-${var.name_prefix}-wp-${local.suffix}"
  location                   = local.location
  resource_group_name        = data.azurerm_resource_group.app.name
  log_analytics_workspace_id = azurerm_log_analytics_workspace.this.id
  tags                       = var.tags

  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }
}

resource "azurerm_container_app" "app" {
  name                         = "ca-${var.name_prefix}-${local.suffix}"
  resource_group_name          = data.azurerm_resource_group.app.name
  container_app_environment_id = azurerm_container_app_environment.this.id
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.app.id]
  }

  # Stored as an encrypted Container Apps secret. (A Key Vault reference would be
  # preferred, but Azure rejects it with ExpressKeyVaultSecretsNotSupported in this
  # subscription.) The same value is also kept in Key Vault for the pipeline.
  secret {
    name  = "db-connection"
    value = local.secrets["db-connection-string"]
  }

  secret {
    name  = "appinsights-connection"
    value = azurerm_application_insights.this.connection_string
  }

  ingress {
    external_enabled           = true
    target_port                = 8080
    transport                  = "auto"
    allow_insecure_connections = false # HTTPS only

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    min_replicas = 0 # scale to zero when idle (keeps it inside the free grant)
    max_replicas = 1

    container {
      name   = "vanillapura"
      image  = var.container_image
      cpu    = 0.25
      memory = "0.5Gi"

      env {
        name        = "ConnectionStrings__Database"
        secret_name = "db-connection"
      }
      env {
        name        = "APPLICATIONINSIGHTS_CONNECTION_STRING"
        secret_name = "appinsights-connection"
      }
      env {
        name  = "Sync__IntervalMinutes"
        value = tostring(var.sync_interval_minutes)
      }

      liveness_probe {
        transport = "HTTP"
        port      = 8080
        path      = "/healthz"
      }

      readiness_probe {
        transport = "HTTP"
        port      = 8080
        path      = "/healthz"
      }
    }
  }

  depends_on = [time_sleep.wait_for_rbac]
}
