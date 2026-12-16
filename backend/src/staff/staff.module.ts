import { Module } from '@nestjs/common';
import { StaffController } from './staff.controller';
import { StaffRolesController } from './staff-roles.controller';
import { StaffService } from './staff.service';

@Module({
  controllers: [StaffController, StaffRolesController],
  providers: [StaffService],
})
export class StaffModule {}
