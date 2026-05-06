# AKS Lab Infrastructure Deployment

This folder contains a two-step Bicep deployment that provisions all infrastructure and the AKS cluster for the AKS Workshop labs.

## Deployment Overview

| Step | Script | What It Deploys |
|------|--------|-----------------|
| **Step 1** | `deploy-lab.ps1` | Supporting infrastructure (monitoring, registry, identity, etc.) |
| **Step 2** | `deploy-aks.ps1` | AKS cluster with full monitoring integration |

## What Gets Deployed

### Step 1 — Infrastructure Components (`main.bicep`)

| Resource | Purpose |
|----------|---------|
| Log Analytics Workspace | Container Insights and log collection |
| Azure Monitor Workspace | Prometheus metrics collection |
| Azure Container Registry (Standard) | Container image storage |
| Azure Key Vault (RBAC-enabled) | Secrets and certificate management |
| User-Assigned Managed Identity | Workload identity for AKS |
| Application Insights | Application performance monitoring |
| Azure Managed Grafana | Dashboards and visualization (linked to Prometheus) |
| Role Assignments | Key Vault and Grafana access for identity and user |

### Step 2 — AKS Cluster (`aks-cluster.bicep`)

| Feature | Configuration |
|---------|---------------|
| SKU | Standard |
| Node OS | Azure Linux |
| Network | Azure CNI Overlay + Cilium (network policy + dataplane) |
| System Pool | 3 × Standard_DS4_v5 (tainted: CriticalAddonsOnly when user pool enabled) |
| User Pool | 1 × Standard_DS4_v5 (optional, disabled by default) |
| Identity | User-Assigned Managed Identity + Workload Identity |
| OIDC Issuer | Enabled |
| Container Insights | Linked to Log Analytics |
| Prometheus Metrics | Linked to Azure Monitor Workspace |
| Grafana | Linked for visualization |
| ACR | Attached for image pull |

All resources are deployed to **Sweden Central** by default.

## Prerequisites

- [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli) installed
- [Bicep CLI](https://learn.microsoft.com/azure/azure-resource-manager/bicep/install) installed (comes with Azure CLI 2.20+)
- An active Azure subscription
- Logged in to Azure CLI: `az login`

## Quick Start

```powershell
cd akslabprep

# Step 1: Deploy infrastructure components (use your initials as postfix)
.\deploy-lab.ps1 -ResourceGroupName "myakslab-rg" -Postfix "abc"

# Step 2: Deploy AKS cluster (uses env vars from Step 1)
.\deploy-aks.ps1 -ResourceGroupName "myakslab-rg" -Postfix "abc"
```

### Step 1 Details

The script will:
1. Detect your Azure AD user Object ID automatically
2. Create the resource group if needed
3. Deploy all infrastructure using Bicep with AVM modules
4. Set all environment variables in your current PowerShell session
5. Save a `lab-env-config.ps1` file for reloading variables later

### Step 2 Details

The script will:
1. Verify Step 1 environment variables are loaded
2. Deploy the AKS cluster with system pool (+ optional user pool)
3. Link Prometheus metrics and Grafana to the cluster
4. Attach the ACR for image pull access
5. Retrieve kubectl credentials automatically
6. Append AKS variables to `lab-env-config.ps1`

## Parameters

### Step 1 (`deploy-lab.ps1`)

| Parameter | Required | Default | Description |
|-----------|----------|---------|-------------|
| `ResourceGroupName` | Yes | — | Name of the resource group to deploy into |
| `Postfix` | Yes | — | Short postfix (2-4 chars, e.g. your initials) for all resource names |
| `Location` | No | `swedencentral` | Azure region for deployment |
| `DeploymentName` | No | `aks-lab-infra-<timestamp>` | Name for the deployment |

### Step 2 (`deploy-aks.ps1`)

| Parameter | Required | Default | Description |
|-----------|----------|---------|-------------|
| `ResourceGroupName` | Yes | — | Name of the resource group (same as Step 1) |
| `Postfix` | Yes | — | Short postfix (2-4 chars). Cluster defaults to `myaks<postfix>` |
| `ClusterName` | No | `myaks<postfix>` | Name of the AKS cluster |
| `EnableUserNodePool` | No | `true` | Whether to create a separate user node pool |
| `KubernetesVersion` | No | `1.31` | Kubernetes version to deploy |
| `Location` | No | `swedencentral` | Azure region for deployment |

## Environment Variables Set

After deployment, the following variables are available in your PowerShell session:

| Variable | Description |
|----------|-------------|
| `$env:AKS_LAB_RG` | Resource group name |
| `$env:AKS_LAB_LOCATION` | Deployment region |
| `$env:LOG_WORKSPACE_ID` | Log Analytics Workspace resource ID |
| `$env:LOG_WORKSPACE_NAME` | Log Analytics Workspace name |
| `$env:METRICS_WORKSPACE_ID` | Azure Monitor Workspace (Prometheus) resource ID |
| `$env:METRICS_WORKSPACE_NAME` | Azure Monitor Workspace name |
| `$env:CONTAINER_REGISTRY_ID` | ACR resource ID |
| `$env:CONTAINER_REGISTRY_URL` | ACR login server URL |
| `$env:CONTAINER_REGISTRY_NAME` | ACR name |
| `$env:KEY_VAULT_ID` | Key Vault resource ID |
| `$env:KEY_VAULT_NAME` | Key Vault name |
| `$env:KEY_VAULT_URI` | Key Vault URI |
| `$env:MANAGED_IDENTITY_ID` | Managed Identity resource ID |
| `$env:MANAGED_IDENTITY_CLIENT_ID` | Managed Identity client ID |
| `$env:MANAGED_IDENTITY_PRINCIPAL_ID` | Managed Identity principal (object) ID |
| `$env:MANAGED_IDENTITY_NAME` | Managed Identity name |
| `$env:APP_INSIGHTS_CONNECTION_STRING` | Application Insights connection string |
| `$env:APP_INSIGHTS_NAME` | Application Insights name |
| `$env:GRAFANA_ID` | Managed Grafana resource ID |
| `$env:GRAFANA_NAME` | Managed Grafana name |
| `$env:GRAFANA_ENDPOINT` | Managed Grafana endpoint URL |
| `$env:USER_OBJECT_ID` | Your Azure AD object ID |

### After Step 2

| Variable | Description |
|----------|-------------|
| `$env:AKS_NAME` | AKS cluster name |
| `$env:AKS_CLUSTER_ID` | AKS cluster resource ID |
| `$env:AKS_OIDC_ISSUER` | OIDC issuer URL for workload identity |

## Reloading Variables in a New Session

If you open a new PowerShell window and need the environment variables:

```powershell
# Source the saved config file
. .\akslabprep\lab-env-config.ps1
```

## Customizing the Deployment

To deploy in a different region:

```powershell
.\deploy-lab.ps1 -ResourceGroupName "myakslab-rg" -Location "westeurope"
```

## Bicep Modules Used

This deployment uses [Azure Verified Modules (AVM)](https://azure.github.io/Azure-Verified-Modules/) from the public Bicep registry:

### Step 1 (`main.bicep`)

| Module | Version | Notes |
|--------|---------|-------|
| `avm/res/operational-insights/workspace` | 0.15.0 | Log Analytics |
| `avm/res/container-registry/registry` | 0.12.1 | ACR |
| `avm/res/managed-identity/user-assigned-identity` | 0.5.1 | Managed Identity |
| `avm/res/key-vault/vault` | 0.13.3 | Key Vault |
| `avm/res/insights/component` | 0.7.1 | Application Insights |
| Native Bicep: `Microsoft.Monitor/accounts` | 2023-04-03 | No AVM module available |
| Native Bicep: `Microsoft.Dashboard/grafana` | 2023-09-01 | No AVM module available |

### Step 2 (`aks-cluster.bicep`)

| Module | Version | Notes |
|--------|---------|-------|
| `avm/res/container-service/managed-cluster` | 0.13.0 | AKS Cluster |

## Troubleshooting

**"Failed to get current user Object ID"**
- Ensure you're logged in: `az login`
- Verify your session: `az account show`

**Deployment timeout or failure**
- Grafana deployment can take 5-10 minutes
- Check deployment status: `az deployment group show --name <deployment-name> -g <rg-name>`

**Module download issues**
- Ensure Bicep CLI is up to date: `az bicep upgrade`
- Modules are pulled from the public registry on first deploy
