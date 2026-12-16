import { Body, Controller, Get, Param, Post, UseGuards } from '@nestjs/common';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { ReturnsService } from './returns.service';
import { CreateReturnDto } from './returns.dto';

@UseGuards(JwtAuthGuard, RolesGuard)
@Controller('returns')
export class ReturnsController {
  constructor(private returnsService: ReturnsService) {}

  // Recent sales and what can still come back from each, so a till can take a return with no connection.
  @Get('recent')
  recent(@CurrentUser() user: AuthUser) {
    return this.returnsService.recent(user.businessId);
  }

  @Get('order/:orderId')
  forOrder(@CurrentUser() user: AuthUser, @Param('orderId') orderId: string) {
    return this.returnsService.forOrder(user.businessId, orderId);
  }

  @Post()
  create(@CurrentUser() user: AuthUser, @Body() dto: CreateReturnDto) {
    return this.returnsService.create(user, dto);
  }
}
