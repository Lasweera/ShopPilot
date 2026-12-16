import { Body, Controller, Get, Module, Param, Post, UseGuards } from '@nestjs/common';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { Roles } from '../auth/decorators/roles.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { ActivateDto, CreateOrderDto, SubmitPaymentDto } from './license.dto';
import { LicenseService } from './license.service';

@UseGuards(JwtAuthGuard, RolesGuard)
@Controller('license')
class LicenseController {
  constructor(private license: LicenseService) {}

  @Get('plans')
  plans() {
    return this.license.plans();
  }

  // Everyone signed in may see it, so staff can be told why the shop is locked.
  @Get('status')
  status(@CurrentUser() user: AuthUser) {
    return this.license.status(user.businessId);
  }

  @Post('orders')
  @Roles('OWNER')
  order(@CurrentUser() user: AuthUser, @Body() dto: CreateOrderDto) {
    return this.license.createOrder(user, dto.planCode);
  }

  @Post('orders/:id/payment')
  @Roles('OWNER')
  pay(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: SubmitPaymentDto) {
    return this.license.submitPayment(user, id, dto);
  }

  @Post('activate')
  @Roles('OWNER')
  activate(@CurrentUser() user: AuthUser, @Body() dto: ActivateDto) {
    return this.license.activate(user, dto);
  }

  @Post('devices/:id/release')
  @Roles('OWNER')
  release(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.license.releaseDevice(user, id);
  }
}

@Module({
  controllers: [LicenseController],
  providers: [LicenseService],
  exports: [LicenseService],
})
export class LicenseModule {}
