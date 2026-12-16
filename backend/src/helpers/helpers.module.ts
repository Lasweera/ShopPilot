import { Body, Controller, Delete, Get, Module, Param, Post, Query, UseGuards } from '@nestjs/common';
import { IsIn, IsNotEmpty, IsString, MaxLength } from 'class-validator';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { Roles } from '../auth/decorators/roles.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { audit } from '../common/audit';
import { money } from '../common/money';
import { PrismaService } from '../prisma/prisma.service';
import { PurchasingService } from '../purchasing/purchasing.service';
import { localDay } from '../insights/insights';

class ChecklistDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(120)
  text: string;

  @IsIn(['OPEN', 'CLOSE'])
  phase: 'OPEN' | 'CLOSE';
}

interface Check {
  key: string;
  label: string;
  detail: string;
  state: 'ok' | 'attention';
  /** Where the app should take the person to deal with it. */
  go?: string;
}

/** Plain facts to look at before the shop opens. Nothing here is advice or a guess. */
@UseGuards(JwtAuthGuard, RolesGuard)
@Controller('helpers')
class HelpersController {
  constructor(private db: PrismaService, private purchasing: PurchasingService) {}

  @Get('start-of-day')
  async start(@CurrentUser() u: AuthUser, @Query('tzOffset') tz?: string) {
    const { businessId } = u;
    const manager = ['OWNER', 'ADMIN', 'MANAGER'].includes(u.role);
    const offset = Number(tz) || 0;
    const today = localDay(offset);
    const soon = new Date(Date.now() + 7 * 86400000);
    const [payables, myShift, lastClosed, low, expiring, negative, ready, dueOrders, approvals, parked, transit, custom] = await Promise.all([
      manager ? this.purchasing.payables(businessId) : Promise.resolve(null),
      this.db.shift.findUnique({ where: { openKey: u.userId }, select: { id: true, openedAt: true } }),
      this.db.shift.findMany({ where: { businessId, closedAt: { not: null }, reviewedAt: null }, orderBy: { closedAt: 'desc' }, take: 20 }),
      this.db.inventory.groupBy({ by: ['itemId'], where: { businessId, branchId: u.branchId }, _sum: { stock: true }, having: { stock: { _sum: { gt: 0, lte: 10 } } } }),
      this.db.inventory.count({ where: { businessId, branchId: u.branchId, stock: { gt: 0 }, expireDate: { gte: new Date(), lte: soon } } }),
      this.db.inventory.count({ where: { businessId, branchId: u.branchId, stock: { lt: 0 } } }),
      this.db.specialOrder.count({ where: { businessId, status: 'READY' } }),
      this.db.specialOrder.count({ where: { businessId, status: { in: ['OPEN', 'ORDERED'] }, expectedAt: { lte: new Date(today.getTime() + 86400000) } } }),
      this.db.approvalRequest.count({ where: { businessId, status: 'PENDING' } }),
      this.db.order.count({ where: { businessId, status: 'OPEN', createdAt: { lt: today } } }),
      this.db.stockTransfer.count({ where: { businessId, status: 'SENT' } }),
      this.db.checklistItem.findMany({ where: { businessId }, orderBy: { createdAt: 'asc' } }),
    ]);
    const checks: Check[] = [
      myShift
        ? { key: 'shift', label: 'Your cash shift is open', detail: 'Float counted and recorded', state: 'ok' }
        : { key: 'shift', label: 'Open your cash shift', detail: 'Count the float in the drawer and start a shift', state: 'attention', go: 'shift' },
    ];
    if (manager) {
      const unexplained = lastClosed.filter((s) => s.countedCash !== null && s.expectedCash !== null && Math.abs(Number(s.countedCash) - Number(s.expectedCash)) > 0.005);
      checks.push(
        { key: 'shifts', label: 'Closed shifts are checked', detail: lastClosed.length ? `${lastClosed.length} not checked yet${unexplained.length ? `, ${unexplained.length} with a difference` : ''}` : 'All checked', state: lastClosed.length ? 'attention' : 'ok', go: 'shift' },
        { key: 'approvals', label: 'No approvals waiting', detail: `${approvals} waiting`, state: approvals ? 'attention' : 'ok', go: 'approvals' },
        { key: 'payables', label: 'Supplier invoices on time', detail: payables && (payables.overdue || payables.dueSoon) ? `${payables.overdue ? `${payables.overdue.toFixed(2)} overdue` : ''}${payables.overdue && payables.dueSoon ? ', ' : ''}${payables.dueSoon ? `${payables.dueSoon.toFixed(2)} due this week` : ''}` : 'Nothing overdue or due this week', state: payables && (payables.overdue || payables.dueSoon) ? 'attention' : 'ok', go: 'suppliers' },
        { key: 'transfers', label: 'No goods in transit', detail: `${transit} transfer(s) on the way`, state: transit ? 'attention' : 'ok', go: 'inventory' },
        { key: 'parked', label: 'No unfinished sales from earlier days', detail: `${parked} not checked out`, state: parked ? 'attention' : 'ok' },
      );
    }
    checks.push(
      { key: 'low', label: 'Low stock', detail: low.length ? `${low.length} product(s) at 10 or fewer` : 'Nothing is low', state: low.length ? 'attention' : 'ok', go: 'inventory' },
      { key: 'expiry', label: 'Expiring this week', detail: expiring ? `${expiring} batch(es)` : 'Nothing', state: expiring ? 'attention' : 'ok', go: 'inventory' },
      { key: 'negative', label: 'Stock to put right', detail: negative ? `${negative} batch(es) below zero: count them` : 'None below zero', state: negative ? 'attention' : 'ok', go: 'inventory' },
      { key: 'orders', label: 'Special orders', detail: `${ready} ready to collect, ${dueOrders} due today or late`, state: ready || dueOrders ? 'attention' : 'ok', go: 'specialOrders' },
    );
    return { date: today, checks, custom: custom.map((c) => ({ id: c.id, text: c.text, phase: c.phase })) };
  }

  @Post('checklist')
  @Roles('OWNER', 'ADMIN')
  async add(@CurrentUser() u: AuthUser, @Body() dto: ChecklistDto) {
    if ((await this.db.checklistItem.count({ where: { businessId: u.businessId } })) >= 30) return { error: 'Thirty lines is the most' };
    const row = await this.db.checklistItem.create({ data: { ...dto, businessId: u.businessId } });
    await audit(this.db, u, 'CHECKLIST', `Added "${dto.text}" to the ${dto.phase === 'OPEN' ? 'opening' : 'closing'} checklist`, row.id);
    return { id: row.id, text: row.text, phase: row.phase };
  }

  @Delete('checklist/:id')
  @Roles('OWNER', 'ADMIN')
  async remove(@CurrentUser() u: AuthUser, @Param('id') id: string) {
    const done = await this.db.checklistItem.deleteMany({ where: { id, businessId: u.businessId } });
    return { removed: money(done.count) };
  }
}

@Module({ controllers: [HelpersController], providers: [PurchasingService] })
export class HelpersModule {}
