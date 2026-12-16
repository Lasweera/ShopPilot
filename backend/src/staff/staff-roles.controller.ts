import { BadRequestException, Body, Controller, Delete, Get, Param, Patch, Post, UseGuards } from '@nestjs/common';
import { IsBoolean, IsIn, IsInt, IsNotEmpty, IsOptional, IsString, Max, MaxLength, Min } from 'class-validator';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { Roles } from '../auth/decorators/roles.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { audit } from '../common/audit';
import { PrismaService } from '../prisma/prisma.service';

class StaffRoleDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(40)
  name: string;

  // What it is built on. Owners and admins are never made this way.
  @IsIn(['MANAGER', 'CASHIER', 'INVENTORY', 'ACCOUNTANT'])
  baseRole: 'MANAGER' | 'CASHIER' | 'INVENTORY' | 'ACCOUNTANT';

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(100)
  maxDiscountPercent?: number;

  @IsOptional()
  @IsBoolean()
  canRefund?: boolean;

  @IsOptional()
  @IsBoolean()
  canSellOnCredit?: boolean;

  @IsOptional()
  @IsBoolean()
  canAddCustomItem?: boolean;

  @IsOptional()
  @IsBoolean()
  canOverridePrice?: boolean;
}

@UseGuards(JwtAuthGuard, RolesGuard)
@Controller('staff-roles')
export class StaffRolesController {
  constructor(private db: PrismaService) {}

  @Get()
  async list(@CurrentUser() u: AuthUser) {
    const rows = await this.db.staffRole.findMany({ where: { businessId: u.businessId }, orderBy: { name: 'asc' }, include: { _count: { select: { users: true } } } });
    return rows.map(({ _count, ...r }) => ({ ...r, people: _count.users }));
  }

  @Post()
  @Roles('OWNER', 'ADMIN')
  async create(@CurrentUser() u: AuthUser, @Body() dto: StaffRoleDto) {
    const taken = await this.db.staffRole.findFirst({ where: { businessId: u.businessId, name: { equals: dto.name.trim(), mode: 'insensitive' } } });
    if (taken) throw new BadRequestException('A role with that name already exists');
    const row = await this.db.staffRole.create({ data: { ...dto, name: dto.name.trim(), businessId: u.businessId } });
    await audit(this.db, u, 'STAFF_ROLE', `Made the role ${row.name}`, row.id);
    return row;
  }

  @Patch(':id')
  @Roles('OWNER', 'ADMIN')
  async update(@CurrentUser() u: AuthUser, @Param('id') id: string, @Body() dto: StaffRoleDto) {
    const found = await this.db.staffRole.findFirst({ where: { id, businessId: u.businessId } });
    if (!found) throw new BadRequestException('Role not found');
    const clash = await this.db.staffRole.findFirst({ where: { businessId: u.businessId, id: { not: id }, name: { equals: dto.name.trim(), mode: 'insensitive' } } });
    if (clash) throw new BadRequestException('A role with that name already exists');
    const row = await this.db.$transaction(async (tx) => {
      const updated = await tx.staffRole.update({ where: { id }, data: { ...dto, name: dto.name.trim() } });
      // People with this role follow it when what it is built on changes.
      await tx.user.updateMany({ where: { staffRoleId: id, role: { notIn: ['OWNER', 'ADMIN'] } }, data: { role: dto.baseRole } });
      return updated;
    });
    await audit(this.db, u, 'STAFF_ROLE', `Changed the role ${row.name}`, id);
    return row;
  }

  @Delete(':id')
  @Roles('OWNER', 'ADMIN')
  async remove(@CurrentUser() u: AuthUser, @Param('id') id: string) {
    const found = await this.db.staffRole.findFirst({ where: { id, businessId: u.businessId }, include: { _count: { select: { users: true } } } });
    if (!found) throw new BadRequestException('Role not found');
    if (found._count.users) throw new BadRequestException(`${found._count.users} person(s) still have this role. Give them another role first.`);
    await this.db.staffRole.delete({ where: { id } });
    await audit(this.db, u, 'STAFF_ROLE', `Removed the role ${found.name}`, id);
    return { removed: true };
  }
}
