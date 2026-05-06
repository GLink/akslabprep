<#
.SYNOPSIS
    Deploys the AKS Lab infrastructure using Bicep and sets environment variables for subsequent lab use.

.DESCRIPTION
    This script deploys the AKS Lab infrastructure (Log Analytics, Prometheus workspace, ACR, Key Vault,
    Managed Identity, Application Insights, and Azure Managed Grafana) and captures all deployment outputs
    as environment variables in the current session and saves them to a config file for later use.

.PARAMETER ResourceGroupName
    Name of the resource group to deploy into. Will be created if it doesn't exist.

.PARAMETER Postfix
    Short postfix (2-4 characters, e.g. your initials) appended to all resource names
    to avoid naming conflicts between lab participants.

.PARAMETER Location
    Azure region for the deployment. Defaults to swedencentral.

.PARAMETER DeploymentName
    Name of the deployment. Defaults to 'aks-lab-infra-<timestamp>'.

.EXAMPLE
    .\deploy-lab.ps1 -ResourceGroupName "myakslab-rg" -Postfix "abc"

.EXAMPLE
    .\deploy-lab.ps1 -ResourceGroupName "myakslab-rg" -Postfix "jr" -Location "swedencentral"
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory = $true)]
    [ValidateLength(2, 4)]
    [string]$Postfix,

    [Parameter(Mandatory = $false)]
    [string]$Location = "swedencentral",

    [Parameter(Mandatory = $false)]
    [string]$DeploymentName = "aks-lab-infra-$(Get-Date -Format 'yyyyMMddHHmmss')"
)

$ErrorActionPreference = "Stop"

# ─── Get current user Object ID ───────────────────────────────────────────────
Write-Host "Getting current user Object ID..." -ForegroundColor Cyan
$userObjectId = (az ad signed-in-user show --query id -o tsv)
if (-not $userObjectId) {
    Write-Error "Failed to get current user Object ID. Make sure you are logged in with 'az login'."
    exit 1
}
Write-Host "User Object ID: $userObjectId" -ForegroundColor Green

# ─── Ensure resource group exists ─────────────────────────────────────────────
Write-Host "Ensuring resource group '$ResourceGroupName' exists in '$Location'..." -ForegroundColor Cyan
az group create --name $ResourceGroupName --location $Location --output none
Write-Host "Resource group ready." -ForegroundColor Green

# ─── Deploy Bicep template ────────────────────────────────────────────────────
Write-Host "Deploying AKS Lab infrastructure..." -ForegroundColor Cyan
Write-Host "  Deployment name: $DeploymentName" -ForegroundColor Gray
Write-Host "  This may take several minutes..." -ForegroundColor Gray

$templateFile = Join-Path $PSScriptRoot "main.bicep"

$deploymentOutput = az deployment group create `
    --name $DeploymentName `
    --resource-group $ResourceGroupName `
    --template-file $templateFile `
    --parameters userObjectId=$userObjectId `
    --parameters location=$Location `
    --parameters postfix=$Postfix `
    --query "properties.outputs" `
    --output json | ConvertFrom-Json

if ($LASTEXITCODE -ne 0) {
    Write-Error "Deployment failed. Check the Azure Portal for details."
    exit 1
}

Write-Host "`nDeployment completed successfully!" -ForegroundColor Green

# ─── Set environment variables from deployment outputs ─────────────────────────
Write-Host "`nSetting environment variables..." -ForegroundColor Cyan

$envVars = @{
    "AKS_LAB_RG"                        = $ResourceGroupName
    "AKS_LAB_LOCATION"                  = $Location
    "LOG_WORKSPACE_ID"                  = $deploymentOutput.logWorkspaceId.value
    "LOG_WORKSPACE_NAME"                = $deploymentOutput.logWorkspaceName.value
    "METRICS_WORKSPACE_ID"              = $deploymentOutput.metricsWorkspaceId.value
    "METRICS_WORKSPACE_NAME"            = $deploymentOutput.metricsWorkspaceName.value
    "CONTAINER_REGISTRY_ID"             = $deploymentOutput.containerRegistryId.value
    "CONTAINER_REGISTRY_URL"            = $deploymentOutput.containerRegistryUrl.value
    "CONTAINER_REGISTRY_NAME"           = $deploymentOutput.containerRegistryName.value
    "KEY_VAULT_ID"                      = $deploymentOutput.keyVaultId.value
    "KEY_VAULT_NAME"                    = $deploymentOutput.keyVaultName.value
    "KEY_VAULT_URI"                     = $deploymentOutput.keyVaultUri.value
    "MANAGED_IDENTITY_ID"               = $deploymentOutput.managedIdentityId.value
    "MANAGED_IDENTITY_CLIENT_ID"        = $deploymentOutput.managedIdentityClientId.value
    "MANAGED_IDENTITY_PRINCIPAL_ID"     = $deploymentOutput.managedIdentityPrincipalId.value
    "MANAGED_IDENTITY_NAME"             = $deploymentOutput.managedIdentityName.value
    "APP_INSIGHTS_CONNECTION_STRING"    = $deploymentOutput.appInsightsConnectionString.value
    "APP_INSIGHTS_NAME"                 = $deploymentOutput.appInsightsName.value
    "GRAFANA_ID"                        = $deploymentOutput.grafanaId.value
    "GRAFANA_NAME"                      = $deploymentOutput.grafanaName.value
    "GRAFANA_ENDPOINT"                  = $deploymentOutput.grafanaEndpoint.value
    "USER_OBJECT_ID"                    = $userObjectId
}

foreach ($kv in $envVars.GetEnumerator()) {
    Set-Variable -Name "env:$($kv.Key)" -Value $kv.Value -Scope Global -ErrorAction SilentlyContinue
    [System.Environment]::SetEnvironmentVariable($kv.Key, $kv.Value, "Process")
}

# ─── Save to config file for later use ────────────────────────────────────────
$configFile = Join-Path $PSScriptRoot "lab-env-config.ps1"
$configContent = @"
# AKS Lab Environment Variables
# Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
# Deployment: $DeploymentName
# Resource Group: $ResourceGroupName

"@

foreach ($kv in ($envVars.GetEnumerator() | Sort-Object Key)) {
    $configContent += "`$env:$($kv.Key) = `"$($kv.Value)`"`n"
}

$configContent | Out-File -FilePath $configFile -Encoding utf8
Write-Host "`nEnvironment variables saved to: $configFile" -ForegroundColor Green
Write-Host "To reload in a new session, run: . $configFile" -ForegroundColor Yellow

# ─── Display summary ──────────────────────────────────────────────────────────
Write-Host "`n╔══════════════════════════════════════════════════════════════╗" -ForegroundColor Cyan
Write-Host "║           AKS Lab Infrastructure - Deployment Summary        ║" -ForegroundColor Cyan
Write-Host "╠══════════════════════════════════════════════════════════════╣" -ForegroundColor Cyan
Write-Host "║ Resource Group:        $ResourceGroupName" -ForegroundColor Cyan
Write-Host "║ Location:              $Location" -ForegroundColor Cyan
Write-Host "║ Log Analytics:         $($envVars['LOG_WORKSPACE_NAME'])" -ForegroundColor Cyan
Write-Host "║ Prometheus Workspace:  $($envVars['METRICS_WORKSPACE_NAME'])" -ForegroundColor Cyan
Write-Host "║ Container Registry:    $($envVars['CONTAINER_REGISTRY_URL'])" -ForegroundColor Cyan
Write-Host "║ Key Vault:             $($envVars['KEY_VAULT_NAME'])" -ForegroundColor Cyan
Write-Host "║ Managed Identity:      $($envVars['MANAGED_IDENTITY_NAME'])" -ForegroundColor Cyan
Write-Host "║ Application Insights:  $($envVars['APP_INSIGHTS_NAME'])" -ForegroundColor Cyan
Write-Host "║ Grafana:               $($envVars['GRAFANA_NAME'])" -ForegroundColor Cyan
Write-Host "╚══════════════════════════════════════════════════════════════╝" -ForegroundColor Cyan
Write-Host "`nAll environment variables are set in the current session." -ForegroundColor Green
Write-Host "You can now proceed with AKS cluster creation/configuration." -ForegroundColor Green
