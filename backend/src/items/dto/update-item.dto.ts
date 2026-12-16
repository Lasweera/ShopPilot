import { IsObject, IsOptional } from 'class-validator';
import { PartialType } from '@nestjs/mapped-types';
import { CreateItemDto } from './create-item.dto';

export class UpdateItemDto extends PartialType(CreateItemDto) {
  /** What the fields were when the person started editing, so a change made meanwhile on another device is noticed. */
  @IsOptional()
  @IsObject()
  base?: Record<string, unknown>;
}
