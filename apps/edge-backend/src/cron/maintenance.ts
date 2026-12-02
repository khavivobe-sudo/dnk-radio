/**
 * Scheduled Edge Maintenance Jobs:
 *  1. Prevents Supabase Free Tier 7-day auto-pause via lightweight REST heartbeat.
 *  2. Purges expired 24-hour Mutual-Follow Moments (`moments_24h`) from DB & R2
 *     (belt-and-suspenders alongside Cloudflare R2 1-day Object Lifecycle Rule).
 */
import type { EdgeEnv } from '../types.ts';

export interface MaintenanceSummary {
  supabaseKeepAliveOk: boolean;
  expiredMomentsDeleted: number;
  executedAtIso: string;
}

export async function runScheduledEdgeMaintenance(
  env: Pick<
    EdgeEnv,
    'SUPABASE_URL' | 'SUPABASE_ANON_KEY' | 'SUPABASE_DB_REST_SERVICE_KEY' | 'MEDIA_BUCKET'
  >,
  fetchImpl: typeof fetch = fetch,
  nowMs = Date.now(),
): Promise<MaintenanceSummary> {
  let supabaseKeepAliveOk = false;
  let expiredMomentsDeleted = 0;

  if (env.SUPABASE_URL && env.SUPABASE_ANON_KEY) {
    // 1. Keep-alive probe against Supabase PostgREST so Free Tier never sleeps after 7 days
    const pingRes = await fetchImpl(
      `${env.SUPABASE_URL.replace(/\/+$/, '')}/rest/v1/teams?select=id&limit=1`,
      {
        method: 'GET',
        headers: {
          apikey: env.SUPABASE_ANON_KEY,
          Authorization: `Bearer ${env.SUPABASE_ANON_KEY}`,
        },
      },
    );
    supabaseKeepAliveOk = pingRes.ok;

    // 2. Delete expired 24h moments if service key is configured for cron cleanup
    if (env.SUPABASE_DB_REST_SERVICE_KEY) {
      const delRes = await fetchImpl(
        `${env.SUPABASE_URL.replace(/\/+$/, '')}/rest/v1/moments_24h?expires_at=lte.${nowMs}&select=id,r2_object_key`,
        {
          method: 'DELETE',
          headers: {
            apikey: env.SUPABASE_DB_REST_SERVICE_KEY,
            Authorization: `Bearer ${env.SUPABASE_DB_REST_SERVICE_KEY}`,
            Prefer: 'return=representation',
          },
        },
      );
      if (delRes.ok) {
        const rows = (await delRes.json()) as Array<{ id: string; r2_object_key?: string }>;
        expiredMomentsDeleted = rows.length;
        const keys = rows
          .map((r) => r.r2_object_key)
          .filter((k): k is string => typeof k === 'string' && k.startsWith('moments-24h/'));
        if (keys.length > 0 && env.MEDIA_BUCKET) {
          await env.MEDIA_BUCKET.delete(keys);
        }
      }
    }
  }

  return {
    supabaseKeepAliveOk,
    expiredMomentsDeleted,
    executedAtIso: new Date(nowMs).toISOString(),
  };
}
