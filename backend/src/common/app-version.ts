type Req = { headers: Record<string, string | string[] | undefined> };
type Res = { status: (code: number) => { json: (body: unknown) => void } };

const parts = (v: string) => v.split('.').map((n) => parseInt(n, 10) || 0);

export function older(version: string, minimum: string): boolean {
  const a = parts(version), b = parts(minimum);
  for (let i = 0; i < 3; i++) {
    if ((a[i] ?? 0) !== (b[i] ?? 0)) return (a[i] ?? 0) < (b[i] ?? 0);
  }
  return false;
}

/**
 * Refuses requests from the shop app when it is older than MIN_APP_VERSION. Only the app sends a device id,
 * so the admin panel and public receipt links are untouched. An app from before versions were sent counts as 0.
 */
export function minimumAppVersion(minimum: string | undefined) {
  return (req: Req, res: Res, next: () => void) => {
    if (!minimum || !req.headers['x-device-id'] || !older(String(req.headers['x-app-version'] ?? '0'), minimum)) return next();
    res.status(426).json({ statusCode: 426, code: 'UPDATE_REQUIRED', message: `Please update ShopPilot to version ${minimum} or newer. Anything waiting to sync stays on this device.` });
  };
}
