import { BadRequestException, Body, Controller, Get, Module, NotFoundException, Param, Post, UseGuards } from '@nestjs/common';
import { ApprovalType } from '@prisma/client';
import { IsBoolean, IsIn, IsNotEmpty, IsNumber, IsString, MaxLength, Min } from 'class-validator';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { Roles } from '../auth/decorators/roles.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { audit } from '../common/audit';
import { PrismaService } from '../prisma/prisma.service';

class AskDto {
  @IsIn(['DISCOUNT', 'PRICE_OVERRIDE', 'CUSTOM_ITEM', 'CREDIT_SALE', 'REFUND'])
  type: ApprovalType;

  @IsNumber()
  @Min(0)
  amount: number;

  @IsString()
  @IsNotEmpty()
  @MaxLength(300)
  summary: string;
}

class DecideDto {
  @IsBoolean()
  approve: boolean;
}

@UseGuards(JwtAuthGuard, RolesGuard)
@Controller('approvals')
export class ApprovalsController {
  constructor(private prisma: PrismaService) {}

  @Post()
  async ask(@CurrentUser() user: AuthUser, @Body() dto: AskDto) {
    const me = await this.prisma.user.findUniqueOrThrow({ where: { id: user.userId }, select: { name: true } });
    return this.prisma.approvalRequest.create({
      data: { ...dto, businessId: user.businessId, requestedById: user.userId, requestedBy: me.name },
    });
  }

  @Get('pending')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  pending(@CurrentUser() user: AuthUser) {
    // Older requests have been given up on.
    return this.prisma.approvalRequest.findMany({
      where: { businessId: user.businessId, status: 'PENDING', createdAt: { gte: new Date(Date.now() - 30 * 60 * 1000) } },
      orderBy: { createdAt: 'asc' },
    });
  }

  @Get(':id')
  async one(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    const found = await this.prisma.approvalRequest.findFirst({ where: { id, businessId: user.businessId } });
    if (!found) throw new NotFoundException('Request not found');
    return found;
  }

  @Post(':id/decide')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  async decide(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: DecideDto) {
    const request = await this.one(user, id);
    const me = await this.prisma.user.findUniqueOrThrow({ where: { id: user.userId }, select: { name: true } });
    const done = await this.prisma.approvalRequest.updateMany({
      where: { id, status: 'PENDING' },
      data: { status: dto.approve ? 'APPROVED' : 'REJECTED', decidedBy: me.name, decidedAt: new Date() },
    });
    if (done.count === 0) throw new BadRequestException('Already answered');
    await audit(this.prisma, user, 'APPROVAL', `${dto.approve ? 'Approved' : 'Rejected'} for ${request.requestedBy}: ${request.summary}`, id);
    return this.one(user, id);
  }
}

@Module({ controllers: [ApprovalsController] })
export class ApprovalsModule {}
