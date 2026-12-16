import { PartialType, OmitType } from '@nestjs/mapped-types';
import { CreateInventoryDto } from './create-inventory.dto';

export class UpdateInventoryDto extends PartialType(OmitType(CreateInventoryDto, ['itemId', 'serials'] as const)) {}
