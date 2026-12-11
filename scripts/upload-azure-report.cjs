/* global __dirname, console, process, require */

const { ManagedIdentityCredential } = require('@azure/identity');
const { BlobServiceClient } = require('@azure/storage-blob');
const { readdir } = require('node:fs/promises');
const path = require('node:path');

const contentTypes = {
  '.html': 'text/html; charset=utf-8',
  '.json': 'application/json',
  '.md': 'text/markdown; charset=utf-8',
  '.png': 'image/png',
  '.txt': 'text/plain; charset=utf-8',
  '.webm': 'video/webm',
  '.xml': 'application/xml',
  '.zip': 'application/zip',
};

async function listFiles(directory) {
  try {
    const entries = await readdir(directory, { withFileTypes: true });
    const nestedFiles = await Promise.all(
      entries.map(async (entry) => {
        const entryPath = path.join(directory, entry.name);
        if (entry.isDirectory()) {
          return listFiles(entryPath);
        }
        return entry.isFile() ? [entryPath] : [];
      }),
    );
    return nestedFiles.flat();
  } catch (error) {
    if (error.code === 'ENOENT') {
      return [];
    }
    throw error;
  }
}

async function main() {
  const accountName = process.env.AZURE_STORAGE_ACCOUNT_NAME;
  const containerName = process.env.AZURE_STORAGE_CONTAINER;
  if (!accountName || !containerName) {
    throw new Error('Azure report storage is not configured.');
  }
  if (!/^[a-z0-9]{3,24}$/.test(accountName)) {
    throw new Error('AZURE_STORAGE_ACCOUNT_NAME is not a valid storage account name.');
  }
  if (!/^[a-z0-9-]{3,63}$/.test(containerName)) {
    throw new Error('AZURE_STORAGE_CONTAINER is not a valid blob container name.');
  }

  const executionName =
    process.env.CONTAINER_APP_JOB_EXECUTION_NAME ??
    process.env.QA_RUN_ID ??
    `local-${new Date().toISOString().replaceAll(':', '-')}`;
  const runName = executionName.toLowerCase().replace(/[^a-z0-9-]/g, '-');
  const serviceClient = new BlobServiceClient(
    `https://${accountName}.blob.core.windows.net`,
    new ManagedIdentityCredential(),
  );
  const blobContainer = serviceClient.getContainerClient(containerName);
  const reportRoots = ['playwright-report', 'test-results'];
  let uploadedCount = 0;

  for (const reportRoot of reportRoots) {
    const rootPath = path.resolve(__dirname, '..', reportRoot);
    const files = await listFiles(rootPath);
    for (const filePath of files) {
      const relativePath = path.relative(path.resolve(__dirname, '..'), filePath);
      const blobName = `playwright-runs/${runName}/${relativePath.split(path.sep).join('/')}`;
      const extension = path.extname(filePath).toLowerCase();
      const blockBlob = blobContainer.getBlockBlobClient(blobName);
      await blockBlob.uploadFile(filePath, {
        blobHTTPHeaders: {
          blobContentType: contentTypes[extension] ?? 'application/octet-stream',
        },
      });
      uploadedCount += 1;
    }
  }

  if (uploadedCount === 0) {
    throw new Error('No Playwright report or test result files were found to upload.');
  }
  console.log(`Uploaded ${uploadedCount} report and diagnostic files for run ${runName}.`);
}

main().catch((error) => {
  console.error(`Azure report upload failed: ${error.message}`);
  process.exitCode = 1;
});
