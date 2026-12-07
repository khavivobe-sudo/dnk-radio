/** System endpoints: health, server time, app config, legal disclaimer + presence. */
import { Router } from 'express';
import { APP_VERSION_CONST } from '../config.ts';
import { dbHealth } from '../db/index.ts';
import { nowMs, uptimeSec } from '../lib/clock.ts';
import { getAppConfig, getDisclaimer } from '../services/legal.ts';
import { buildPresenceSummary, buildRoomNow } from '../services/presence.ts';
import { h, type RouteDeps } from './helpers.ts';

export function createSystemRouter(deps: RouteDeps): Router {
  const router = Router();

  router.get(
    '/health',
    h(async (_req, res) => {
      const ok = await dbHealth(deps.db);
      res.status(ok ? 200 : 503).json({ ok, version: APP_VERSION_CONST, uptimeSec: uptimeSec(), db: deps.db.driver });
    }),
  );

  router.get('/time', (_req, res) => {
    res.json({ serverTimeMs: nowMs() });
  });

  router.get(
    '/config',
    h(async (_req, res) => {
      const appConfig = await getAppConfig(deps.db);
      res.json({ ...appConfig, demoTopupEnabled: deps.config.enableDemoTopup });
    }),
  );

  router.get('/legal/disclaimer', (_req, res) => {
    res.json(getDisclaimer());
  });

  // REAL presence summary (in-memory registry + live rooms); auth optional.
  router.get(
    '/presence',
    h(async (_req, res) => {
      res.json(await buildPresenceSummary(deps.db));
    }),
  );

  // Courtyard activity ticker: last <=10 real events (gift / room start / join).
  router.get(
    '/rooms/now',
    h(async (_req, res) => {
      res.json(await buildRoomNow(deps.db));
    }),
  );

  return router;
}
