FROM node:22-alpine AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci

FROM node:22-alpine AS build
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY . .
# The API URL is baked into the client bundle at build time.
ARG NEXT_PUBLIC_API_BASE
ENV NEXT_PUBLIC_API_BASE=$NEXT_PUBLIC_API_BASE NEXT_TELEMETRY_DISABLED=1
RUN npm run build

FROM node:22-alpine AS run
WORKDIR /app
ENV NODE_ENV=production PORT=3000 HOSTNAME=0.0.0.0 NEXT_TELEMETRY_DISABLED=1
RUN addgroup -S veo && adduser -S veo -G veo
COPY --from=build --chown=veo:veo /app/.next/standalone ./
COPY --from=build --chown=veo:veo /app/.next/static ./.next/static
COPY --from=build --chown=veo:veo /app/public ./public
USER veo
EXPOSE 3000
CMD ["node", "server.js"]
