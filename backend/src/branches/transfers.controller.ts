import { Body, Controller, Get, Param, Post, UseGuards } from '@nestjs/common';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { Roles } from '../auth/decorators/roles.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { ReceiveTransferDto, SendTransferDto } from './transfers.dto';
import { TransfersService } from './transfers.service';

@UseGuards(JwtAuthGuard, RolesGuard)
@Roles('OWNER', 'ADMIN', 'MANAGER', 'INVENTORY')
@Controller('transfers')
export class TransfersController {
  constructor(private transfers: TransfersService) {}

  @Get()
  list(@CurrentUser() user: AuthUser) {
    return this.transfers.list(user);
  }

  @Get('suggestions')
  suggestions(@CurrentUser() user: AuthUser) {
    return this.transfers.suggestions(user.businessId);
  }

  @Post()
  send(@CurrentUser() user: AuthUser, @Body() dto: SendTransferDto) {
    return this.transfers.send(user, dto);
  }

  @Post(':id/receive')
  receive(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: ReceiveTransferDto) {
    return this.transfers.receive(user, id, dto);
  }

  @Post(':id/cancel')
  cancel(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.transfers.cancel(user, id);
  }
}
