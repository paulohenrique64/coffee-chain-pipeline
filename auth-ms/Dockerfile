# syntax=docker/dockerfile:1
# ---------- build: dependências completas, prisma generate e nest build ----------
FROM node:22-alpine AS build
WORKDIR /app

COPY package.json package-lock.json ./
# npm ci: instala exatamente o que está no lockfile (build reproduzível)
RUN npm ci --legacy-peer-deps

COPY . .
# prisma.config.ts exige DATABASE_URL só para carregar a config; o generate não conecta no banco.
# A URL real é injetada em runtime (compose / K8s Secret / Nomad Variables).
RUN DATABASE_URL=postgresql://build:build@localhost:5432/build npx prisma generate \
 && npm run build \
 && npm prune --omit=dev --legacy-peer-deps

# ---------- runtime: só o necessário para migrate + seed + app, sem root ----------
FROM node:22-alpine
ENV NODE_ENV=production
WORKDIR /app

COPY --from=build --chown=node:node /app/package.json ./
COPY --from=build --chown=node:node /app/node_modules ./node_modules
COPY --from=build --chown=node:node /app/dist ./dist
COPY --from=build --chown=node:node /app/generated ./generated
COPY --from=build --chown=node:node /app/prisma ./prisma
COPY --from=build --chown=node:node /app/prisma.config.ts ./

USER 1000
EXPOSE 3333
CMD ["npm", "run", "start:migrate:prod"]
