import { Body, Controller, Delete, Get, Patch, Post, UseGuards } from '@nestjs/common';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import { Roles } from '../auth/decorators/roles.decorator';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { BusinessService } from './business.service';
import { UpdateBusinessDto } from './dto';

// Any authenticated staff member can VIEW their business's branding
// (needed to show the logo in the drawer/receipts regardless of role),
// but only OWNER/ADMIN can change it.
@UseGuards(JwtAuthGuard, RolesGuard)
@Controller('business')
export class BusinessController {
  constructor(private businessService: BusinessService) {}

  @Get('me')
  me(@CurrentUser() user: AuthUser) {
    return this.businessService.me(user.businessId);
  }

  @Get('export')
  @Roles('OWNER')
  exportData(@CurrentUser() user: AuthUser) {
    return this.businessService.exportData(user.businessId, user.userId);
  }

  @Post('sample-data')
  @Roles('OWNER', 'ADMIN')
  addSamples(@CurrentUser() user: AuthUser) {
    return this.businessService.addSamples(user);
  }

  @Delete('sample-data')
  @Roles('OWNER', 'ADMIN')
  removeSamples(@CurrentUser() user: AuthUser) {
    return this.businessService.removeSamples(user);
  }

  @Post('export-encrypted')
  @Roles('OWNER')
  exportEncrypted(@CurrentUser() user: AuthUser, @Body() body: { passphrase?: string }) {
    return this.businessService.exportEncrypted(user, String(body?.passphrase ?? ''));
  }

  // The body is the backup file itself; restore() checks it.
  @Post('restore')
  @Roles('OWNER')
  restore(@CurrentUser() user: AuthUser, @Body() file: Record<string, unknown>) {
    return this.businessService.restore(user, file);
  }

  @Patch('me')
  @Roles('OWNER', 'ADMIN')
  update(@CurrentUser() user: AuthUser, @Body() dto: UpdateBusinessDto) {
    return this.businessService.update(user, dto);
  }
}
