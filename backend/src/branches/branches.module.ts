import { assertRoom } from '../license/limits';
import { BadRequestException, Body, Controller, Get, Module, NotFoundException, Param, Patch, Post, UseGuards } from '@nestjs/common';
import { IsBoolean, IsNotEmpty, IsNumber, IsOptional, IsString, Max, MaxLength, Min } from 'class-validator';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { Roles } from '../auth/decorators/roles.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { audit } from '../common/audit';
import { PrismaService } from '../prisma/prisma.service';
import { TransfersController } from './transfers.controller';
import { TransfersService } from './transfers.service';

class BranchDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(60)
  name: string;

  @IsOptional()
  @IsString()
  @MaxLength(200)
  address?: string;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0)
  @Max(1000000)
  transferCost?: number;
}

class DeviceDto {
  @IsOptional()
  @IsString()
  @IsNotEmpty()
  @MaxLength(60)
  name?: string;

  // "" moves it to the main shop.
  @IsOptional()
  @IsString()
  branchId?: string;

  @IsOptional()
  @IsBoolean()
  blocked?: boolean;
}

@UseGuards(JwtAuthGuard, RolesGuard)
@Controller('branches')
export class BranchesController {
  constructor(private prisma: PrismaService) {}

  @Get()
  async list(@CurrentUser() user: AuthUser) {
    const branches = await this.prisma.branch.findMany({ where: { businessId: user.businessId }, orderBy: { name: 'asc' } });
    return { current: user.branchId, branches: [{ id: '', name: 'Main shop', address: null }, ...branches] };
  }

  @Post()
  @Roles('OWNER', 'ADMIN')
  async create(@CurrentUser() user: AuthUser, @Body() dto: BranchDto) {
    await assertRoom(this.prisma, user.businessId, 'branches');
    const branch = await this.prisma.branch.create({ data: { ...dto, businessId: user.businessId } });
    await audit(this.prisma, user, 'BRANCH', `Added branch ${dto.name}`, branch.id);
    return branch;
  }

  @Patch(':id')
  @Roles('OWNER', 'ADMIN')
  async update(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: BranchDto) {
    const done = await this.prisma.branch.updateMany({ where: { id, businessId: user.businessId }, data: dto });
    if (done.count === 0) throw new NotFoundException('Branch not found');
    return { success: true };
  }
}

@UseGuards(JwtAuthGuard, RolesGuard)
@Roles('OWNER', 'ADMIN')
@Controller('devices')
export class DevicesController {
  constructor(private prisma: PrismaService) {}

  @Get()
  async list(@CurrentUser() user: AuthUser) {
    const devices = await this.prisma.device.findMany({ where: { businessId: user.businessId }, orderBy: { lastSeenAt: 'desc' } });
    return devices.map((d) => ({ ...d, current: d.id === user.deviceId }));
  }

  @Patch(':id')
  async update(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: DeviceDto) {
    const where = { businessId_id: { businessId: user.businessId, id } };
    const device = await this.prisma.device.findUnique({ where });
    if (!device) throw new NotFoundException('Device not found');
    if (dto.blocked && id === user.deviceId) throw new BadRequestException('You cannot block the device you are using');
    if (dto.branchId && !(await this.prisma.branch.findFirst({ where: { id: dto.branchId, businessId: user.businessId } }))) {
      throw new BadRequestException('Branch not found');
    }
    const { blocked, ...data } = dto;
    const saved = await this.prisma.device.update({
      where,
      data: { ...data, ...(blocked === undefined ? {} : { revokedAt: blocked ? new Date() : null }) },
    });
    const what = blocked === true ? 'Blocked' : blocked === false ? 'Unblocked' : 'Changed';
    await audit(this.prisma, user, 'DEVICE', `${what} device ${saved.name}`, id);
    return saved;
  }
}

@Module({ controllers: [BranchesController, DevicesController, TransfersController], providers: [TransfersService] })
export class BranchesModule {}
