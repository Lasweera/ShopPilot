import { Controller, Get, Query, UseGuards } from '@nestjs/common';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import { Roles } from '../auth/decorators/roles.decorator';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { ReportsService } from './reports.service';

@UseGuards(JwtAuthGuard, RolesGuard)
@Controller('reports')
export class ReportsController {
  constructor(private reportsService: ReportsService) {}

  @Get('sales-summary')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  salesSummary(@CurrentUser() user: AuthUser, @Query('from') from?: string, @Query('to') to?: string) {
    return this.reportsService.salesSummary(user.businessId, from, to);
  }

  @Get('valuation')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  valuation(@CurrentUser() user: AuthUser) {
    return this.reportsService.valuation(user.businessId, user.branchId);
  }

  @Get('analysis')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  analyse(@CurrentUser() user: AuthUser, @Query('from') from?: string, @Query('to') to?: string, @Query('tzOffset') tz?: string) {
    return this.reportsService.analyse(user.businessId, from, to, Number(tz) || 0);
  }

  @Get('balances')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  balances(@CurrentUser() user: AuthUser) {
    return this.reportsService.balances(user.businessId);
  }

  @Get('low-stock')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  lowStock(@CurrentUser() user: AuthUser, @Query('threshold') threshold?: string) {
    return this.reportsService.lowStock(user.businessId, threshold ? Number(threshold) : undefined, user.branchId);
  }

  @Get('expiring-soon')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  expiringSoon(@CurrentUser() user: AuthUser, @Query('days') days?: string) {
    return this.reportsService.expiringSoon(user.businessId, days ? Number(days) : undefined, user.branchId);
  }
}
