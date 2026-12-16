import { Module } from '@nestjs/common';
import { InventoryController } from './inventory.controller';
import { LocationsController } from './locations.controller';
import { InventoryService } from './inventory.service';

@Module({
  controllers: [InventoryController, LocationsController],
  providers: [InventoryService],
})
export class InventoryModule {}
