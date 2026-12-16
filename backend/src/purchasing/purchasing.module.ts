import { Body, Controller, Get, Module, Param, Patch, Post, UseGuards } from '@nestjs/common';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { Roles } from '../auth/decorators/roles.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { PurchaseOrderDto, PurchaseReturnDto, SupplierPaymentDto } from './purchasing.dto';
import { PurchasingService } from './purchasing.service';

@UseGuards(JwtAuthGuard, RolesGuard)
@Roles('OWNER', 'ADMIN', 'MANAGER')
@Controller('purchasing')
export class PurchasingController {
  constructor(private purchasing: PurchasingService) {}

  @Get('orders')
  @Roles('OWNER', 'ADMIN', 'MANAGER', 'INVENTORY')
  orders(@CurrentUser() user: AuthUser) {
    return this.purchasing.orders(user.businessId);
  }

  @Post('orders')
  create(@CurrentUser() user: AuthUser, @Body() dto: PurchaseOrderDto) {
    return this.purchasing.saveOrder(user, dto);
  }

  @Patch('orders/:id')
  update(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: PurchaseOrderDto) {
    return this.purchasing.saveOrder(user, dto, id);
  }

  @Post('orders/:id/send')
  send(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.purchasing.setStatus(user, id, 'ORDERED');
  }

  @Post('orders/:id/cancel')
  cancel(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.purchasing.setStatus(user, id, 'CANCELLED');
  }

  @Get('overdue')
  overdue(@CurrentUser() user: AuthUser) {
    return this.purchasing.supplierOverdue(user.businessId);
  }

  @Get('payables')
  payables(@CurrentUser() user: AuthUser) {
    return this.purchasing.payables(user.businessId);
  }

  @Get('balances')
  balances(@CurrentUser() user: AuthUser) {
    return this.purchasing.supplierBalances(user.businessId);
  }

  @Get('suppliers/:id')
  account(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.purchasing.supplierAccount(user.businessId, id);
  }

  @Post('suppliers/:id/payments')
  pay(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: SupplierPaymentDto) {
    return this.purchasing.pay(user, id, dto);
  }

  @Post('returns')
  sendBack(@CurrentUser() user: AuthUser, @Body() dto: PurchaseReturnDto) {
    return this.purchasing.sendBack(user, dto);
  }

  @Get('costs/:itemId')
  costs(@CurrentUser() user: AuthUser, @Param('itemId') itemId: string) {
    return this.purchasing.costs(user.businessId, itemId);
  }
}

@Module({ controllers: [PurchasingController], providers: [PurchasingService] })
export class PurchasingModule {}
