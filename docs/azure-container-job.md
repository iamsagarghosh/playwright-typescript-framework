# Azure Container Apps Job

This is the first on-demand Azure execution path for the Playwright framework. It uses the
Node.js 24 Chromium image published to GHCR, starts only when manually run in the Azure portal, and
uploads HTML/JUnit reports and failure diagnostics to a private Blob Storage container.

## Resource design

`infra/azure/container-job.bicep` defines:

- A Consumption workload profile environment with persisted platform logs disabled.
- One manual job with a 30-minute timeout, zero platform retries, one replica, and 1 vCPU / 2 GiB.
- A Standard LRS, Hot, private Blob container; anonymous access and shared-key authentication are
  disabled.
- A system-assigned job identity with `Storage Blob Data Contributor` limited to the report
  container, and `Storage Blob Data Reader` for the user who will retrieve the reports.
- A lifecycle rule that deletes uploaded run artifacts after 14 days.

The report storage account has an enabled public network endpoint so the job can reach it without a
private endpoint or VNet. Blob data remains private and requires Entra ID authorization. No public
application endpoint, Log Analytics workspace, Azure Container Registry, schedule, or GitHub-to-Azure
credential is created. The GHCR image must be publicly pullable before the job can start.

The image entrypoint runs the Chromium smoke suite, writes console output to
`test-results/console.log`, and uploads generated reports and diagnostics using the job's managed
identity. It needs both `AZURE_STORAGE_ACCOUNT_NAME` and `AZURE_STORAGE_CONTAINER`; without those
variables (as in GitHub container validation), it skips Azure upload.

## Cost model and deployment gate

The expected ACA compute setting is 1 vCPU and 2 GiB. At an estimated 10 minutes per execution:

| Usage assumption | vCPU-seconds | GiB-seconds |
| ---------------- | -----------: | ----------: |
| One run          |          600 |       1,200 |
| 30 runs/month    |       18,000 |      36,000 |

Azure currently lists 180,000 vCPU-seconds and 360,000 GiB-seconds of monthly free Consumption
usage per subscription. If none of that allowance has been consumed elsewhere, this test workload
would fit within it. This does not guarantee a zero bill: the allowance is shared at subscription
level, and Blob capacity, transactions, image transfer, and any overage are separate. Check the
current regional prices and the subscription's current credit/billing terms in the Azure Pricing
Calculator and Cost Analysis before deploying. A budget alert is not a spending cap.

Use the lowest report-volume assumption that matches expected use. For a planning example only,
30 runs with 100 MB of artifacts per run would write about 3 GB per month before the 14-day
lifecycle deletion. The exact Central India storage and transaction estimate must be recorded before
deployment; it is not asserted here as a verified price.

Do not deploy until the Azure portal's current credit balance, expiration date, and spending-limit
behavior are confirmed. If credit is expiring, set `cleanupBy` before that date and delete the
resource group ahead of expiry. The tag is a reminder only and does not delete resources.

## Prepare parameters

Run these commands in PowerShell from the repository root after the subscription and cost checks
are complete. Choose a globally unique, 3–24 character lowercase storage account name. Confirm the
GHCR package is public, or stop and design an authenticated registry pull before deployment.

```powershell
$resourceGroup = 'rg-playwright-cloud-qa'
$parametersPath = 'infra/azure/container-job.parameters.json'
$templatePath = 'infra/azure/container-job.bicep'
$cleanupBy = '<approved-cleanup-date-YYYY-MM-DD>'
$storageAccountName = '<globally-unique-lowercase-name>'
$image = 'ghcr.io/iamsagarghosh/playwright-typescript-framework:sha-2138735829de819ed17c2bb9259b5e2de4f17170'
$reportReaderPrincipalId = az ad signed-in-user show --query id --output tsv

Copy-Item 'infra/azure/container-job.parameters.example.json' $parametersPath
$parameters = Get-Content $parametersPath -Raw | ConvertFrom-Json
$parameters.parameters.storageAccountName.value = $storageAccountName
$parameters.parameters.image.value = $image
$parameters.parameters.reportReaderPrincipalId.value = $reportReaderPrincipalId
$parameters.parameters.cleanupBy.value = $cleanupBy
$parameters | ConvertTo-Json -Depth 10 | Set-Content $parametersPath
```

The generated parameters file is ignored by Git. Do not add credentials or storage keys to it.

## Review, then deploy

Create the resource group only after reviewing the concrete cost estimate and confirming the
subscription is eligible:

```powershell
az group create --name $resourceGroup --location centralindia --output table
az deployment group what-if `
  --resource-group $resourceGroup `
  --template-file $templatePath `
  --parameters "@$parametersPath"
```

Review the What-If output. The template provisions the environment, job, storage account, blob
container, lifecycle policy, and two scoped role assignments. Deploy only after the output matches
that list and the estimated charges are acceptable:

```powershell
az deployment group create `
  --name playwright-cloud-qa `
  --resource-group $resourceGroup `
  --template-file $templatePath `
  --parameters "@$parametersPath"
```

## Run and retrieve reports

In the Azure portal, open **Container Apps Jobs** → `qa-playwright-smoke` → **Run now**. The job is
manual-only. Confirm the execution reaches **Succeeded** or **Failed** in Execution history. Both
statuses attempt to upload reports; an upload failure also makes the job fail.

To download a run after selecting its execution name from Azure execution history:

```powershell
$runName = '<container-app-job-execution-name>'
$destination = ".\azure-reports\$runName"
New-Item -ItemType Directory -Force -Path $destination | Out-Null
az storage blob download-batch `
  --account-name $storageAccountName `
  --source reports `
  --destination $destination `
  --pattern "playwright-runs/$runName/*" `
  --auth-mode login
```

Open the downloaded `playwright-report/index.html`. The blob container path is
`playwright-runs/<execution-name>/`; it includes the HTML report, JUnit XML, console log, and any
failure screenshots, videos, traces, and test attachments.

## Cleanup and verification

Before the approved cleanup date, remove the resource group, including the environment, job,
storage account, lifecycle policy, and role assignments:

```powershell
az group delete --name $resourceGroup --yes --no-wait
az group exists --name $resourceGroup
```

Wait for deletion to complete and confirm `az group exists` returns `false`. Also inspect Azure
Resource Groups and Cost Analysis to confirm no M5 resources remain and no further usage is accruing.
Deleting the resource group also deletes stored reports; download any artifacts to keep first.
