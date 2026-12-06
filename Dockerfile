# DNK Radio — production image (API + Flutter web + gift media in one container)
#
# ## Why the Dockerfile lives at the repo ROOT
#
# The app serves three things from one origin: the REST/Socket.IO API, the Flutter
# web build, and the gift video files. Copying `apps/mobile/build/web` and
# `gift-assets/` into the image requires a build context that contains them, so
# the context is the repository root, not `backend/`.
#
# A single origin also removes CORS from the picture entirely, which is one less
# class of production bug.
#
# ## Hardening decisions
#
#  * Runs as a **non-root** user. A container that never had root cannot be
#    escalated into one by a compromised dependency.
#  * `dumb-init` as PID 1 reaps zombies and forwards SIGTERM, so the graceful
#    shutdown path (drain sockets, flush the ledger) actually runs on redeploy.
#  * `npm ci --omit=dev --ignore-scripts`: no dev tooling in the image, and no
#    install-time code execution from a compromised transitive dependency.
#  * `HEALTHCHECK` calls the real readiness endpoint, so a container that boots
#    but cannot reach its database is reported unhealthy instead of "running".
FROM node:24-alpine

RUN apk add --no-cache openssl dumb-init

WORKDIR /app

# ---- dependency layer (cached unless package files change)
COPY backend/package.json backend/package-lock.json* ./
RUN npm ci --omit=dev --ignore-scripts && npm cache clean --force

# ---- application source
COPY backend/src ./src

# ---- static assets served by the app
# The Flutter web build is produced by `flutter build web` (see docs/DEPLOY_PUBLIC.md).
# When it is absent the COPY is a no-op and the container serves API only.
# Web bundle. It lives at /web-dist rather than under apps/mobile/build/,
# because .gitignore ignores apps/mobile/build/ as a whole and a `!` exception
# cannot re-include a path whose parent directory is excluded. Build contexts
# are produced from git, so a COPY from the ignored path fails with not-found
# no matter what the exception says. A top-level directory is visible to both.
COPY web-dist ./web
COPY gift-assets ./gift-assets
COPY apps/admin-portal/index.html apps/admin-portal/styles.css ./admin-portal/
COPY apps/admin-portal/src ./admin-portal/src

# ---- unprivileged runtime + immutable read-only application code
RUN find /app/web -type f \( -name "*.zip" -o -name "*.map" -o -name "*.bak" -o -name "*.sql" -o -name ".env*" \) -delete \
 && addgroup -S dnk \
 && adduser -S dnk -G dnk \
 && mkdir -p /app/data /app/uploads \
 && chown -R root:root /app/src /app/web /app/gift-assets /app/admin-portal /app/node_modules \
 && chmod -R a-w /app/src /app/web /app/gift-assets /app/admin-portal /app/node_modules \
 && chown -R dnk:dnk /app/data /app/uploads \
 && chmod 700 /app/data /app/uploads

USER dnk

ENV NODE_ENV=production
ENV PORT=8080
ENV HOST=0.0.0.0
ENV SERVE_WEB=true
ENV SERVE_WEB_DIR=/app/web
ENV GIFT_ASSETS_DIR=/app/gift-assets
ENV ADMIN_PORTAL_DIR=/app/admin-portal

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=45s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:'+(process.env.PORT||8080)+'/api/v1/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"

ENTRYPOINT ["dumb-init", "--"]
CMD ["node", "src/main.ts"]