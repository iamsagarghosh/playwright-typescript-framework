FROM node:24.23.0-bookworm-slim

ENV CI=true \
    PLAYWRIGHT_BROWSERS_PATH=/ms-playwright \
    TEST_ENV=local \
    TEST_SUITE=Smoke \
    TEST_BROWSER=Chromium \
    TEST_WORKERS=1

WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci \
    && npx playwright install --with-deps chromium \
    && npm cache clean --force

COPY playwright.config.ts tsconfig.json ./
COPY scripts/playwright-cli.cjs scripts/run-container-tests.sh scripts/upload-azure-report.cjs ./scripts/
COPY src ./src
COPY tests ./tests
COPY test-data ./test-data

RUN chmod +x /app/scripts/run-container-tests.sh

ENTRYPOINT ["/app/scripts/run-container-tests.sh"]
