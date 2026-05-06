<#
.SYNOPSIS
    Deploys the AKS cluster (Step 2) and links Prometheus + Grafana monitoring.

.DESCRIPTION
    This script deploys an AKS cluster using the Bicep template, then links it to the
    Prometheus workspace and Grafana instance from Step 1. It also attaches the ACR
    and retrieves cluster credentials.

    Prerequisites: Run deploy-lab.ps1 (Step 1) first, or source lab-env-config.ps1.

.PARAMETER ResourceGroupName
    Name of the resource group (same as Step 1).

.PARAMETER Postfix
    Short postfix (2-4 characters, e.g. your initials). Used for the default cluster name.

.PARAMETER ClusterName
    Name of the AKS cluster. Defaults to 'myaks<postfix>'.

.PARAMETER KubernetesVersion
    Kubernetes version. Defaults to '1.31'.

.PARAMETER Location
    Azure region. Defaults to swedencentral.

.EXAMPLE
    .\deploy-aks.ps1 -ResourceGroupName "myakslab-rg" -Postfix "abc"

.EXAMPLE
    .\deploy-aks.ps1 -ResourceGroupName "myakslab-rg" -Postfix "jr" -KubernetesVersion "1.32"
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory = $true)]
    [ValidateLength(2, 4)]
    [string]$Postfix,

    [Parameter(Mandatory = $false)]
    [string]$ClusterName,

    [Parameter(Mandatory = $false)]
    [string]$KubernetesVersion = "1.31",

    [Parameter(Mandatory = $false)]
    [string]$Location = "swedencentral",

    [Parameter(Mandatory = $false)]
    [bool]$EnableUserNodePool = $false
)

# Default cluster name uses postfix
if (-not $ClusterName) {
    $ClusterName = "myaks$Postfix"
}

$ErrorActionPreference = "Stop"

# ─── Verify Step 1 environment variables ──────────────────────────────────────
Write-Host "Checking Step 1 environment variables..." -ForegroundColor Cyan

$requiredVars = @(
    "LOG_WORKSPACE_ID",
    "METRICS_WORKSPACE_ID",
    "GRAFANA_ID",
    "MANAGED_IDENTITY_ID",
    "CONTAINER_REGISTRY_NAME"
)

$missing = @()
foreach ($var in $requiredVars) {
    if (-not [System.Environment]::GetEnvironmentVariable($var, "Process")) {
        $missing += $var
    }
}

if ($missing.Count -gt 0) {
    Write-Host "`nMissing environment variables: $($missing -join ', ')" -ForegroundColor Red
    Write-Host "Run Step 1 first (deploy-lab.ps1) or source the config file:" -ForegroundColor Yellow
    Write-Host "  . .\lab-env-config.ps1" -ForegroundColor Yellow
    exit 1
}

Write-Host "All required environment variables found." -ForegroundColor Green

# ─── Deploy AKS Cluster via Bicep ─────────────────────────────────────────────
Write-Host "`nDeploying AKS cluster '$ClusterName'..." -ForegroundColor Cyan
Write-Host "  Kubernetes version: $KubernetesVersion" -ForegroundColor Gray
Write-Host "  This will take 5-10 minutes..." -ForegroundColor Gray

$templateFile = Join-Path $PSScriptRoot "aks-cluster.bicep"
$deploymentName = "aks-cluster-$(Get-Date -Format 'yyyyMMddHHmmss')"

$aksOutput = az deployment group create `
    --name $deploymentName `
    --resource-group $ResourceGroupName `
    --template-file $templateFile `
    --parameters clusterName=$ClusterName `
    --parameters kubernetesVersion=$KubernetesVersion `
    --parameters location=$Location `
    --parameters logAnalyticsWorkspaceId=$env:LOG_WORKSPACE_ID `
    --parameters managedIdentityResourceId=$env:MANAGED_IDENTITY_ID `
    --parameters enableUserNodePool=$($EnableUserNodePool.ToString().ToLower()) `
    --query "properties.outputs" `
    --output json | ConvertFrom-Json

if ($LASTEXITCODE -ne 0) {
    Write-Error "AKS cluster deployment failed. Check the Azure Portal for details."
    exit 1
}

Write-Host "AKS cluster deployed successfully!" -ForegroundColor Green

# ─── Link Prometheus metrics and Grafana ──────────────────────────────────────
Write-Host "`nLinking Prometheus metrics and Grafana..." -ForegroundColor Cyan

az aks update `
    --resource-group $ResourceGroupName `
    --name $ClusterName `
    --enable-azure-monitor-metrics `
    --azure-monitor-workspace-resource-id $env:METRICS_WORKSPACE_ID `
    --grafana-resource-id $env:GRAFANA_ID `
    --no-wait `
    --output none

if ($LASTEXITCODE -ne 0) {
    Write-Warning "Failed to link Prometheus/Grafana. You can retry manually:"
    Write-Host "  az aks update --resource-group $ResourceGroupName --name $ClusterName --enable-azure-monitor-metrics --azure-monitor-workspace-resource-id `$env:METRICS_WORKSPACE_ID --grafana-resource-id `$env:GRAFANA_ID" -ForegroundColor Yellow
} else {
    Write-Host "Prometheus and Grafana linked (running in background)." -ForegroundColor Green
}

# ─── Attach ACR to the cluster ────────────────────────────────────────────────
Write-Host "`nAttaching ACR '$env:CONTAINER_REGISTRY_NAME' to the cluster..." -ForegroundColor Cyan

az aks update `
    --resource-group $ResourceGroupName `
    --name $ClusterName `
    --attach-acr $env:CONTAINER_REGISTRY_NAME `
    --no-wait `
    --output none

if ($LASTEXITCODE -ne 0) {
    Write-Warning "Failed to attach ACR. You can retry manually:"
    Write-Host "  az aks update --resource-group $ResourceGroupName --name $ClusterName --attach-acr $env:CONTAINER_REGISTRY_NAME" -ForegroundColor Yellow
} else {
    Write-Host "ACR attached (running in background)." -ForegroundColor Green
}

# ─── Get cluster credentials ──────────────────────────────────────────────────
Write-Host "`nRetrieving cluster credentials..." -ForegroundColor Cyan

az aks get-credentials `
    --resource-group $ResourceGroupName `
    --name $ClusterName `
    --overwrite-existing `
    --output none

if ($LASTEXITCODE -ne 0) {
    Write-Warning "Failed to get credentials. Retry with:"
    Write-Host "  az aks get-credentials --resource-group $ResourceGroupName --name $ClusterName --overwrite-existing" -ForegroundColor Yellow
} else {
    Write-Host "kubectl context set to '$ClusterName'." -ForegroundColor Green
}

# ─── Set additional environment variables ─────────────────────────────────────
$env:AKS_NAME = $ClusterName
$env:AKS_CLUSTER_ID = $aksOutput.clusterResourceId.value
$env:AKS_OIDC_ISSUER = $aksOutput.clusterOidcIssuerUrl.value

# ─── Update config file ──────────────────────────────────────────────────────
$configFile = Join-Path $PSScriptRoot "lab-env-config.ps1"
if (Test-Path $configFile) {
    $appendContent = @"

# AKS Cluster (Step 2) - Added: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
`$env:AKS_NAME = "$ClusterName"
`$env:AKS_CLUSTER_ID = "$($aksOutput.clusterResourceId.value)"
`$env:AKS_OIDC_ISSUER = "$($aksOutput.clusterOidcIssuerUrl.value)"
"@
    $appendContent | Out-File -FilePath $configFile -Append -Encoding utf8
    Write-Host "`nAKS variables appended to: $configFile" -ForegroundColor Green
}

# ─── Summary ──────────────────────────────────────────────────────────────────
Write-Host "`n╔══════════════════════════════════════════════════════════════╗" -ForegroundColor Cyan
Write-Host "║              AKS Cluster - Deployment Summary                ║" -ForegroundColor Cyan
Write-Host "╠══════════════════════════════════════════════════════════════╣" -ForegroundColor Cyan
Write-Host "║ Cluster Name:          $ClusterName" -ForegroundColor Cyan
Write-Host "║ Kubernetes Version:    $KubernetesVersion" -ForegroundColor Cyan
Write-Host "║ System Pool:           3 nodes (Standard_DS4_v5)" -ForegroundColor Cyan
if ($EnableUserNodePool) {
  Write-Host "║ User Pool:             1 node  (Standard_DS4_v5)" -ForegroundColor Cyan
} else {
  Write-Host "║ User Pool:             Not deployed" -ForegroundColor Cyan
}
Write-Host "║ Network:               Azure CNI Overlay + Cilium" -ForegroundColor Cyan
Write-Host "║ Workload Identity:     Enabled" -ForegroundColor Cyan
Write-Host "║ OIDC Issuer:           Enabled" -ForegroundColor Cyan
Write-Host "║ Container Insights:    Linked to Log Analytics" -ForegroundColor Cyan
Write-Host "║ Prometheus Metrics:    Linking (background)" -ForegroundColor Cyan
Write-Host "║ Grafana:               Linking (background)" -ForegroundColor Cyan
Write-Host "║ ACR:                   Attaching (background)" -ForegroundColor Cyan
Write-Host "╚══════════════════════════════════════════════════════════════╝" -ForegroundColor Cyan
Write-Host "`nYou can now use kubectl to interact with the cluster." -ForegroundColor Green
Write-Host "Try: kubectl get nodes" -ForegroundColor Green
