import { Body, Controller, Delete, Get, Param, Patch, Post, UseGuards } from '@nestjs/common';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import { Roles } from '../auth/decorators/roles.decorator';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { StaffService } from './staff.service';
import { InviteStaffDto, UpdateStaffRoleDto } from './dto/staff.dto';

@UseGuards(JwtAuthGuard, RolesGuard)
@Controller('staff')
export class StaffController {
  constructor(private staffService: StaffService) {}

  @Get()
  findAll(@CurrentUser() user: AuthUser) {
    return this.staffService.findAll(user.businessId);
  }

  @Post('invite')
  @Roles('OWNER', 'ADMIN')
  invite(@CurrentUser() user: AuthUser, @Body() dto: InviteStaffDto) {
    return this.staffService.invite(user.businessId, user.userId, dto);
  }

  @Patch(':id/role')
  @Roles('OWNER', 'ADMIN')
  updateRole(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: UpdateStaffRoleDto) {
    return this.staffService.updateRole(user.businessId, id, dto, user);
  }

  @Patch(':id/deactivate')
  @Roles('OWNER', 'ADMIN')
  deactivate(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.staffService.setActive(user.businessId, id, false, user.userId, user);
  }

  @Patch(':id/activate')
  @Roles('OWNER', 'ADMIN')
  activate(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.staffService.setActive(user.businessId, id, true, user.userId, user);
  }

  @Delete(':id')
  @Roles('OWNER', 'ADMIN')
  remove(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.staffService.remove(user.businessId, id, user.userId);
  }
}
