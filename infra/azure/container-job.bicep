targetScope = 'resourceGroup'

@description('Azure region for the Container Apps environment and report storage.')
param location string = 'centralindia'

@description('Globally unique, lowercase Azure Storage account name.')
@minLength(3)
@maxLength(24)
param storageAccountName string

@description('Immutable GHCR image reference, including the sha-<commit> tag.')
param image string

@description('Object ID of the signed-in user who needs to view reports in the private blob container.')
param reportReaderPrincipalId string

@description('Required cleanup date tag in YYYY-MM-DD format.')
param cleanupBy string

var containerAppEnvironmentName = 'qa-playwright-env'
var containerAppJobName = 'qa-playwright-smoke'
var blobContainerName = 'reports'
var blobDataContributorRoleDefinitionId = 'ba92f5b4-2d11-453d-a403-e96b0029c9fe'
var blobDataReaderRoleDefinitionId = '2a2b9908-6ea1-4ae2-8e65-a410df84e7d1'

var resourceTags = {
  project: 'cloud-qa-automation'
  managedBy: 'bicep'
  cleanupBy: cleanupBy
}

resource environment 'Microsoft.App/managedEnvironments@2025-07-01' = {
  name: containerAppEnvironmentName
  location: location
  tags: resourceTags
  properties: {
    appLogsConfiguration: {
      destination: 'none'
    }
    workloadProfiles: [
      {
        name: 'Consumption'
        workloadProfileType: 'Consumption'
      }
    ]
  }
}

resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: storageAccountName
  location: location
  tags: resourceTags
  sku: {
    name: 'Standard_LRS'
  }
  kind: 'StorageV2'
  properties: {
    accessTier: 'Hot'
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    defaultToOAuthAuthentication: true
    minimumTlsVersion: 'TLS1_2'
    publicNetworkAccess: 'Enabled'
    supportsHttpsTrafficOnly: true
  }
}

resource blobService 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: storage
  name: 'default'
}

resource blobContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobService
  name: blobContainerName
  properties: {
    publicAccess: 'None'
  }
}

resource retentionPolicy 'Microsoft.Storage/storageAccounts/managementPolicies@2023-05-01' = {
  parent: storage
  name: 'default'
  properties: {
    policy: {
      rules: [
        {
          enabled: true
          name: 'delete-playwright-artifacts-after-14-days'
          type: 'Lifecycle'
          definition: {
            actions: {
              baseBlob: {
                delete: {
                  daysAfterModificationGreaterThan: 14
                }
              }
            }
            filters: {
              blobTypes: [
                'blockBlob'
              ]
              prefixMatch: [
                'playwright-runs/'
              ]
            }
          }
        }
      ]
    }
  }
}

resource job 'Microsoft.App/jobs@2025-07-01' = {
  name: containerAppJobName
  location: location
  identity: {
    type: 'SystemAssigned'
  }
  tags: resourceTags
  properties: {
    environmentId: environment.id
    configuration: {
      triggerType: 'Manual'
      replicaTimeout: 1800
      replicaRetryLimit: 0
      manualTriggerConfig: {
        parallelism: 1
        replicaCompletionCount: 1
      }
    }
    workloadProfileName: 'Consumption'
    template: {
      containers: [
        {
          name: 'playwright'
          image: image
          resources: {
            cpu: 1
            memory: '2Gi'
          }
          env: [
            {
              name: 'CI'
              value: 'true'
            }
            {
              name: 'TEST_ENV'
              value: 'local'
            }
            {
              name: 'TEST_SUITE'
              value: 'Smoke'
            }
            {
              name: 'TEST_BROWSER'
              value: 'Chromium'
            }
            {
              name: 'TEST_BROWSER_PROJECT'
              value: 'Chromium'
            }
            {
              name: 'TEST_WORKERS'
              value: '1'
            }
            {
              name: 'AZURE_STORAGE_ACCOUNT_NAME'
              value: storage.name
            }
            {
              name: 'AZURE_STORAGE_CONTAINER'
              value: blobContainerName
            }
          ]
        }
      ]
    }
  }
}

resource jobBlobWriter 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(blobContainer.id, job.id, blobDataContributorRoleDefinitionId)
  scope: blobContainer
  properties: {
    principalId: job.identity.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      blobDataContributorRoleDefinitionId
    )
  }
}

resource reportReader 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(blobContainer.id, reportReaderPrincipalId, blobDataReaderRoleDefinitionId)
  scope: blobContainer
  properties: {
    principalId: reportReaderPrincipalId
    principalType: 'User'
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      blobDataReaderRoleDefinitionId
    )
  }
}

output jobName string = job.name
output storageAccount string = storage.name
output reportContainer string = blobContainer.name
