// AKS Lab Infrastructure Deployment
// Deploys: Log Analytics, Azure Monitor (Prometheus), ACR, Key Vault, Managed Identity,
//          Application Insights, Azure Managed Grafana, and Role Assignments
// Uses Azure Verified Modules (AVM) where available; native Bicep for resources without AVM modules.

targetScope = 'resourceGroup'

@description('Location for all resources')
param location string = 'swedencentral'

@description('Object ID of the user who will be granted Key Vault Administrator and Grafana Admin roles')
param userObjectId string

@description('Short postfix for resource names (2-4 characters, e.g. your initials)')
@minLength(2)
@maxLength(4)
param postfix string

// ─── Resource Names ───────────────────────────────────────────────────────────
var logAnalyticsName = 'mylaw${postfix}'
var monitorWorkspaceName = 'myprometheus${postfix}'
var containerRegistryName = 'myacr${postfix}'
var keyVaultName = 'mykv${postfix}'
var managedIdentityName = 'myidentity${postfix}'
var appInsightsName = 'myappinsights${postfix}'
var grafanaName = 'mygrafana${postfix}'

// ─── Role Definition IDs ──────────────────────────────────────────────────────
var keyVaultSecretsUserRoleId = '4633458b-17de-408a-b874-0445c86b69e6'
var keyVaultCertificateUserRoleId = 'db79e9a7-68ee-4b58-9aeb-b90e7c24fcba'
var keyVaultAdministratorRoleId = '00482a5a-887f-4fb3-b363-3b7fe8e74483'
var grafanaAdminRoleId = '22926164-76b3-42b3-bc55-97df8dab3e41'

// ─── Log Analytics Workspace (AVM) ───────────────────────────────────────────
module logAnalytics 'br/public:avm/res/operational-insights/workspace:0.15.0' = {
  name: 'deploy-log-analytics'
  params: {
    name: logAnalyticsName
    location: location
    skuName: 'PerGB2018'
    dataRetention: 30
  }
}

// ─── Azure Monitor Workspace for Prometheus (Native - no AVM module available) ─
resource monitorWorkspace 'Microsoft.Monitor/accounts@2023-04-03' = {
  name: monitorWorkspaceName
  location: location
}

// ─── Azure Container Registry (AVM) ─────────────────────────────────────────
module containerRegistry 'br/public:avm/res/container-registry/registry:0.12.1' = {
  name: 'deploy-container-registry'
  params: {
    name: containerRegistryName
    location: location
    acrSku: 'Standard'
    acrAdminUserEnabled: false
  }
}

// ─── User-Assigned Managed Identity (AVM) ────────────────────────────────────
module managedIdentity 'br/public:avm/res/managed-identity/user-assigned-identity:0.5.1' = {
  name: 'deploy-managed-identity'
  params: {
    name: managedIdentityName
    location: location
  }
}

// ─── Key Vault (AVM) ─────────────────────────────────────────────────────────
module keyVault 'br/public:avm/res/key-vault/vault:0.13.3' = {
  name: 'deploy-key-vault'
  params: {
    name: keyVaultName
    location: location
    enableRbacAuthorization: true
    enablePurgeProtection: false
    softDeleteRetentionInDays: 7
    roleAssignments: [
      {
        principalId: managedIdentity.outputs.principalId
        roleDefinitionIdOrName: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsUserRoleId)
        principalType: 'ServicePrincipal'
      }
      {
        principalId: managedIdentity.outputs.principalId
        roleDefinitionIdOrName: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultCertificateUserRoleId)
        principalType: 'ServicePrincipal'
      }
      {
        principalId: userObjectId
        roleDefinitionIdOrName: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultAdministratorRoleId)
        principalType: 'User'
      }
    ]
  }
}

// ─── Application Insights (AVM) ─────────────────────────────────────────────
module appInsights 'br/public:avm/res/insights/component:0.7.1' = {
  name: 'deploy-app-insights'
  params: {
    name: appInsightsName
    location: location
    workspaceResourceId: logAnalytics.outputs.resourceId
    kind: 'web'
    applicationType: 'web'
  }
}

// ─── Azure Managed Grafana (Native - no AVM module available) ────────────────
resource grafana 'Microsoft.Dashboard/grafana@2023-09-01' = {
  name: grafanaName
  location: location
  sku: {
    name: 'Standard'
  }
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    apiKey: 'Enabled'
    deterministicOutboundIP: 'Disabled'
    publicNetworkAccess: 'Enabled'
    zoneRedundancy: 'Disabled'
    grafanaIntegrations: {
      azureMonitorWorkspaceIntegrations: [
        {
          azureMonitorWorkspaceResourceId: monitorWorkspace.id
        }
      ]
    }
  }
}

// ─── Grafana Admin Role Assignment ───────────────────────────────────────────
resource grafanaAdminRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(grafana.id, userObjectId, grafanaAdminRoleId)
  scope: grafana
  properties: {
    principalId: userObjectId
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', grafanaAdminRoleId)
    principalType: 'User'
  }
}

// ─── Outputs ─────────────────────────────────────────────────────────────────
output logWorkspaceId string = logAnalytics.outputs.resourceId
output logWorkspaceName string = logAnalytics.outputs.name
output metricsWorkspaceId string = monitorWorkspace.id
output metricsWorkspaceName string = monitorWorkspace.name
output containerRegistryId string = containerRegistry.outputs.resourceId
output containerRegistryUrl string = containerRegistry.outputs.loginServer
output containerRegistryName string = containerRegistry.outputs.name
output keyVaultId string = keyVault.outputs.resourceId
output keyVaultName string = keyVault.outputs.name
output keyVaultUri string = keyVault.outputs.uri
output managedIdentityId string = managedIdentity.outputs.resourceId
output managedIdentityClientId string = managedIdentity.outputs.clientId
output managedIdentityPrincipalId string = managedIdentity.outputs.principalId
output managedIdentityName string = managedIdentity.outputs.name
output appInsightsConnectionString string = appInsights.outputs.connectionString
output appInsightsName string = appInsights.outputs.name
output grafanaId string = grafana.id
output grafanaName string = grafana.name
output grafanaEndpoint string = grafana.properties.endpoint
