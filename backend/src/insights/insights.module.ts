import { Body, Controller, ForbiddenException, Get, Module, NotFoundException, Param, Post, Query, UseGuards } from '@nestjs/common';
import { Throttle } from '@nestjs/throttler';
import { IsIn, IsInt, IsNotEmpty, IsOptional, IsString, MaxLength } from 'class-validator';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { Roles } from '../auth/decorators/roles.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { PrismaService } from '../prisma/prisma.service';
import { aiReady } from './ai';
import { ask } from './assistant';
import { readInvoice, readReceipt } from './capture';
import { alerts, briefing, dayClose, expiryRisk, health, reorder, setup, slowStock, trail } from './insights';

class AskDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(500)
  question: string;

  @IsOptional()
  @IsInt()
  tzOffset?: number;
}

class CaptureDto {
  // About 3 MB of file.
  @IsString()
  @IsNotEmpty()
  @MaxLength(4_500_000)
  data: string;

  @IsIn(['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
  mediaType: string;
}

const num = (v: string | undefined, fallback: number, most: number) => {
  const n = Number(v);
  return Number.isFinite(n) && n > 0 ? Math.min(Math.floor(n), most) : fallback;
};
const offset = (v?: string) => Math.max(-840, Math.min(840, Number(v) || 0));

@UseGuards(JwtAuthGuard, RolesGuard)
@Roles('OWNER', 'ADMIN', 'MANAGER')
@Controller('insights')
export class InsightsController {
  constructor(private db: PrismaService) {}

  @Get('briefing')
  briefing(@CurrentUser() u: AuthUser, @Query('tzOffset') tz?: string) {
    return briefing(this.db, u.businessId, u.branchId, offset(tz));
  }

  @Get('reorder')
  reorder(@CurrentUser() u: AuthUser, @Query('cover') cover?: string) {
    return reorder(this.db, u.businessId, u.branchId, num(cover, 14, 90));
  }

  @Get('slow')
  slow(@CurrentUser() u: AuthUser, @Query('days') days?: string) {
    return slowStock(this.db, u.businessId, u.branchId, num(days, 60, 365));
  }

  @Get('expiry')
  expiry(@CurrentUser() u: AuthUser) {
    return expiryRisk(this.db, u.businessId, u.branchId);
  }

  @Get('alerts')
  alerts(@CurrentUser() u: AuthUser, @Query('days') days?: string) {
    return alerts(this.db, u.businessId, num(days, 7, 29));
  }

  @Get('health')
  health(@CurrentUser() u: AuthUser) {
    return health(this.db, u.businessId, u.branchId);
  }

  @Get('day-close')
  dayClose(@CurrentUser() u: AuthUser, @Query('tzOffset') tz?: string) {
    return dayClose(this.db, u.businessId, offset(tz));
  }

  @Get('setup')
  setup(@CurrentUser() u: AuthUser) {
    return setup(this.db, u.businessId);
  }

  @Get('items/:id/trail')
  @Roles('OWNER', 'ADMIN', 'MANAGER', 'INVENTORY')
  async trail(@CurrentUser() u: AuthUser, @Param('id') id: string, @Query('days') days?: string) {
    const item = await this.db.item.findFirst({ where: { id, businessId: u.businessId } });
    if (!item) throw new NotFoundException('Product not found');
    return trail(this.db, u.businessId, u.branchId, id, num(days, 30, 365));
  }

  @Throttle({ default: { limit: 20, ttl: 60_000 } })
  @Post('ask')
  async ask(@CurrentUser() u: AuthUser, @Body() dto: AskDto) {
    const ai = !!(await this.db.business.findUnique({ where: { id: u.businessId }, select: { aiFeatures: true } }))?.aiFeatures;
    return ask(this.db, u.businessId, u.branchId, dto.question, offset(String(dto.tzOffset ?? 0)), ai);
  }
}

@UseGuards(JwtAuthGuard, RolesGuard)
@Roles('OWNER', 'ADMIN', 'MANAGER')
@Controller('capture')
export class CaptureController {
  constructor(private db: PrismaService) {}

  private async allowed(u: AuthUser) {
    return !!(await this.db.business.findUnique({ where: { id: u.businessId }, select: { aiFeatures: true } }))?.aiFeatures;
  }

  private async mustBeOn(u: AuthUser) {
    if (!(await this.allowed(u))) throw new ForbiddenException('The AI helpers are switched off. An owner can turn them on in Settings.');
  }

  @Get()
  async status(@CurrentUser() u: AuthUser) {
    return { ready: aiReady() && (await this.allowed(u)) };
  }

  // Nothing is saved: the app shows what was read for a person to check.
  @Throttle({ default: { limit: 10, ttl: 60_000 } })
  @Post('invoice')
  async invoice(@CurrentUser() u: AuthUser, @Body() dto: CaptureDto) {
    await this.mustBeOn(u);
    return readInvoice(this.db, u.businessId, dto.data, dto.mediaType);
  }

  @Throttle({ default: { limit: 10, ttl: 60_000 } })
  @Post('receipt')
  async receipt(@CurrentUser() u: AuthUser, @Body() dto: CaptureDto) {
    await this.mustBeOn(u);
    const used = await this.db.expense.findMany({ where: { businessId: u.businessId }, distinct: ['category'], select: { category: true }, take: 30 });
    return readReceipt(dto.data, dto.mediaType, used.map((e) => e.category));
  }
}

@Module({ controllers: [InsightsController, CaptureController] })
export class InsightsModule {}
