import { bindings, defineConfig } from 'cf/config';

export default defineConfig({
  accountId: 'd1671bfae58af3cbdb5f5fc352d5b0ad',
  worker: {
    name: 'dnk-edge-shield',
    entrypoint: './src/index.ts',
    compatibilityDate: '2026-12-09',
    workersDev: false,
    observability: {
      enabled: true,
      redactQueryString: true,
      logs: {
        enabled: true,
        invocationLogs: true,
        persist: true,
      },
      traces: {
        enabled: true,
        persist: true,
      },
    },
    env: {
      ORIGIN_BASE_URL: bindings.text('https://dnk-api-production.up.railway.app'),
      ASSET_CACHE_EPOCH: bindings.text('v855-b93-fortress-r3'),
      EDGE_ORIGIN_SECRET: bindings.secret(),
    },
    domains: ['app.dunukha.store'],
  },
});
