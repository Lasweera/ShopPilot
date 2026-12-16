import { Controller, Get, Headers, NotFoundException, Header } from '@nestjs/common';
import { timingSafeEqual } from 'crypto';

const startedAt = Date.now();
const requests = new Map<string, number>(); // "2xx" -> count
const buckets = [0.1, 0.3, 1, 3, 10];
const within = buckets.map(() => 0);
let total = 0;
let seconds = 0;
let lastAlert = 0;

type Req = { method: string; path?: string; url: string };
type Res = { statusCode: number; once: (event: string, fn: () => void) => void };

/** Counts requests and how long they take, and reports server errors. Never looks at bodies, headers or query strings. */
export function monitor() {
  return (req: Req, res: Res, next: () => void) => {
    const from = process.hrtime.bigint();
    res.once('finish', () => {
      const took = Number(process.hrtime.bigint() - from) / 1e9;
      const kind = `${Math.floor(res.statusCode / 100)}xx`;
      requests.set(kind, (requests.get(kind) ?? 0) + 1);
      total++;
      seconds += took;
      buckets.forEach((b, i) => { if (took <= b) within[i]++; });
      if (res.statusCode >= 500) report(req.method, req.url.split('?')[0], res.statusCode);
    });
    next();
  };
}

/** Ids are taken out of the path, so an alert names the endpoint and not a shop's records. */
export const safePath = (path: string) => path.replace(/[0-9a-f]{8}-[0-9a-f-]{27}/gi, ':id').replace(/\/[A-Za-z0-9_-]{20,}/g, '/:token');

function report(method: string, path: string, status: number) {
  const line = { at: new Date().toISOString(), level: 'error', method, path: safePath(path), status };
  console.error(JSON.stringify(line));
  const hook = process.env.ERROR_WEBHOOK_URL;
  // One message a minute is enough to know something is wrong.
  if (!hook || Date.now() - lastAlert < 60_000) return;
  lastAlert = Date.now();
  void fetch(hook, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ text: `ShopPilot server error: ${line.status} on ${line.method} ${line.path}`, ...line }), signal: AbortSignal.timeout(5000) }).catch(() => {});
}

@Controller('metrics')
export class MetricsController {
  /** Prometheus text format. Off until METRICS_TOKEN is set, and then only for whoever holds it. */
  @Get()
  @Header('Content-Type', 'text/plain; version=0.0.4')
  read(@Headers('authorization') auth?: string) {
    const token = process.env.METRICS_TOKEN;
    const given = Buffer.from(auth ?? ''), wanted = Buffer.from(`Bearer ${token}`);
    if (!token || given.length !== wanted.length || !timingSafeEqual(given, wanted)) throw new NotFoundException();
    const out = ['# TYPE shoppilot_http_requests_total counter'];
    for (const [kind, n] of requests) out.push(`shoppilot_http_requests_total{status="${kind}"} ${n}`);
    out.push('# TYPE shoppilot_http_request_duration_seconds histogram');
    buckets.forEach((b, i) => out.push(`shoppilot_http_request_duration_seconds_bucket{le="${b}"} ${within[i]}`));
    out.push(`shoppilot_http_request_duration_seconds_bucket{le="+Inf"} ${total}`, `shoppilot_http_request_duration_seconds_sum ${seconds.toFixed(3)}`, `shoppilot_http_request_duration_seconds_count ${total}`);
    out.push('# TYPE process_resident_memory_bytes gauge', `process_resident_memory_bytes ${process.memoryUsage().rss}`);
    out.push('# TYPE process_uptime_seconds gauge', `process_uptime_seconds ${Math.round((Date.now() - startedAt) / 1000)}`);
    return out.join('\n') + '\n';
  }
}
