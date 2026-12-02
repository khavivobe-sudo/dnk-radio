# DNK Radio backend — Railway deployment
# Free tier: 512 MB RAM, 0.5 vCPU, 512 MB disk, auto-sleeps after 5 min idle
FROM node:24-alpine

WORKDIR /app

# Install system deps needed by pg (native bindings) and openssl
RUN apk add --no-cache openssl

# Copy package files first for layer caching
COPY package.json package-lock.json* ./
RUN npm ci --ignore-scripts

# Copy source
COPY . .

# Generate Prisma client (if used) — skip if not
RUN npm run build 2>/dev/null || true

EXPOSE 8080

ENV NODE_ENV=production
ENV PORT=8080
ENV HOST=0.0.0.0

CMD ["node", "src/main.ts"]