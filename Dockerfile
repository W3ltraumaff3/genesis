# syntax=docker/dockerfile:1

# ---- Builder: install the full workspace and build the web client ----
FROM node:22-alpine AS builder

WORKDIR /app

# Copy only manifests first so `npm ci` is cached until dependencies change.
COPY package.json package-lock.json ./
COPY packages/contracts/package.json ./packages/contracts/package.json
COPY packages/content/package.json ./packages/content/package.json
COPY packages/simulation/package.json ./packages/simulation/package.json
COPY packages/ai/package.json ./packages/ai/package.json
COPY apps/server/package.json ./apps/server/package.json
COPY apps/web/package.json ./apps/web/package.json
COPY apps/simulator-cli/package.json ./apps/simulator-cli/package.json

RUN npm ci

# Copy the sources after dependency installation. `.dockerignore` keeps
# node_modules, local dist output, .env files, saves and references out.
COPY . .

# Root `build` is the Vite production build of the web client.
RUN npm run build

# ---- Runtime: production dependencies only, non-root ----
FROM node:22-alpine AS runtime

WORKDIR /app

ENV NODE_ENV=production \
    GENESIS_HOST=127.0.0.1 \
    GENESIS_PORT=3000

# Run as an unprivileged user. uid/gid 1001 is stable for volume permissions.
RUN addgroup -S -g 1001 genesis \
    && adduser -S -u 1001 -G genesis genesis

# Workspace manifests are needed for `npm ci` to resolve the lockfile.
COPY package.json package-lock.json ./
COPY packages/contracts/package.json ./packages/contracts/package.json
COPY packages/content/package.json ./packages/content/package.json
COPY packages/simulation/package.json ./packages/simulation/package.json
COPY packages/ai/package.json ./packages/ai/package.json
COPY apps/server/package.json ./apps/server/package.json
COPY apps/web/package.json ./apps/web/package.json
COPY apps/simulator-cli/package.json ./apps/simulator-cli/package.json

# `tsx` is a production dependency of @genesis/server, so it remains available
# after dev dependencies are omitted. The server runs TypeScript directly.
RUN npm ci --omit=dev

# Runtime code and configuration. Never copy .env or data into the image.
COPY packages ./packages
COPY apps/server ./apps/server
COPY config ./config
COPY --from=builder /app/apps/web/dist ./apps/web/dist

# Saves and other runtime data live under /app/data. Mount a volume here so
# data survives container recreation; do not bake saves into the image.
RUN mkdir -p /app/data/saves \
    && chown -R genesis:genesis /app/data

USER genesis

EXPOSE 3000

# The health endpoint is public even when remote access and auth are enabled.
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:3000/api/health').then((r) => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))"

# GENESIS_HOST defaults to 127.0.0.1. The server also forces loopback unless
# allowRemoteAccess is enabled. Compose may set GENESIS_HOST=0.0.0.0, but remote
# access still requires server.allowRemoteAccess/GENESIS_ALLOW_REMOTE and
# GENESIS_AUTH_TOKEN; use a TLS reverse proxy for anything beyond a trusted LAN.
CMD ["node_modules/.bin/tsx", "apps/server/src/index.ts"]
