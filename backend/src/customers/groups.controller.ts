import { Body, Controller, Delete, Get, NotFoundException, Param, Patch, Post, UseGuards } from '@nestjs/common';
import { IsBoolean, IsInt, IsNotEmpty, IsOptional, IsString, Max, MaxLength, Min } from 'class-validator';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { Roles } from '../auth/decorators/roles.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { PrismaService } from '../prisma/prisma.service';

class GroupDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(60)
  name: string;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(100)
  discountPercent?: number;

  @IsOptional()
  @IsBoolean()
  wholesale?: boolean;
}

@UseGuards(JwtAuthGuard, RolesGuard)
@Controller('customer-groups')
export class GroupsController {
  constructor(private prisma: PrismaService) {}

  @Get()
  list(@CurrentUser() user: AuthUser) {
    return this.prisma.customerGroup.findMany({ where: { businessId: user.businessId }, orderBy: { name: 'asc' } });
  }

  @Post()
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  create(@CurrentUser() user: AuthUser, @Body() dto: GroupDto) {
    return this.prisma.customerGroup.create({ data: { ...dto, businessId: user.businessId } });
  }

  @Patch(':id')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  async update(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: GroupDto) {
    await this.mine(user, id);
    return this.prisma.customerGroup.update({ where: { id }, data: dto });
  }

  @Delete(':id')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  async remove(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    await this.mine(user, id);
    await this.prisma.customerGroup.delete({ where: { id } });
    return { success: true };
  }

  private async mine(user: AuthUser, id: string) {
    const group = await this.prisma.customerGroup.findFirst({ where: { id, businessId: user.businessId } });
    if (!group) throw new NotFoundException('Group not found');
  }
}
