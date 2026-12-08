/**
 * Cloudflare Realtime (SFU + TURN) Service
 *
 * Free Tier: 1,000 GB/month shared SFU + TURN egress (~1.20M stereo 96 kbps minutes
 * or 2.12M–2.84M mono 32–48 kbps speech minutes), unlimited STUN, $0 ingress.
 */
import type { AudioBroadcastMode, EdgeEnv } from '../types.ts';

export interface IceServerConfig {
  urls: string | string[];
  username?: string;
  credential?: string;
}

export interface SfuSessionNegotiationResult {
  sessionId: string;
  sessionDescription: { type: 'answer' | 'offer'; sdp: string };
  iceServers: IceServerConfig[];
  opusMode: AudioBroadcastMode;
}

const DEFAULT_STUN_SERVERS: IceServerConfig[] = [
  { urls: 'stun:stun.cloudflare.com:3478' },
];

/**
 * Generates short-lived TURN credentials from Cloudflare Realtime TURN API.
 * Falls back cleanly to Cloudflare STUN if TURN secrets are not yet provisioned in dev.
 */
export async function issueCloudflareTurnCredentials(
  env: Pick<EdgeEnv, 'CF_TURN_KEY_ID' | 'CF_TURN_API_TOKEN'>,
  ttlSeconds = 14_400,
  fetchImpl: typeof fetch = fetch,
): Promise<IceServerConfig[]> {
  if (!env.CF_TURN_KEY_ID || !env.CF_TURN_API_TOKEN) {
    return DEFAULT_STUN_SERVERS;
  }

  const endpoint = `https://rtc.live.cloudflare.com/v1/turn/keys/${encodeURIComponent(
    env.CF_TURN_KEY_ID,
  )}/credentials/generate`;

  const res = await fetchImpl(endpoint, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${env.CF_TURN_API_TOKEN}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ ttl: Math.max(300, Math.min(86_400, ttlSeconds)) }),
    signal: AbortSignal.timeout(6_000),
  });

  if (!res.ok) {
    return DEFAULT_STUN_SERVERS;
  }

  const data = (await res.json()) as { iceServers?: IceServerConfig | IceServerConfig[] };
  if (!data.iceServers) return DEFAULT_STUN_SERVERS;
  return Array.isArray(data.iceServers) ? data.iceServers : [data.iceServers];
}

/**
 * Enforces Dual-Mode Opus + RED + In-band FEC parameters directly on SDP
 * before forwarding to Cloudflare Realtime SFU:
 *  - `speech_mono`: 32–48 kbps Mono, DTX=1, FEC=1, ptime=20
 *  - `dj_music_stereo`: 96–128 kbps Stereo, DTX=0, FEC=1, ptime=20
 */
export function tuneOpusSdpForBroadcastMode(sdp: string, mode: AudioBroadcastMode): string {
  const lines = sdp.split(/\r?\n/);
  let opusPayloadType: string | null = null;

  for (const line of lines) {
    const m = line.match(/^a=rtpmap:(\d+)\s+opus\/48000\/2/i);
    if (m) {
      opusPayloadType = m[1];
      break;
    }
  }
  if (!opusPayloadType) return sdp;

  const targetParams =
    mode === 'dj_music_stereo'
      ? 'minptime=10;ptime=20;useinbandfec=1;usedtx=0;stereo=1;sprop-stereo=1;maxaveragebitrate=128000;cbr=0'
      : 'minptime=10;ptime=20;useinbandfec=1;usedtx=1;stereo=0;sprop-stereo=0;maxaveragebitrate=48000';

  let fmtpUpdated = false;
  const out = lines.map((line) => {
    if (line.startsWith(`a=fmtp:${opusPayloadType} `)) {
      fmtpUpdated = true;
      return `a=fmtp:${opusPayloadType} ${targetParams}`;
    }
    return line;
  });

  if (!fmtpUpdated) {
    const rtpmapIdx = out.findIndex((l) => l.startsWith(`a=rtpmap:${opusPayloadType} `));
    if (rtpmapIdx >= 0) {
      out.splice(rtpmapIdx + 1, 0, `a=fmtp:${opusPayloadType} ${targetParams}`);
    }
  }
  return out.join('\r\n');
}

/**
 * Negotiates a WebRTC SFU session with Cloudflare Realtime Calls API.
 */
export async function createCloudflareSfuSession(
  env: Pick<
    EdgeEnv,
    'CF_CALLS_APP_ID' | 'CF_CALLS_APP_SECRET' | 'CF_TURN_KEY_ID' | 'CF_TURN_API_TOKEN'
  >,
  offerSdp: string,
  mode: AudioBroadcastMode,
  fetchImpl: typeof fetch = fetch,
): Promise<SfuSessionNegotiationResult> {
  const tunedOffer = tuneOpusSdpForBroadcastMode(offerSdp, mode);
  const iceServers = await issueCloudflareTurnCredentials(env, 14_400, fetchImpl);

  const url = `https://rtc.live.cloudflare.com/v1/apps/${encodeURIComponent(
    env.CF_CALLS_APP_ID,
  )}/sessions/new`;

  const res = await fetchImpl(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${env.CF_CALLS_APP_SECRET}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      sessionDescription: {
        type: 'offer',
        sdp: tunedOffer,
      },
    }),
    signal: AbortSignal.timeout(8_000),
  });

  if (!res.ok) {
    const errText = await res.text();
    throw new Error(`CLOUDFLARE_SFU_ERROR_${res.status}:${errText.slice(0, 200)}`);
  }

  const payload = (await res.json()) as {
    sessionId: string;
    sessionDescription: { type: 'answer' | 'offer'; sdp: string };
  };

  return {
    sessionId: payload.sessionId,
    sessionDescription: payload.sessionDescription,
    iceServers,
    opusMode: mode,
  };
}
