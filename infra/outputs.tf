output "app_url" {
  description = "Public HTTPS address of the app."
  value       = "https://${azurerm_container_app.app.ingress[0].fqdn}"
}

output "resource_group_name" {
  value = data.azurerm_resource_group.app.name
}

output "key_vault_name" {
  value = azurerm_key_vault.this.name
}

output "postgres_server_name" {
  value = azurerm_postgresql_flexible_server.this.name
}

output "postgres_fqdn" {
  value = azurerm_postgresql_flexible_server.this.fqdn
}

output "postgres_admin_user" {
  value = local.db_admin
}

output "postgres_database" {
  value = local.db_name
}

output "container_app_name" {
  value = azurerm_container_app.app.name
}

output "app_identity_principal_id" {
  description = "Object ID of the app's managed identity (has only Key Vault Secrets User)."
  value       = azurerm_user_assigned_identity.app.principal_id
}

output "application_insights_name" {
  value = azurerm_application_insights.this.name
}

output "log_analytics_workspace_name" {
  value = azurerm_log_analytics_workspace.this.name
}
