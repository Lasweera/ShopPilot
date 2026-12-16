import { Body, Controller, Delete, Get, Param, Patch, Post, Query, UseGuards } from '@nestjs/common';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import { Roles } from '../auth/decorators/roles.decorator';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { InventoryService } from './inventory.service';
import { CreateInventoryDto } from './dto/create-inventory.dto';
import { UpdateInventoryDto } from './dto/update-inventory.dto';

@UseGuards(JwtAuthGuard, RolesGuard)
@Controller('inventory')
export class InventoryController {
  constructor(private inventoryService: InventoryService) {}

  @Post()
  @Roles('OWNER', 'ADMIN', 'MANAGER', 'INVENTORY')
  create(@CurrentUser() user: AuthUser, @Body() dto: CreateInventoryDto) {
    return this.inventoryService.create(user.businessId, dto, user.userId, user.branchId);
  }

  @Get()
  findAll(@CurrentUser() user: AuthUser, @Query('itemId') itemId?: string) {
    return this.inventoryService.findAll(user.businessId, itemId, user.branchId);
  }

  @Get(':id')
  findOne(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.inventoryService.findOne(user.businessId, id);
  }

  @Patch(':id')
  @Roles('OWNER', 'ADMIN', 'MANAGER', 'INVENTORY')
  update(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: UpdateInventoryDto) {
    return this.inventoryService.update(user.businessId, id, dto, user.userId);
  }

  @Delete(':id')
  @Roles('OWNER', 'ADMIN')
  remove(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.inventoryService.remove(user.businessId, id, user.userId);
  }
}
