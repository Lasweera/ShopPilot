import { UseInterceptors as Intercept } from '@nestjs/common';
import { BackgroundInterceptor } from '../jobs/jobs';
import { Body, Controller, Delete, Get, Param, Patch, Post, Query, UseGuards } from '@nestjs/common';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import { Roles } from '../auth/decorators/roles.decorator';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { ItemsService } from './items.service';
import { BulkPriceDto, CreateItemDto, ImportItemsDto, VariantGridDto } from './dto/create-item.dto';
import { UpdateItemDto } from './dto/update-item.dto';

@UseGuards(JwtAuthGuard, RolesGuard)
@Controller('items')
export class ItemsController {
  constructor(private itemsService: ItemsService) {}

  @Post()
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  create(@CurrentUser() user: AuthUser, @Body() dto: CreateItemDto) {
    return this.itemsService.create(user, dto);
  }

  @Post('bulk-price')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  bulkPrice(@CurrentUser() user: AuthUser, @Body() dto: BulkPriceDto) {
    return this.itemsService.bulkPrice(user, dto);
  }

  @Post('import')
  @Intercept(BackgroundInterceptor)
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  import(@CurrentUser() user: AuthUser, @Body() dto: ImportItemsDto) {
    return this.itemsService.import(user, dto);
  }

  @Get()
  findAll(@CurrentUser() user: AuthUser, @Query('archived') archived?: string) {
    return this.itemsService.findAll(user.businessId, archived === '1');
  }

  // What the till has sold most lately, with the usual amount, so they are a tap away.
  @Get('usual')
  usual(@CurrentUser() user: AuthUser) {
    return this.itemsService.usual(user);
  }

  // Everything about one product in one place. Cost and suppliers only for those who may see them.
  @Get(':id/card')
  card(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.itemsService.card(user, id);
  }

  @Get(':id')
  findOne(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.itemsService.findOne(user.businessId, id);
  }

  @Patch(':id')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  update(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: UpdateItemDto) {
    return this.itemsService.update(user, id, dto);
  }

  @Post(':id/variants')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  variants(@CurrentUser() user: AuthUser, @Param('id') id: string, @Body() dto: VariantGridDto) {
    return this.itemsService.variantGrid(user, id, dto);
  }

  @Post(':id/duplicate')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  duplicate(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.itemsService.duplicate(user, id);
  }

  @Post(':id/archive')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  archive(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.itemsService.archive(user, id, true);
  }

  @Post(':id/restore')
  @Roles('OWNER', 'ADMIN', 'MANAGER')
  restore(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.itemsService.archive(user, id, false);
  }

  @Delete(':id')
  @Roles('OWNER', 'ADMIN')
  remove(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    return this.itemsService.remove(user, id);
  }
}
