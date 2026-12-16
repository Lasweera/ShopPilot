import { Controller, Get, Module, Query, UseGuards } from '@nestjs/common';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { Roles } from '../auth/decorators/roles.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { PrismaService } from '../prisma/prisma.service';

@UseGuards(JwtAuthGuard, RolesGuard)
@Roles('OWNER', 'ADMIN')
@Controller('audit')
export class AuditController {
  constructor(private prisma: PrismaService) {}

  @Get()
  async list(@CurrentUser() user: AuthUser, @Query('before') before?: string) {
    const rows = await this.prisma.auditLog.findMany({
      where: { businessId: user.businessId, ...(before ? { createdAt: { lt: new Date(before) } } : {}) },
      include: { user: { select: { name: true } } },
      orderBy: { createdAt: 'desc' },
      take: 100,
    });
    return rows.map(({ user: who, ...row }) => ({ ...row, userName: who?.name ?? null }));
  }
}

@Module({ controllers: [AuditController] })
export class AuditModule {}
