# VanillaPura Cloud: Inventory and BI on Azure

**IT 3200 Cloud Computing final project** · Spencer Barney

VanillaPura is a small specialty vanilla business that tracks sales and inventory by hand in spreadsheets. This project is a web app that gives inventory staff one place to check and adjust stock, and gives leadership a dashboard with sales trends and low-stock alerts. It is deployed to **Microsoft Azure** with **Terraform**, and every push to `main` is tested and deployed by **GitHub Actions**.

The app itself was first built for my IT capstone. For this class I built the cloud side: the infrastructure as code, identities and permissions, the CI/CD pipeline, automated tests and monitoring.

> **Status:** deployed and tested on Azure on December 10, 2026. All pipeline stages and the live smoke test passed (see [Screenshots](#screenshots)).

---

## 1. The problem

- Stock levels live in spreadsheets that aren't connected to sales, so nobody trusts the numbers.
- Low stock isn't noticed until a product has already run out.
- Leadership has no quick view of sales trends for purchasing decisions.

**The solution:** a role-based web app (staff adjust stock with a required reason and an audit trail; leadership sees KPIs, a revenue trend, top products and low-stock alerts), fed by an hourly sync with a simulated online store. The data is simulated, not VanillaPura's real sales.

## 2. Cloud provider and services

**Microsoft Azure**. Everything except the Terraform state is created by Terraform.

| Service | What it does here |
|---|---|
| Azure Container Apps | Runs the app container (.NET 10 API + React). HTTPS ingress, scales to zero when idle. |
| Azure Database for PostgreSQL Flexible Server | The database (B1ms). TLS required, `pgcrypto` for bcrypt passwords. |
| Azure Key Vault (RBAC mode) | Holds the database connection string and every generated password. |
| User-assigned managed identity | The app's identity. Its only permission is reading Key Vault secrets. |
| Log Analytics + Application Insights | Container logs, request/SQL/exception telemetry. |
| Azure Storage | Terraform remote state (Entra ID auth only, no access keys). |
| GitHub Container Registry | Stores the image built for each commit. |
| GitHub Actions | CI/CD, signing in to Azure with OpenID Connect. |

**Cost:** designed to fit Azure for Students. PostgreSQL B1ms is in the 12-month free services, Container Apps scales to zero inside its monthly free grant, and Log Analytics has a daily cap. Run the **Destroy** workflow when you're done.

## 3. Architecture

![Architecture diagram](docs/screenshots/architecture.png)

1. A push to `main` runs the **CI** checks, builds the container image and pushes it to GHCR.
2. GitHub Actions signs in to Azure as a managed identity through **OIDC** (no stored password) and runs `terraform apply`.
3. The pipeline briefly opens the database firewall to its own IP, runs `scripts/db-setup.sh`, then closes it again.
4. The Container App pulls the image. Its database connection string is an encrypted Container Apps secret set by Terraform (the same value is kept in **Key Vault**), and it connects to PostgreSQL as the least-privilege role `vanillapura_app`.
5. Users sign in over HTTPS. Logs and telemetry go to Log Analytics and Application Insights.
6. A **smoke test** checks the live app; any failure fails the deployment.

## 4. Repository layout

```
app/
  api/            ASP.NET Core 10 API (login, roles, inventory, dashboard, hourly sync job)
  web/            React + Tailwind front end (built into the image)
  Dockerfile      multi-stage build, runs as a non-root user
database/         01 schema · 02 simulated store seed · 03 queries · 04 sync function · 05 app role
infra/            Terraform (main.tf, variables.tf, outputs.tf, versions.tf)
scripts/
  bootstrap.sh    one-time Azure setup: state storage + GitHub OIDC identity + roles
  db-setup.sh     creates/updates the database (safe to run on every deploy)
tests/
  run-db-tests.sh database test suite (tests/sql/*.sql)
  smoke-test.sh   end-to-end checks against the deployed app
.github/workflows/
  ci.yml          tests, build, image scan, terraform validate
  deploy.yml      CI → image → terraform apply → database → smoke test
  destroy.yml     manual teardown
docs/             architecture diagram and screenshots
```

## 5. Prerequisites

- An Azure subscription where you are **Owner** (Azure for Students works).
- A GitHub account. Fork or clone this repository.
- For the one-time setup: **Azure Cloud Shell** (Bash), which already has the Azure CLI. Nothing needs to be installed locally.
- Optional, for running things locally: .NET 10 SDK, Node.js 22, Docker, Terraform ≥ 1.6, PostgreSQL 16 client (`psql`).

## 6. Configure and deploy

### Step 1: one-time Azure setup (about 5 minutes)

In the Azure portal, open **Cloud Shell** (Bash) and run:

```bash
git clone https://github.com/<your-github-user>/<this-repo>.git
cd <this-repo>
./scripts/bootstrap.sh <your-github-user>/<this-repo> centralus
```

If your subscription restricts regions, try another one such as `eastus2`, `westus3` or `northcentralus`. At the end, the script prints six values.

### Step 2: add the values to GitHub

Repository **Settings → Secrets and variables → Actions → Variables** tab → **New repository variable**, once for each:

`AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `AZURE_RESOURCE_GROUP`, `TF_STATE_RESOURCE_GROUP`, `TF_STATE_STORAGE_ACCOUNT`

These are **variables, not secrets**: with OIDC there is no password to store.

### Step 3: deploy

First, in the repository go to **Settings → Actions → General → Workflow permissions**, choose **Read and write permissions** and save, so the pipeline can push its image to GHCR.

Then go to **Actions → Deploy → Run workflow** (or push to `main`). The run takes about 10–15 minutes the first time, mostly creating the PostgreSQL server.

**First run only:** the image the pipeline pushes to GHCR starts out private. If the run fails because the Container App can't pull the image, open the package (your GitHub profile → **Packages** → the package → **Package settings**), change its visibility to **Public**, then **Re-run failed jobs**.

When it finishes, the run summary shows the app's URL.

### Step 4: sign in

The demo accounts are `staff@vanillapura.test` and `leadership@vanillapura.test`. Their passwords are generated by Terraform and are **only in Key Vault**:

```bash
az keyvault secret show --vault-name <key-vault-name> --name demo-staff-password --query value -o tsv
```

The Key Vault name is in the Terraform outputs and the Azure portal. To read secrets yourself, give your own account the **Key Vault Secrets User** role on the vault.

### Tear down

**Actions → Destroy → Run workflow**, then type `destroy`. To remove everything, also delete `rg-vanillapura` and `rg-vanillapura-tfstate` in the portal.

## 7. Terraform

All infrastructure is in [`infra/`](infra). The pipeline runs it, but you can also run it yourself (for example in Cloud Shell, after `bootstrap.sh`):

```bash
cd infra
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
terraform init \
  -backend-config="resource_group_name=rg-vanillapura-tfstate" \
  -backend-config="storage_account_name=<TF_STATE_STORAGE_ACCOUNT>" \
  -backend-config="container_name=tfstate" \
  -backend-config="key=vanillapura.tfstate"
terraform plan  -var="resource_group_name=rg-vanillapura" -var="container_image=ghcr.io/<owner>/<repo>:<tag>"
terraform apply -var="resource_group_name=rg-vanillapura" -var="container_image=ghcr.io/<owner>/<repo>:<tag>"
```

Running it yourself needs the Storage Blob Data Contributor role on the state account.

**What it creates:** Log Analytics workspace, Application Insights, Key Vault, the app's managed identity and role assignments, PostgreSQL Flexible Server (with the `pgcrypto` allow-list, TLS required, database and firewall rule), five Key Vault secrets, the Container Apps environment and the Container App.

**Design choices:**
- Every password is created by `random_password` and written straight to Key Vault. Nobody types or sees them.
- The Terraform state does contain those values, so it is kept in a private storage account that allows only Entra ID access (shared keys are disabled).
- `time_sleep` waits for new role assignments to take effect before secrets are written.

## 8. Identity management and permissions

There are three identities, each with only what it needs. None has Owner.

| Identity | Used by | Roles | Scope |
|---|---|---|---|
| `id-vanillapura-github` (managed identity + OIDC federated credential) | GitHub Actions, **main branch only** | Contributor | `rg-vanillapura` |
| | | Role Based Access Control Administrator, **with a condition**: it can grant only Key Vault Secrets User / Officer | `rg-vanillapura` |
| | | Storage Blob Data Contributor | Terraform state account |
| | | Key Vault Secrets Officer (granted by Terraform) | the Key Vault |
| `id-vp-app-*` (user-assigned managed identity) | The Container App | **Key Vault Secrets User** (read only) | the Key Vault |
| `vanillapura_app` (PostgreSQL role) | The app's database login | SELECT on all tables; INSERT/UPDATE on stock, orders, sync log and login keys; DELETE only on empty orders. Not superuser, cannot create or drop tables. | the `vanillapura` database |

Why this matters:
- **No long-lived secret** for Azure is stored anywhere: GitHub gets a short-lived token through OIDC, and only for this repository's `main` branch.
- **A compromised pipeline** can't reach anything outside `rg-vanillapura`, and can't make itself Owner.
- **A compromised app** can only read its own secrets and can't delete products, users or stock history (proven by test T-DB-03).

## 9. Tests

| Test | Where it runs | What it proves |
|---|---|---|
| **T-DB-01** Data integrity | CI (PostgreSQL 16 container) | Seed loads 24 products and about 2,700 orders, stock matches the ledger, 4 low-stock alerts |
| **T-DB-02** Sync job | CI | Sync succeeds, never oversells, keeps the ledger balanced, doesn't import twice |
| **T-DB-03** Least privilege | CI | App role can adjust stock and sync; can't drop tables, delete users or history, change prices or create tables |
| **T-DB-04** Passwords | CI | Only bcrypt hashes stored; right password accepted, wrong one rejected |
| Setup is idempotent | CI | `db-setup.sh` runs twice without errors (it runs on every deploy) |
| Container scan | CI (Trivy) | Fails the build on fixable CRITICAL vulnerabilities |
| Terraform validate | CI | `terraform fmt -check` and `terraform validate` pass |
| **Smoke test** (12 checks) | After every deploy | Health and DB connection, front end, 401 when signed out, staff and leadership sign-in, Secure/HttpOnly/SameSite cookie, staff blocked from dashboard (403), leadership can't edit stock (403), wrong password rejected |

Run them yourself:

```bash
# Database tests: needs a PostgreSQL superuser, e.g. docker run -e POSTGRES_PASSWORD=postgres -p 5432:5432 postgres:16
PGHOST=localhost PGUSER=postgres PGPASSWORD=postgres tests/run-db-tests.sh

# Smoke test against a deployed app
DEMO_STAFF_PASSWORD=... DEMO_LEADERSHIP_PASSWORD=... tests/smoke-test.sh https://<app-url>
```

## 10. CI/CD pipeline

| Workflow | Trigger | Jobs |
|---|---|---|
| `ci.yml` | Pull requests and pushes to other branches | Database tests, .NET build + Docker build + Trivy scan, Terraform fmt/validate |
| `deploy.yml` | Push to `main`, or manual | 1) CI (reused) → 2) build and push the image tagged with the commit SHA → 3) `terraform plan` + `apply` → 4) temporary firewall rule, `db-setup.sh`, close firewall → 5) smoke test |
| `destroy.yml` | Manual, type `destroy` | `terraform destroy` |

Each stage only runs if the previous one passed, so a failing test stops a deploy. Secrets read from Key Vault during the run are masked in the logs.

## 11. Security practices

- No credentials in the repository: OIDC for Azure, generated passwords kept in Key Vault, and the app's connection string stored as an encrypted Container Apps secret. `.gitignore` excludes `*.tfstate` and `*.tfvars`.
- **Least privilege** for every identity (Section 8).
- HTTPS only (ingress rejects plain HTTP), HSTS, and login cookies that are Secure, HttpOnly and SameSite=Strict.
- PostgreSQL requires TLS, and the app verifies the server certificate (`SSL Mode=VerifyFull`).
- Passwords are stored as bcrypt hashes. Login is rate-limited to 5 attempts per minute per IP. Every stock change is audited with the user and a reason.
- The container runs as a non-root user and is scanned for critical CVEs in CI.

**Known limitations:**
- The database allows connections from any Azure service IP (the "Allow Azure services" rule). It's protected by strong passwords and TLS. A private VNet would be stronger, but isn't available on the free tiers.
- There's no MFA, and no screen to manage users.
- The app's connection string is an encrypted Container Apps secret instead of a Key Vault reference. My first design used a Key Vault reference, but Azure rejected it in this subscription (`ExpressKeyVaultSecretsNotSupported`), even on a workload-profile environment. The value is still generated by Terraform, never committed, and also stored in Key Vault.

## 12. Monitoring and troubleshooting

- **Health endpoints:** `/healthz` (container is up; used by the liveness and readiness probes) and `/api/health/db` (database reachable; used by the smoke test).
- **Application Insights:** requests, response times, SQL dependencies and exceptions (Azure portal → Application Insights → Failures / Performance).
- **Logs:** Azure portal → Container App → **Log stream**, or Log Analytics:

  ```kusto
  ContainerAppConsoleLogs_CL
  | where Log_s has "Sync run" or Log_s has "Failed login"
  | project TimeGenerated, Log_s
  | order by TimeGenerated desc
  ```

- **Sync history:** the dashboard's Store sync panel, or `SELECT * FROM sync_runs ORDER BY id DESC;`.
- **Common problems:**
  - *Can't pull image*: make the GHCR package public (see Step 3).
  - *Region not allowed* during bootstrap or apply: use another region.
  - *Key Vault 403 right after apply*: role assignments can take a few minutes; re-run the job.
  - *The first request is slow*: the app scales to zero when idle.

**Problems I hit during the first deployment, and the fixes:**

| Error | Cause | Fix |
|---|---|---|
| `denied` when pushing the image | The repo's default `GITHUB_TOKEN` was read-only | Settings → Actions → General → **Read and write permissions** |
| `AADSTS700213: No matching federated identity record` | GitHub now sends the OIDC subject with owner and repo IDs (`repo:owner@id/repo@id:ref:refs/heads/main`) | Added a second federated credential for that subject; `bootstrap.sh` now creates both automatically |
| `ExpressKeyVaultSecretsNotSupported` | Azure created a Container Apps "express" environment, which can't use Key Vault references | Added a Consumption workload profile and stored the connection string as a Container Apps secret |
| Azure CLI printed help and exited with code 2 | `az postgres flexible-server firewall-rule` now uses `--server-name` / `--name` | Updated the command in `deploy.yml` |
| `permission denied to alter role` | On Azure the admin isn't a superuser, so it can't name the `SUPERUSER` attribute | `05_app_role.sql` now only resets the password; a new role is never a superuser by default |

## Screenshots

**Setup and pipeline**

| | |
|---|---|
| ![Bootstrap output](docs/screenshots/01-bootstrap-output.png) | `bootstrap.sh` in Cloud Shell: resource groups, Terraform state storage and the GitHub OIDC identity created; prints the six repository variables (IDs, not secrets). |
| ![Pipeline deployed](docs/screenshots/02-pipeline-deployed.png) | A full Deploy run: CI (database tests, build and Trivy scan, Terraform validate), image push, `terraform apply`, database setup and the live smoke test, all passing, with the app URL. |

**Azure resources and permissions**

| | |
|---|---|
| ![Azure resources](docs/screenshots/08-azure-resources.png) | Everything Terraform created in `rg-vanillapura`: Container App and environment, PostgreSQL Flexible Server, Key Vault, the app's managed identity, Log Analytics and Application Insights. |
| ![GitHub identity roles](docs/screenshots/09-github-identity-roles.png) | The pipeline identity has only **Contributor** and a **conditioned RBAC Administrator** role, both scoped to this resource group. |
| ![Key Vault roles](docs/screenshots/10-key-vault-roles.png) | Key Vault access: the pipeline can manage secrets (Secrets Officer); the app identity and my account can only read them (Secrets User). |
| ![Key Vault secret names](docs/screenshots/11-key-vault-secret-names.png) | The five generated secrets (names only). None of them exist anywhere in the repository. |

**The live app**

| | |
|---|---|
| ![Sign-in page](docs/screenshots/03-live-sign-in.png) | The app running on Azure Container Apps over HTTPS. |
| ![Dashboard](docs/screenshots/04-live-dashboard.png) | Signed in as leadership: KPIs, 12-month revenue trend and top products, loaded in 303 ms. |
| ![Store sync runs](docs/screenshots/05-store-sync-runs.png) | The sync works in the cloud: the first run imported 176 orders, the next found none new, so nothing is duplicated. |
| ![Inventory view only](docs/screenshots/06-inventory-view-only.png) | Leadership sees inventory as **view only** (no Adjust buttons); low-stock items are flagged. |
| ![Audit trail](docs/screenshots/07-adjustment-audit-trail.png) | Every manual stock change is recorded with the reason and the user. |

All data in the app is simulated.

## Use of AI

I used Claude (an AI assistant) to help write the Terraform, pipeline, test scripts and this README, and to walk me through setup and troubleshooting. I deployed, tested and verified everything myself.
