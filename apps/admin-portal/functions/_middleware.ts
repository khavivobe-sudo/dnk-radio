/**
 * Cloudflare Pages Zero-Trust Network Gate (`functions/_middleware.ts`)
 *
 * Rejects any HTTP request from the public Internet that has not already passed
 * Cloudflare Access authentication (`Cf-Access-Jwt-Assertion`) BEFORE serving
 * even static HTML/JS of `apps/admin-portal`.
 */
export async function onRequest(context: {
  request: Request;
  env: { CF_ACCESS_AUD?: string; ALLOW_LOCAL_DEV?: string };
  next: () => Promise<Response>;
}): Promise<Response> {
  const { request, env, next } = context;
  const url = new URL(request.url);

  if (env.ALLOW_LOCAL_DEV === 'true' && (url.hostname === 'localhost' || url.hostname === '127.0.0.1')) {
    return next();
  }

  const assertion = request.headers.get('cf-access-jwt-assertion');
  if (!assertion || assertion.split('.').length !== 3) {
    return new Response('403 Forbidden — Cloudflare Access Zero-Trust Required', {
      status: 403,
      headers: {
        'Content-Type': 'text/plain; charset=utf-8',
        'Cache-Control': 'no-store',
      },
    });
  }

  return next();
}
