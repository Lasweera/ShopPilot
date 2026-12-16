import { Module } from '@nestjs/common';
import { CustomersController } from './customers.controller';
import { CustomersService } from './customers.service';

import { GroupsController } from './groups.controller';

@Module({
  controllers: [CustomersController, GroupsController],
  providers: [CustomersService],
})
export class CustomersModule {}
