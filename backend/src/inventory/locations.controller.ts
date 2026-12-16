import { BadRequestException, Body, Controller, Delete, Get, Param, Patch, Post, UseGuards } from '@nestjs/common';
import { IsNotEmpty, IsOptional, IsString, IsUUID, MaxLength } from 'class-validator';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { Roles } from '../auth/decorators/roles.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { audit } from '../common/audit';
import { PrismaService } from '../prisma/prisma.service';

class LocationDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(40)
  name: string;
}

class MoveDto {
  // Null takes it out of any place.
  @IsOptional()
  @IsUUID()
  locationId?: string | null;
}

/** Named places stock is kept, and which place each batch is in. Stock counts and selling are not affected. */
@UseGuards(JwtAuthGuard, RolesGuard)
@Controller()
export class LocationsController {
  constructor(private db: PrismaService) {}

  @Get('locations')
  async list(@CurrentUser() u: AuthUser) {
    const rows = await this.db.storageLocation.findMany({ where: { businessId: u.businessId, branchId: u.branchId }, orderBy: { name: 'asc' } });
    const totals = await this.db.inventory.groupBy({ by: ['locationId'], where: { businessId: u.businessId, branchId: u.branchId, locationId: { not: null } }, _count: true });
    const counts = new Map(totals.map((t) => [t.locationId, t._count]));
    return rows.map((r) => ({ id: r.id, name: r.name, batches: counts.get(r.id) ?? 0 }));
  }

  @Post('locations')
  @Roles('OWNER', 'ADMIN', 'MANAGER', 'INVENTORY')
  async create(@CurrentUser() u: AuthUser, @Body() dto: LocationDto) {
    const name = dto.name.trim();
    const taken = await this.db.storageLocation.findFirst({ where: { businessId: u.businessId, branchId: u.branchId, name: { equals: name, mode: 'insensitive' } } });
    if (taken) throw new BadRequestException('There is already a place with that name');
    const row = await this.db.storageLocation.create({ data: { businessId: u.businessId, branchId: u.branchId, name } });
    return { id: row.id, name: row.name, batches: 0 };
  }

  @Delete('locations/:id')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  async remove(@CurrentUser() u: AuthUser, @Param('id') id: string) {
    const found = await this.db.storageLocation.findFirst({ where: { id, businessId: u.businessId } });
    if (!found) throw new BadRequestException('Place not found');
    // Batches that were here are simply not placed any more; nothing about stock changes.
    await this.db.storageLocation.delete({ where: { id } });
    return { removed: true };
  }

  @Patch('inventory/:id/location')
  @Roles('OWNER', 'ADMIN', 'MANAGER', 'INVENTORY')
  async move(@CurrentUser() u: AuthUser, @Param('id') id: string, @Body() dto: MoveDto) {
    const batch = await this.db.inventory.findFirst({ where: { id, businessId: u.businessId }, include: { item: { select: { name: true } } } });
    if (!batch) throw new BadRequestException('Batch not found');
    let place: { id: string; name: string } | null = null;
    if (dto.locationId) {
      place = await this.db.storageLocation.findFirst({ where: { id: dto.locationId, businessId: u.businessId, branchId: batch.branchId }, select: { id: true, name: true } });
      if (!place) throw new BadRequestException('Place not found in this shop');
    }
    await this.db.inventory.update({ where: { id }, data: { locationId: place?.id ?? null } });
    await audit(this.db, u, 'STOCK_PLACED', `${batch.item.name} (batch ${batch.batchNumber}) is ${place ? `in ${place.name}` : 'not placed'}`, batch.itemId);
    return { id, location: place };
  }
}
