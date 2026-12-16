import { ExecutionContext } from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';
import type { ThrottlerModuleOptions } from '@nestjs/throttler';

type Req = { ip?: string; originalUrl?: string; headers: Record<string, unknown>; rateSession?: string | null };

const jwt = new JwtService();

/** The signed-in session this request belongs to, or null. Only a token we signed counts, so it can't be made up. */
function sessionOf(req: Req): string | null {
  if (req.rateSession !== undefined) return req.rateSession;
  let sid: string | null = null;
  const header = String(req.headers.authorization ?? '');
  // Signing in and the admin area are always counted by address.
  if (header.startsWith('Bearer ') && !/^\/api\/v1\/(auth|admin)(\/|$)/i.test(req.originalUrl ?? '')) {
    try {
      sid = jwt.verify<{ sid?: string }>(header.slice(7), { secret: process.env.JWT_SECRET, algorithms: ['HS256'] }).sid ?? null;
    } catch {
      /* not ours, or expired */
    }
  }
  req.rateSession = sid;
  return sid;
}

const request = (ctx: ExecutionContext) => ctx.switchToHttp().getRequest<Req>();

/**
 * A shop's tills usually share one internet address, so signed-in requests are counted per session
 * (one till signed in = one session) and per route. Everything else is counted per address, and a higher ceiling
 * per address stops one place opening many sessions to get round the limit.
 */
export const rateLimits: ThrottlerModuleOptions = {
  // Off only in the automated tests, which sign in far more often than a person.
  skipIf: () => process.env.NODE_ENV === 'test',
  throttlers: [
    {
      ttl: 60_000,
      limit: (ctx) => (sessionOf(request(ctx)) ? 300 : 100),
      getTracker: (req) => {
        const sid = sessionOf(req as Req);
        return sid ? `session:${sid}` : String((req as Req).ip);
      },
    },
    {
      name: 'ip',
      ttl: 60_000,
      limit: () => Number(process.env.RATE_LIMIT_PER_IP) || 1500,
      getTracker: (req) => String((req as Req).ip),
      // One count for the address across every route; the default key is per route.
      generateKey: (_ctx, tracker, name) => `${name}:${tracker}`,
    },
  ],
};
