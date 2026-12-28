#!/usr/bin/env bash

set -o pipefail
mkdir -p test-results

npm run test:smoke -- \
  --project="${TEST_BROWSER_PROJECT:-Chromium}" \
  --workers="${TEST_WORKERS:-1}" 2>&1 | tee test-results/console.log
test_status=$?

upload_status=0
if [[ -n "${AZURE_STORAGE_ACCOUNT_NAME:-}" && -n "${AZURE_STORAGE_CONTAINER:-}" ]]; then
  node scripts/upload-azure-report.cjs
  upload_status=$?
fi

if [[ "$test_status" -ne 0 ]]; then
  exit "$test_status"
fi

exit "$upload_status"
