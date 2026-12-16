import { Body, Controller, Get, Module, Param, Post, UseGuards } from '@nestjs/common';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { Roles } from '../auth/decorators/roles.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { OrdersModule } from '../orders/orders.module';
import { CancelDto, CollectDto, CreateSpecialOrderDto, DepositDto, StatusDto } from './special-orders.dto';
import { SpecialOrdersService } from './special-orders.service';

// Whoever serves customers can take and hand over their orders.
@UseGuards(JwtAuthGuard, RolesGuard)
@Roles('OWNER', 'ADMIN', 'MANAGER', 'CASHIER')
@Controller('special-orders')
class SpecialOrdersController {
  constructor(private specialOrders: SpecialOrdersService) {}

  @Get()
  list(@CurrentUser() user: AuthUser) {
    return this.specialOrders.list(user.businessId);
  }

  @Get('reserved')
  reserved(@CurrentUser() user: AuthUser) {
    return this.specialOrders.reserved(user.businessId);
  }

  @Post()
  create(@CurrentUser() user: AuthUser, @Body() dto: CreateSpecialOrderDto) {
    return this.specialOrders.create(user, dto);
  }

  @Post(':id/deposit')
  deposit(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: DepositDto) {
    return this.specialOrders.deposit(user, id, dto);
  }

  @Post(':id/status')
  status(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: StatusDto) {
    return this.specialOrders.setStatus(user.businessId, id, dto);
  }

  @Post(':id/collect')
  collect(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: CollectDto) {
    return this.specialOrders.collect(user, id, dto);
  }

  @Post(':id/cancel')
  cancel(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: CancelDto) {
    return this.specialOrders.cancel(user, id, dto);
  }
}

@Module({
  imports: [OrdersModule],
  controllers: [SpecialOrdersController],
  providers: [SpecialOrdersService],
})
export class SpecialOrdersModule {}
