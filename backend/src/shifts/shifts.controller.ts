import { Body, Controller, Get, Param, Post, UseGuards } from '@nestjs/common';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { Roles } from '../auth/decorators/roles.decorator';
import { ShiftsService } from './shifts.service';
import { CashMovementDto, CloseShiftDto, OpenShiftDto, ReviewShiftDto } from './shifts.dto';

@UseGuards(JwtAuthGuard, RolesGuard)
@Controller('shifts')
export class ShiftsController {
  constructor(private shiftsService: ShiftsService) {}

  @Get()
  history(@CurrentUser() user: AuthUser) {
    return this.shiftsService.history(user);
  }

  @Get('current')
  current(@CurrentUser() user: AuthUser) {
    return this.shiftsService.current(user);
  }

  @Post('open')
  open(@CurrentUser() user: AuthUser, @Body() dto: OpenShiftDto) {
    return this.shiftsService.open(user, dto);
  }

  @Post('cash')
  move(@CurrentUser() user: AuthUser, @Body() dto: CashMovementDto) {
    return this.shiftsService.move(user, dto);
  }

  @Post(':id/review')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  review(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: ReviewShiftDto) {
    return this.shiftsService.review(user, id, dto);
  }

  @Post('close')
  close(@CurrentUser() user: AuthUser, @Body() dto: CloseShiftDto) {
    return this.shiftsService.close(user, dto);
  }
}
