# DNK Radio backend — production image
#
# Design notes:
#  * node:24-alpine — the app uses native TS type-stripping, so no build step.
#  * Runs as a non-root user. A container that has never had root cannot be
#    escalated into one by a compromised dependency.
#  * `dumb-init` reaps zombies and forwards SIGTERM, which is what makes the
#    graceful-shutdown path (drain sockets, flush ledger) actually run on deploy.
#  * Gift assets and the Flutter web build are copied in, so one container serves
#    API + static + media with no external storage on the free tier.
FROM node:24-alpine

# System deps:
#   openssl  — pg/TLS
#   dumb-init — PID 1 signal handling
#   tini is skipped; dumb-init is smaller and does the same job here
RUN apk add --no-cache openssl dumb-init

WORKDIR /app

# Dependencies first, for layer caching. --omit=dev keeps dev tooling out of the
# shipped image; --ignore-scripts blocks install-time code execution from a
# compromised transitive dependency.
COPY package.json package-lock.json* ./
RUN npm ci --omit=dev --ignore-scripts && npm cache clean --force

# Application source
COPY src ./src
COPY scripts ./scripts 2>/dev/null || true

# Media the app serves itself. Present only when the build context includes it;
# a deployment that streams from object storage can skip these two COPYs.
COPY gift-assets ./gift-assets

# Flutter web build (API + web on one origin avoids CORS entirely).
COPY apps/mobile/build/web ./web

# Drop privileges. The runtime user owns nothing but its data dir.
RUN addgroup -S dnk && adduser -S dnk -G dnk \
 && mkdir -p /app/data /app/uploads \
 && chown -R dnk:dnk /app/data /app/uploads
USER dnk

ENV NODE_ENV=production
ENV PORT=8080
ENV HOST=0.0.0.0
# Serve the copied Flutter build at /
ENV SERVE_WEB_DIR=/app/web

EXPOSE 8080

# Healthcheck hits the real endpoint the platform uses, so a container that boots
# but cannot reach its database is reported unhealthy rather than "running".
HEALTHCHECK --interval=30s --timeout=5s --start-period=40s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:'+(process.env.PORT||8080)+'/api/v1/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"

ENTRYPOINT ["dumb-init", "--"]
CMD ["node", "src/main.ts"]