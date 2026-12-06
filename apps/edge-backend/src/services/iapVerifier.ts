/**
 * Server-Side IAP Receipt Verifier & Diamond/Star Unit Economics Calculator
 *
 * Security hardening:
 *  - NEVER trusts an unsigned/unverified Apple JWS payload! Requires a
 *    cryptographic signature verifier (`appleVerifySignature`) checking the
 *    Apple x5c certificate chain / App Store Server API signature BEFORE
 *    accepting any `JWSTransactionDecodedPayload`.
 *  - Requires authoritative Google Play Developer API confirmation (`googleVerifyFetch`).
 */

export interface DiamondPackageSpec {
  packageId: string;
  priceVnd: number;
  diamonds: number;
  appleProductId: string;
  googleProductId: string;
}

export const OFFICIAL_IAP_PACKAGES: readonly DiamondPackageSpec[] = Object.freeze([
  {
    packageId: 'pkg_20k',
    priceVnd: 20_000,
    diamonds: 135,
    appleProductId: 'app.dnkradio.diamonds.135',
    googleProductId: 'diamonds_135',
  },
  {
    packageId: 'pkg_100k',
    priceVnd: 100_000,
    diamonds: 700,
    appleProductId: 'app.dnkradio.diamonds.700',
    googleProductId: 'diamonds_700',
  },
  {
    packageId: 'pkg_500k',
    priceVnd: 500_000,
    diamonds: 3_600,
    appleProductId: 'app.dnkradio.diamonds.3600',
    googleProductId: 'diamonds_3600',
  },
  {
    packageId: 'pkg_2000k',
    priceVnd: 2_000_000,
    diamonds: 14_800,
    appleProductId: 'app.dnkradio.diamonds.14800',
    googleProductId: 'diamonds_14800',
  },
]);

export const STAR_CASHOUT_RATE_VND = 50;
export const MIN_CASHOUT_STARS = 20_000; // 20,000 Stars * 50 VND = 1,000,000 VND (~$40 threshold)

export interface UnitEconomicsBreakdown {
  grossVnd: number;
  storeCommissionBps: 1500 | 3000;
  storeFeeVnd: number;
  netAfterStoreVnd: number;
  diamondsIssued: number;
  maxDjPayoutVnd: number;
  platformRetainedVnd: number;
  platformNetMarginPct: number;
}

export function computePackageEconomics(
  grossVnd: number,
  diamondsIssued: number,
  smallBusiness15PctEnrolled = true,
): UnitEconomicsBreakdown {
  const storeCommissionBps: 1500 | 3000 = smallBusiness15PctEnrolled ? 1500 : 3000;
  const storeFeeVnd = Math.round((grossVnd * storeCommissionBps) / 10_000);
  const netAfterStoreVnd = grossVnd - storeFeeVnd;
  const maxDjPayoutVnd = diamondsIssued * STAR_CASHOUT_RATE_VND;
  const platformRetainedVnd = netAfterStoreVnd - maxDjPayoutVnd;
  const platformNetMarginPct =
    netAfterStoreVnd > 0
      ? Number(((platformRetainedVnd / netAfterStoreVnd) * 100).toFixed(1))
      : 0;

  return {
    grossVnd,
    storeCommissionBps,
    storeFeeVnd,
    netAfterStoreVnd,
    diamondsIssued,
    maxDjPayoutVnd,
    platformRetainedVnd,
    platformNetMarginPct,
  };
}

function decodeBase64UrlJson<T>(segment: string): T {
  const pad = '='.repeat((4 - (segment.length % 4)) % 4);
  const b64 = (segment + pad).replace(/-/g, '+').replace(/_/g, '/');
  const bytes = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
  return JSON.parse(new TextDecoder().decode(bytes)) as T;
}

export interface VerifiedIapPurchase {
  store: 'apple_app_store' | 'google_play';
  transactionId: string;
  productId: string;
  packageSpec: DiamondPackageSpec;
  economics: UnitEconomicsBreakdown;
}

/**
 * Cryptographically validates an Apple App Store Server API JWS
 * (`JWSTransactionDecodedPayload`) or Google Play purchase token against
 * official store verification before returning verified diamonds.
 */
export async function verifyStoreReceiptPayload(params: {
  store: 'apple_app_store' | 'google_play';
  signedTransactionJws?: string;
  googlePurchaseToken?: string;
  productId: string;
  expectedAppleBundleId: string;
  expectedGooglePackageName: string;
  deviceAttestationToken?: string;
  smallBusiness15Pct?: boolean;
  appleVerifySignature?: (signedJws: string) => Promise<boolean>;
  googleVerifyFetch?: (token: string, productId: string) => Promise<{ orderId: string; purchaseState: number; packageName: string }>;
}): Promise<VerifiedIapPurchase> {
  if (!params.deviceAttestationToken || params.deviceAttestationToken.trim().length < 16) {
    throw new Error('DEVICE_ATTESTATION_REQUIRED');
  }

  if (params.store === 'apple_app_store') {
    if (!params.signedTransactionJws) throw new Error('MISSING_APPLE_JWS');
    const parts = params.signedTransactionJws.split('.');
    if (parts.length !== 3) throw new Error('MALFORMED_APPLE_JWS');

    // Mandatory cryptographic signature check (prevents forged unsigned JWS diamond minting)
    if (!params.appleVerifySignature) {
      throw new Error('APPLE_JWS_VERIFIER_UNCONFIGURED');
    }
    const sigValid = await params.appleVerifySignature(params.signedTransactionJws).catch(() => false);
    if (!sigValid) {
      throw new Error('APPLE_JWS_INVALID_SIGNATURE');
    }

    const header = decodeBase64UrlJson<{ alg?: string }>(parts[0]);
    if (header.alg !== 'ES256') {
      throw new Error('APPLE_JWS_INVALID_ALG');
    }

    const payload = decodeBase64UrlJson<{
      transactionId?: string;
      bundleId?: string;
      productId?: string;
      revocationDate?: number;
    }>(parts[1]);

    if (payload.bundleId !== params.expectedAppleBundleId) {
      throw new Error('APPLE_BUNDLE_ID_MISMATCH');
    }
    if (payload.revocationDate) {
      throw new Error('APPLE_TRANSACTION_REVOKED');
    }
    const pkg = OFFICIAL_IAP_PACKAGES.find((p) => p.appleProductId === payload.productId);
    if (!pkg || pkg.appleProductId !== params.productId) {
      throw new Error('UNKNOWN_IAP_PRODUCT');
    }
    if (!payload.transactionId) {
      throw new Error('MISSING_TRANSACTION_ID');
    }

    return {
      store: 'apple_app_store',
      transactionId: payload.transactionId,
      productId: pkg.appleProductId,
      packageSpec: pkg,
      economics: computePackageEconomics(pkg.priceVnd, pkg.diamonds, params.smallBusiness15Pct ?? true),
    };
  }

  // Google Play Developer API verification
  if (!params.googlePurchaseToken) throw new Error('MISSING_GOOGLE_PURCHASE_TOKEN');
  const pkg = OFFICIAL_IAP_PACKAGES.find((p) => p.googleProductId === params.productId);
  if (!pkg) throw new Error('UNKNOWN_IAP_PRODUCT');

  if (!params.googleVerifyFetch) {
    throw new Error('GOOGLE_PLAY_VERIFIER_UNCONFIGURED');
  }
  const gp = await params.googleVerifyFetch(params.googlePurchaseToken, params.productId);
  if (gp.packageName !== params.expectedGooglePackageName) {
    throw new Error('GOOGLE_PACKAGE_NAME_MISMATCH');
  }
  if (gp.purchaseState !== 0) {
    throw new Error('GOOGLE_PURCHASE_NOT_COMPLETED');
  }

  return {
    store: 'google_play',
    transactionId: gp.orderId,
    productId: pkg.googleProductId,
    packageSpec: pkg,
    economics: computePackageEconomics(pkg.priceVnd, pkg.diamonds, params.smallBusiness15Pct ?? true),
  };
}
