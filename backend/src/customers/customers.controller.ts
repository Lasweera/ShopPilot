import { UseInterceptors as Intercept } from '@nestjs/common';
import { BackgroundInterceptor } from '../jobs/jobs';
import { Body, Controller, Get, Param, Patch, Post, UseGuards } from '@nestjs/common';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { CustomersService } from './customers.service';
import { Roles } from '../auth/decorators/roles.decorator';
import { CreateCustomerDto, CustomerPaymentDto, ImportCustomersDto, UpdateCustomerDto } from './customers.dto';

// Cashiers serve customers, so every role can add them and take repayments.
@UseGuards(JwtAuthGuard, RolesGuard)
@Controller('customers')
export class CustomersController {
  constructor(private customersService: CustomersService) {}

  @Post()
  create(@CurrentUser() user: AuthUser, @Body() dto: CreateCustomerDto) {
    return this.customersService.create(user, dto);
  }

  @Post('import')
  @Intercept(BackgroundInterceptor)
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  import(@CurrentUser() user: AuthUser, @Body() dto: ImportCustomersDto) {
    return this.customersService.import(user, dto);
  }

  @Get()
  findAll(@CurrentUser() user: AuthUser) {
    return this.customersService.findAll(user.businessId);
  }

  @Get(':id')
  findOne(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.customersService.findOne(user.businessId, id);
  }

  @Patch(':id')
  update(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: UpdateCustomerDto) {
    return this.customersService.update(user, id, dto);
  }

  @Post(':id/payments')
  pay(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: CustomerPaymentDto) {
    return this.customersService.pay(user, id, dto);
  }
}
