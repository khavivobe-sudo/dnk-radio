/**
 * Server entrypoint: bootstrap (migrate → seed → listen) + graceful shutdown.
 *
 * ## Shutdown contract
 *
 * A container gets `SIGTERM`, then ~30 s later `SIGKILL`. Everything between
 * those two signals is this file's job:
 *
 *  1. flip readiness to 503 so the load balancer stops dispatching to us;
 *  2. stop accepting connections;
 *  3. let in-flight requests (and the current job run) finish, bounded by
 *     `SHUTDOWN_TIMEOUT_MS`;
 *  4. close WS → jobs → DB;
 *  5. exit 0 — or exit 1 after the force-exit backstop if a step hung.
 *
 * The actual sequence lives in `lib/shutdown.ts`; this file owns only the signal
 * wiring, the process exit codes and the hard backstop. The backstop is NOT left
 * to `runtime.shutdown` because a test embedding the runtime must never be able
 * to `process.exit` the runner from inside a library call.
 *
 * A second signal short-circuits to an immediate exit, which is what an operator
 * pressing Ctrl-C twice expects. That is safe because the first signal already
 * stopped accepting new work.
 */
import { createRuntime } from './app.ts';
import { getProdSecurityWarnings } from './config.ts';
import { logger } from './lib/logger.ts';
import { lifecycleSnapshot } from './lib/lifecycle.ts';
import { FORCE_EXIT_MS, SHUTDOWN_TIMEOUT_MS } from './lib/shutdown.ts';

async function main(): Promise<void> {
  const runtime = await createRuntime();
  const { config, server } = runtime;

  if (config.decree147DowngradedWarning) {
    logger.warn('decree147_enforcement_downgraded', {
      message:
        'WARNING: Decree 147 core UGC enforcement (DECREE147_ENFORCE) was auto-disabled in production because SMS_PROVIDER=none. Configure SMS_PROVIDER (twilio|esms) and set DECREE147_ENFORCE=true before public launch.',
      smsProvider: config.smsProvider,
      decree147Enforce: config.decree147Enforce,
    });
  }

  for (const warning of getProdSecurityWarnings(config)) {
    logger.warn('prod_security_config_warning', { message: warning });
  }

  await new Promise<void>((resolve, reject) => {
    server.once('error', reject);
    server.listen(config.port, config.host, () => {
      server.off('error', reject);
      resolve();
    });
  });

  logger.info('server_listening', {
    port: config.port,
    host: config.host,
    env: config.env,
    db: runtime.db.driver,
    publicBaseUrl: config.publicBaseUrl,
    wsPath: '/rt',
    devLogin: config.enableDevLogin,
    version: '1.0.0',
    health: ['/health/live', '/health/ready', '/health/deep'],
    metrics: process.env.METRICS_ENABLED === '1' ? '/metrics' : 'disabled',
    lifecycle: lifecycleSnapshot().state,
  });

  let signalCount = 0;
  let shuttingDown = false;

  const shutdown = async (signal: string): Promise<void> => {
    signalCount += 1;
    if (shuttingDown) {
      logger.warn('server_shutdown_second_signal', {
        signal,
        signals: signalCount,
        state: lifecycleSnapshot().state,
      });
      process.exit(1);
    }
    shuttingDown = true;

    // Hard backstop: if a step ignores its own budget the process exits rather
    // than hanging as a zombie the orchestrator has to SIGKILL.
    const force = setTimeout(() => {
      logger.error('server_shutdown_forced', { afterMs: FORCE_EXIT_MS, state: lifecycleSnapshot().state });
      process.exit(1);
    }, FORCE_EXIT_MS);
    force.unref();

    logger.info('server_shutdown_start', { signal, timeoutMs: SHUTDOWN_TIMEOUT_MS });
    try {
      await runtime.shutdown({ readinessDelayMs: 250, drainTimeoutMs: SHUTDOWN_TIMEOUT_MS, forceExitMs: 0 });
      logger.info('server_shutdown_complete', { state: lifecycleSnapshot().state });
      clearTimeout(force);
      process.exit(0);
    } catch (err) {
      logger.error('server_shutdown_failed', { error: err instanceof Error ? err.message : String(err) });
      clearTimeout(force);
      process.exit(1);
    }
  };

  process.on('SIGINT', () => void shutdown('SIGINT'));
  process.on('SIGTERM', () => void shutdown('SIGTERM'));
  process.on('uncaughtException', (err) => {
    logger.error('uncaught_exception', { error: err.message, stack: err.stack });
  });
  process.on('unhandledRejection', (reason) => {
    logger.error('unhandled_rejection', { reason: reason instanceof Error ? reason.message : String(reason) });
  });
}

main().catch((err) => {
  process.stderr.write(
    `${JSON.stringify({ ts: new Date().toISOString(), level: 'error', msg: 'server_boot_failed', error: err instanceof Error ? err.stack ?? err.message : String(err) })}\n`,
  );
  process.exit(1);
});
