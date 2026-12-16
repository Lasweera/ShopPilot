import { UseInterceptors as Intercept } from '@nestjs/common';
import { BackgroundInterceptor } from '../jobs/jobs';
import { Body, Controller, Get, Post, Query, UseGuards } from '@nestjs/common';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import { Roles } from '../auth/decorators/roles.decorator';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { StockService } from './stock.service';
import { AdjustStockDto, StockCountDto } from './stock.dto';

@UseGuards(JwtAuthGuard, RolesGuard)
@Roles('OWNER', 'ADMIN', 'MANAGER', 'INVENTORY')
@Controller('stock')
export class StockController {
  constructor(private stockService: StockService) {}

  @Post('adjust')
  adjust(@CurrentUser() user: AuthUser, @Body() dto: AdjustStockDto) {
    return this.stockService.adjust(user, dto);
  }

  @Post('count')
  count(@CurrentUser() user: AuthUser, @Body() dto: StockCountDto) {
    return this.stockService.count(user, dto);
  }

  @Get('movements')
  @Intercept(BackgroundInterceptor)
  movements(@CurrentUser() user: AuthUser, @Query('itemId') itemId?: string, @Query('all') all?: string) {
    return this.stockService.movements(user.businessId, itemId, all === '1');
  }
}
