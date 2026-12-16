import { NestFactory } from '@nestjs/core';
import { ValidationPipe } from '@nestjs/common';
import helmet from 'helmet';
import { json, static as serveStatic } from 'express';
import { existsSync } from 'fs';
import { join } from 'path';
import { AppModule } from './app.module';
import { checkProductionConfig } from './config/production';
import { requestDevice } from './stock/movements';
import { monitor } from './monitoring/monitoring';
import { minimumAppVersion } from './common/app-version';
import type { NestExpressApplication } from '@nestjs/platform-express';

async function bootstrap() {
  checkProductionConfig();
  const app = await NestFactory.create(AppModule);
  const production = process.env.NODE_ENV === 'production';
  // Behind a host's load balancer the caller's address is in a header; trusting it makes rate limits and audit trails use the real one.
  (app as NestExpressApplication).set('trust proxy', process.env.TRUST_PROXY ? Number(process.env.TRUST_PROXY) || process.env.TRUST_PROXY : production ? 1 : false);
  // A backup being restored holds the whole shop.
  app.use('/api/v1/business/restore', json({ limit: '60mb' }));
  // Product imports and images are bigger than the default limit.
  (app as NestExpressApplication).useBodyParser('json', { limit: '5mb' });

  // Standard hardening headers - a cheap, well-established first layer
  // of defense (blocks MIME-sniffing, disables X-Powered-By, etc).
  app.use(helmet());
  app.use(monitor());

  // Every answer says what time the server thinks it is, so a device can tell when its own clock is wrong.
  app.use((_req: unknown, res: { setHeader: (k: string, v: string) => void }, next: () => void) => {
    res.setHeader('X-Server-Time', String(Date.now()));
    next();
  });

  // An app too old for this server is told to update. Its queued work stays on the device until it has.
  app.use(minimumAppVersion(process.env.MIN_APP_VERSION));

  app.use((req: { headers: Record<string, unknown> }, _res: unknown, next: () => void) => requestDevice.run(String(req.headers['x-device-id'] ?? '').slice(0, 64) || undefined, next));

  app.useGlobalPipes(
    new ValidationPipe({
      whitelist: true,
      transform: true,
    }),
  );

  // The phone and desktop apps are not browsers and need none of this. Production allows only the addresses listed.
  const origins = (process.env.CORS_ORIGINS ?? '').split(',').map((o) => o.trim()).filter(Boolean);
  app.enableCors({ origin: origins.length ? origins : !production, exposedHeaders: ['X-Server-Time'] });

  // The Super Admin panel: plain files, its own address, no shop access.
  // The panel (React, built with `npm run build` in web/admin-panel) lives in the repository's web/ folder. ADMIN_PANEL_DIR points elsewhere, for a server deployed without it.
  const panel = [process.env.ADMIN_PANEL_DIR, join(__dirname, '..', '..', 'web', 'admin-panel', 'dist')].find((d) => d && existsSync(join(d, 'index.html')));
  if (panel) app.use('/admin-panel', serveStatic(panel, { setHeaders: (res) => res.setHeader('Cache-Control', 'no-cache') }));
  else console.warn('[config] The admin panel files were not found (web/admin-panel/dist: run `npm run build` there): /admin-panel/ is not served. Set ADMIN_PANEL_DIR to enable it.');
  app.setGlobalPrefix('api/v1');

  const port = process.env.PORT ?? 3000;
  await app.listen(port);
  console.log(`ShopPilot API running on http://localhost:${port}/api/v1`);
}
bootstrap();
