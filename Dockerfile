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
COPY scripts/playwright-cli.cjs ./scripts/playwright-cli.cjs
COPY src ./src
COPY tests ./tests
COPY test-data ./test-data

CMD ["npm", "run", "test:smoke", "--", "--project=Chromium", "--workers=1"]
