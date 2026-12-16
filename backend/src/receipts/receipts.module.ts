import { BadRequestException, Controller, Get, Header, Module, NotFoundException, Param, Post, UseGuards } from '@nestjs/common';
import { randomBytes } from 'crypto';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { PrismaService } from '../prisma/prisma.service';

const esc = (s: unknown) => String(s ?? '').replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const money = (n: unknown) => Number(n).toFixed(2);
const date = (d: Date) => d.toISOString().slice(0, 10);

@UseGuards(JwtAuthGuard, RolesGuard)
@Controller('orders')
export class ShareReceiptController {
  constructor(private db: PrismaService) {}

  @Post(':id/share-link')
  async share(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    const sale = await this.db.sale.findFirst({ where: { orderId: id, businessId: user.businessId }, include: { business: true } });
    if (!sale) throw new NotFoundException('Sale not found');
    if (!sale.business.publicReceipts) throw new BadRequestException('Turn on receipt links under Settings, Receipt and checkout.');
    let token = sale.shareToken;
    if (!token) {
      token = randomBytes(18).toString('base64url');
      await this.db.sale.update({ where: { id: sale.id }, data: { shareToken: token } });
    }
    return { path: `/public/receipts/${token}` };
  }
}

/** No sign-in: the long random link is the key. Shows no names or contact details of anyone. */
@Controller('public/receipts')
export class PublicReceiptController {
  constructor(private db: PrismaService) {}

  @Get(':token')
  @Header('content-type', 'text/html; charset=utf-8')
  @Header('x-robots-tag', 'noindex')
  @Header('referrer-policy', 'no-referrer')
  async page(@Param('token') token: string) {
    const sale = await this.db.sale.findUnique({
      where: { shareToken: token },
      include: { business: true, returns: true, order: { include: { items: { include: { item: { select: { name: true, warrantyMonths: true } } } } } } },
    });
    if (!sale || !sale.business.publicReceipts) throw new NotFoundException('Receipt not found');
    const b = sale.business;
    const lines = sale.order.items.map((l) => {
      const months = l.item?.warrantyMonths;
      let warranty = '';
      if (months) {
        const until = new Date(sale.createdAt);
        until.setMonth(until.getMonth() + months);
        warranty = `<br><small>Warranty until ${date(until)}</small>`;
      }
      const serials = l.serials.length ? `<br><small>Serial ${esc(l.serials.join(', '))}</small>` : '';
      return `<tr><td>${esc(Number(l.quantity))} × ${esc(l.item?.name ?? l.name)}${serials}${warranty}</td><td>${money(l.total)}</td></tr>`;
    });
    const row = (label: string, value: unknown) => `<tr><td>${esc(label)}</td><td>${money(value)}</td></tr>`;
    const refunded = sale.returns.reduce((n, r) => n + Number(r.total), 0);
    return `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Receipt ${esc(sale.invoiceNumber)}</title>
<style>body{font:15px system-ui,sans-serif;background:#f8fafc;color:#0f172a;margin:0;padding:16px}main{max-width:420px;margin:auto;background:#fff;border:1px solid #e2e8f0;border-radius:12px;padding:20px}h1{font-size:18px;margin:0;text-align:center}p{text-align:center;color:#64748b;margin:2px 0}table{width:100%;border-collapse:collapse;margin-top:12px}td{padding:4px 0;vertical-align:top}td:last-child{text-align:right;white-space:nowrap;padding-left:12px}small{color:#64748b}tfoot tr:last-child{font-weight:600}</style></head><body><main>
<h1>${esc(b.name)}</h1><p>${esc(b.address)}</p><p>${esc(b.phone)}</p><p>${esc(b.receiptHeader)}</p><p>Receipt ${esc(sale.invoiceNumber)} · ${date(sale.createdAt)}</p>
<table><tbody>${lines.join('')}</tbody><tfoot>${Number(sale.discount) ? row('Discount', -Number(sale.discount)) : ''}${Number(sale.tax) ? row((sale.taxInclusive ? 'Includes ' : '') + b.taxName, sale.tax) : ''}${refunded ? row('Refunded', refunded) : ''}${row(`Total ${b.currencySymbol}`, sale.total)}</tfoot></table>
<p>${esc(b.receiptFooter)}</p></main></body></html>`;
  }
}

@Module({ controllers: [ShareReceiptController, PublicReceiptController] })
export class ReceiptsModule {}
