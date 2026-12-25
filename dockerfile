# Keep the Node version in step with .nvmrc and the pnpm version with packageManager in package.json.
FROM node:26.15.1-alpine AS base

### Dependencies ###
FROM base AS deps

RUN apk add --no-cache libc6-compat

# Node 25 and later no longer ship corepack, so pnpm comes from npm at the packageManager version
RUN npm install --global pnpm@10.34.9

WORKDIR /app

# Copy package files
# pnpm-workspace.yaml carries pnpm.overrides + onlyBuiltDependencies (moved out
# of package.json for pnpm 10); without it `--frozen-lockfile` fails with
# ERR_PNPM_LOCKFILE_CONFIG_MISMATCH because the lockfile's overrides have no source.
COPY ./package.json ./pnpm-lock.yaml ./pnpm-workspace.yaml ./

# Disable Husky
ENV HUSKY=0

RUN pnpm install --frozen-lockfile --prefer-frozen-lockfile

### Builder ###
FROM base AS builder

RUN npm install --global pnpm@10.34.9

WORKDIR /app

COPY --from=deps /app/node_modules ./node_modules
COPY . ./

# Disable Next.js telemetry
RUN pnpm exec next telemetry disable

# Coolify passes the deployed commit as SOURCE_COMMIT; next.config.mjs turns
# it into the deploymentId (version skew protection).
ARG SOURCE_COMMIT

# Build the app
RUN pnpm build

### Runner ###
FROM base AS runner

RUN addgroup --system --gid 1001 nodejs
RUN adduser --system --uid 1001 nextjs

# Copy build artifacts
# standalone already holds the traced runtime node_modules; copying the full tree would ship dev tools too
WORKDIR /home/app

COPY --chown=nextjs:nodejs --from=builder /app/.next/standalone ./standalone
COPY --chown=nextjs:nodejs --from=builder /app/public ./standalone/public
COPY --chown=nextjs:nodejs --from=builder /app/.next/static ./standalone/.next/static
COPY --chown=nextjs:nodejs --from=builder /app/package.json ./standalone/package.json

WORKDIR /home/app/standalone

USER nextjs

EXPOSE 3000

CMD ["node", "server.js"]
