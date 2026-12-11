#!/usr/bin/env bash
# ============================================================
# bootstrap.sh  -  one-time Azure setup before the first deployment
#
# Run once by a subscription Owner, in Azure Cloud Shell (Bash) or anywhere
# the Azure CLI is signed in (az login):
#
#     ./scripts/bootstrap.sh <github-owner>/<repo> [azure-region]
#
# It creates:
#   * rg-vanillapura          the resource group the app is deployed into
#   * rg-vanillapura-tfstate  a private storage account for the Terraform state
#   * id-vanillapura-github   a managed identity that GitHub Actions signs in as
#                             through OpenID Connect (no password or secret is
#                             stored in GitHub)
# and gives that identity only the permissions the pipeline needs:
#   * Contributor                         on rg-vanillapura only
#   * Role Based Access Control Administrator on rg-vanillapura only, limited by a
#     condition so it can grant ONLY "Key Vault Secrets User" and
#     "Key Vault Secrets Officer"
#   * Storage Blob Data Contributor       on the Terraform state account only
# ============================================================
set -euo pipefail

GITHUB_REPO="${1:?Usage: bootstrap.sh <github-owner>/<repo> [azure-region]}"
LOCATION="${2:-centralus}"
PREFIX="vanillapura"

APP_RG="rg-$PREFIX"
STATE_RG="rg-$PREFIX-tfstate"
IDENTITY="id-$PREFIX-github"

SUBSCRIPTION_ID=$(az account show --query id -o tsv)
TENANT_ID=$(az account show --query tenantId -o tsv)
# Storage account names must be globally unique: derive a stable suffix
STATE_SA="st${PREFIX}$(echo -n "$SUBSCRIPTION_ID$GITHUB_REPO" | sha1sum | cut -c1-8)"

echo "Subscription: $SUBSCRIPTION_ID"
echo "GitHub repo:  $GITHUB_REPO"
echo "Region:       $LOCATION"
echo

echo "1/6 Registering the Azure resource providers the project uses (can take a few minutes)"
for ns in Microsoft.App Microsoft.DBforPostgreSQL Microsoft.KeyVault Microsoft.OperationalInsights \
          Microsoft.Insights Microsoft.ManagedIdentity Microsoft.Storage; do
  az provider register --namespace "$ns" --wait --output none
done

echo "2/6 Creating resource groups"
az group create -n "$APP_RG"   -l "$LOCATION" --tags project=$PREFIX --output none
az group create -n "$STATE_RG" -l "$LOCATION" --tags project=$PREFIX --output none

echo "3/6 Creating the Terraform state storage account $STATE_SA"
az storage account create -n "$STATE_SA" -g "$STATE_RG" -l "$LOCATION" \
  --sku Standard_LRS --kind StorageV2 --min-tls-version TLS1_2 \
  --allow-blob-public-access false --allow-shared-key-access false --output none
az storage container-rm create --storage-account "$STATE_SA" -g "$STATE_RG" -n tfstate --output none

echo "4/6 Creating the GitHub Actions identity and trusting this repo's main branch"
az identity create -n "$IDENTITY" -g "$STATE_RG" -l "$LOCATION" --output none
CLIENT_ID=$(az identity show -n "$IDENTITY" -g "$STATE_RG" --query clientId -o tsv)
PRINCIPAL_ID=$(az identity show -n "$IDENTITY" -g "$STATE_RG" --query principalId -o tsv)
az identity federated-credential create --name github-main --identity-name "$IDENTITY" -g "$STATE_RG" \
  --issuer https://token.actions.githubusercontent.com \
  --subject "repo:${GITHUB_REPO}:ref:refs/heads/main" \
  --audiences api://AzureADTokenExchange --output none
# GitHub can also send the subject with immutable owner and repo IDs
# (repo:owner@ownerId/repo@repoId:...), so trust that form as well.
IDS=$(curl -fsSL "https://api.github.com/repos/${GITHUB_REPO}" | jq -r '"\(.owner.id) \(.id)"' 2>/dev/null || true)
if [ -n "$IDS" ] && [ "$IDS" != "null null" ]; then
  read -r OWNER_ID REPO_ID <<<"$IDS"
  az identity federated-credential create --name github-main-ids --identity-name "$IDENTITY" -g "$STATE_RG" \
    --issuer https://token.actions.githubusercontent.com \
    --subject "repo:${GITHUB_REPO%%/*}@${OWNER_ID}/${GITHUB_REPO##*/}@${REPO_ID}:ref:refs/heads/main" \
    --audiences api://AzureADTokenExchange --output none
fi

echo "5/6 Granting least-privilege roles (waiting 30s for the identity to appear in Entra ID)"
sleep 30
APP_RG_ID=$(az group show -n "$APP_RG" --query id -o tsv)
STATE_SA_ID=$(az storage account show -n "$STATE_SA" -g "$STATE_RG" --query id -o tsv)
assign() { az role assignment create --assignee-object-id "$PRINCIPAL_ID" \
             --assignee-principal-type ServicePrincipal "$@" --output none; }

assign --role "Contributor" --scope "$APP_RG_ID"
assign --role "Storage Blob Data Contributor" --scope "$STATE_SA_ID"

# Can only assign or remove the two Key Vault secrets roles - never Owner etc.
KV_ROLES="4633458b-17de-408a-b874-0445c86b69e6, b86a8fe4-44ce-4948-aee5-eccb2c155cd7"
CONDITION="((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$KV_ROLES})) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$KV_ROLES}))"
assign --role "Role Based Access Control Administrator" --scope "$APP_RG_ID" \
  --condition "$CONDITION" --condition-version "2.0"

echo "6/6 Done. Add these as GitHub repository VARIABLES"
echo "    (Settings > Secrets and variables > Actions > Variables tab > New repository variable)."
echo "    None of them are secrets: OIDC means there is no password to store."
echo
printf '  %-26s %s\n' AZURE_CLIENT_ID "$CLIENT_ID" AZURE_TENANT_ID "$TENANT_ID" \
  AZURE_SUBSCRIPTION_ID "$SUBSCRIPTION_ID" AZURE_RESOURCE_GROUP "$APP_RG" \
  TF_STATE_RESOURCE_GROUP "$STATE_RG" TF_STATE_STORAGE_ACCOUNT "$STATE_SA"
