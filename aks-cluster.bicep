// AKS Lab - Cluster Deployment (Step 2)
// Deploys an AKS cluster matching the lab configuration:
// - Standard tier, Azure Linux, Cilium CNI Overlay
// - Workload Identity + OIDC Issuer
// - System pool (3 nodes, tainted) + User pool (1 node)
// - Container Insights linked to Log Analytics
// Uses Azure Verified Module (AVM) for the managed cluster.
// Prometheus + Grafana linking is done post-deployment via az CLI in deploy-aks.ps1.

targetScope = 'resourceGroup'

@description('Location for the AKS cluster')
param location string = 'swedencentral'

@description('Name of the AKS cluster')
param clusterName string = 'myakscluster'

@description('Kubernetes version')
param kubernetesVersion string = '1.31'

@description('Resource ID of the Log Analytics Workspace for Container Insights')
param logAnalyticsWorkspaceId string

@description('Resource ID of the User-Assigned Managed Identity for the cluster')
param managedIdentityResourceId string

@description('Whether to create a separate user node pool')
param enableUserNodePool bool = false

// ─── AKS Cluster (AVM) ──────────────────────────────────────────────────────
module aksCluster 'br/public:avm/res/container-service/managed-cluster:0.13.0' = {
  name: 'deploy-aks-cluster'
  params: {
    name: clusterName
    location: location
    kubernetesVersion: kubernetesVersion

    // SKU
    skuTier: 'Standard'

    // Identity - User-Assigned
    managedIdentities: {
      userAssignedResourceIds: [
        managedIdentityResourceId
      ]
    }

    // Network - Azure CNI Overlay with Cilium
    networkPlugin: 'azure'
    networkPluginMode: 'overlay'
    networkDataplane: 'cilium'
    networkPolicy: 'cilium'
    podCidr: '192.168.0.0/16'
    serviceCidr: '10.0.0.0/16'
    dnsServiceIP: '10.0.0.10'
    loadBalancerSku: 'standard'
    outboundType: 'loadBalancer'
    publicNetworkAccess: 'Enabled'

    // Security
    enableRBAC: true
    disableLocalAccounts: false
    enableOidcIssuerProfile: true
    securityProfile: {
      workloadIdentity: {
        enabled: true
      }
    }

    // Monitoring - Container Insights
    omsAgentEnabled: true
    monitoringWorkspaceResourceId: logAnalyticsWorkspaceId

    // Azure Monitor Profile for Prometheus metrics scraping
    azureMonitorProfile: {
      metrics: {
        enabled: true
        kubeStateMetrics: {
          metricAnnotationsAllowList: '*'
          metricLabelsAllowlist: '*'
        }
      }
    }

    // System Node Pool (3 nodes, tainted only when user pool exists)
    primaryAgentPoolProfiles: [
      {
        name: 'systempool'
        count: 3
        vmSize: 'Standard_DS4_v5'
        osType: 'Linux'
        osSKU: 'AzureLinux'
        mode: 'System'
        enableAutoScaling: false
        nodeTaints: enableUserNodePool ? [
          'CriticalAddonsOnly=true:NoSchedule'
        ] : []
      }
    ]

    // User Node Pool (optional)
    agentPools: enableUserNodePool ? [
      {
        name: 'userpool'
        count: 1
        vmSize: 'Standard_DS4_v5'
        osType: 'Linux'
        osSKU: 'AzureLinux'
        mode: 'User'
        enableAutoScaling: false
      }
    ] : []
  }
}

// ─── Outputs ─────────────────────────────────────────────────────────────────
output clusterName string = aksCluster.outputs.name
output clusterResourceId string = aksCluster.outputs.resourceId
output clusterOidcIssuerUrl string = aksCluster.outputs.oidcIssuerUrl ?? ''
output kubeletIdentityObjectId string = aksCluster.outputs.kubeletIdentityObjectId ?? ''

