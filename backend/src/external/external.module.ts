import { Body, CanActivate, Controller, Delete, ExecutionContext, Get, Injectable, Module, NotFoundException, Param, Post, Query, Req, UnauthorizedException, UseGuards } from '@nestjs/common';
import { IsNotEmpty, IsString, MaxLength } from 'class-validator';
import { createHash, randomBytes } from 'crypto';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { Roles } from '../auth/decorators/roles.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { audit } from '../common/audit';
import { qty } from '../common/money';
import { PrismaService } from '../prisma/prisma.service';

const hashOf = (key: string) => createHash('sha256').update(key).digest('hex');

class KeyDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(60)
  name: string;
}

@UseGuards(JwtAuthGuard, RolesGuard)
@Roles('OWNER')
@Controller('api-keys')
export class ApiKeysController {
  constructor(private prisma: PrismaService) {}

  @Get()
  list(@CurrentUser() user: AuthUser) {
    return this.prisma.apiKey.findMany({
      where: { businessId: user.businessId, revokedAt: null },
      select: { id: true, name: true, prefix: true, createdAt: true, lastUsedAt: true },
      orderBy: { createdAt: 'desc' },
    });
  }

  @Post()
  async create(@CurrentUser() user: AuthUser, @Body() dto: KeyDto) {
    const key = 'xp_' + randomBytes(24).toString('base64url');
    const saved = await this.prisma.apiKey.create({
      data: { businessId: user.businessId, name: dto.name, prefix: key.slice(0, 7), hash: hashOf(key) },
    });
    await audit(this.prisma, user, 'API_KEY', `Created API key ${dto.name}`, saved.id);
    // Shown this once; only its fingerprint is kept.
    return { id: saved.id, name: saved.name, key };
  }

  @Delete(':id')
  async revoke(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    const done = await this.prisma.apiKey.updateMany({ where: { id, businessId: user.businessId }, data: { revokedAt: new Date() } });
    if (done.count === 0) throw new NotFoundException('Key not found');
    await audit(this.prisma, user, 'API_KEY', 'Revoked an API key', id);
    return { success: true };
  }
}

@Injectable()
export class ApiKeyGuard implements CanActivate {
  constructor(private prisma: PrismaService) {}

  async canActivate(context: ExecutionContext) {
    const request = context.switchToHttp().getRequest();
    const key = String(request.headers['x-api-key'] ?? '');
    const found = key ? await this.prisma.apiKey.findUnique({ where: { hash: hashOf(key) } }) : null;
    if (!found || found.revokedAt) throw new UnauthorizedException('Unknown API key');
    await this.prisma.apiKey.update({ where: { id: found.id }, data: { lastUsedAt: new Date() } });
    request.businessId = found.businessId;
    return true;
  }
}

/** Read-only. Customer and staff details are deliberately not offered. */
@UseGuards(ApiKeyGuard)
@Controller('external/v1')
export class ExternalController {
  constructor(private prisma: PrismaService) {}

  @Get('products')
  async products(@Req() req: { businessId: string }) {
    const items = await this.prisma.item.findMany({
      where: { businessId: req.businessId, archivedAt: null },
      include: { inventory: { select: { stock: true } } },
      orderBy: { name: 'asc' },
    });
    return items.map((i) => ({
      id: i.id,
      name: i.name,
      category: i.category,
      brand: i.brand,
      sku: i.sku,
      barcode: i.barcode,
      unit: i.unit,
      price: Number(i.basePrice),
      stock: qty(i.inventory.reduce((n, b) => n + Number(b.stock), 0)),
    }));
  }

  /** Sales from `from` (ISO date), oldest first, 500 at a time. */
  @Get('sales')
  async sales(@Req() req: { businessId: string }, @Query('from') from?: string) {
    const since = from && !isNaN(Date.parse(from)) ? new Date(from) : new Date(Date.now() - 30 * 86400000);
    const sales = await this.prisma.sale.findMany({
      where: { businessId: req.businessId, createdAt: { gte: since } },
      include: { payments: true, order: { include: { items: { include: { item: { select: { name: true, sku: true } } } } } } },
      orderBy: { createdAt: 'asc' },
      take: 500,
    });
    return sales.map((s) => ({
      id: s.orderId,
      invoiceNumber: s.invoiceNumber,
      createdAt: s.createdAt,
      total: Number(s.total),
      tax: Number(s.tax),
      discount: Number(s.discount),
      lines: s.order.items.map((l) => ({ name: l.item?.name ?? l.name, sku: l.item?.sku ?? null, quantity: Number(l.quantity), total: Number(l.total) })),
      payments: s.payments.map((p) => ({ method: p.method, amount: Number(p.amount) })),
    }));
  }
}

@Module({ controllers: [ApiKeysController, ExternalController], providers: [ApiKeyGuard] })
export class ExternalModule {}
