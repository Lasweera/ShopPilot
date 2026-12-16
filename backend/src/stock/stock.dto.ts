import { Type } from 'class-transformer';
import {
  ArrayMinSize,
  IsArray,
  IsIn,
  IsNumber,
  IsNotEmpty,
  IsOptional,
  IsString,
  IsUUID,
  MaxLength,
  Min,
  NotEquals,
  ValidateNested,
} from 'class-validator';

export const ADJUST_TYPES = ['ADJUSTMENT', 'DAMAGE', 'LOSS', 'WASTAGE'] as const;

export class AdjustStockDto {
  @IsUUID()
  inventoryId: string;

  @IsIn(ADJUST_TYPES)
  type: (typeof ADJUST_TYPES)[number];

  // Signed for ADJUSTMENT. For damage, loss and wastage it is the number removed.
  @IsNumber({ maxDecimalPlaces: 3 })
  @NotEquals(0)
  quantity: number;

  @IsString()
  @IsNotEmpty()
  @MaxLength(200)
  reason: string;

  // Sending the same one again does nothing the second time.
  @IsOptional()
  @IsString()
  @MaxLength(64)
  clientRef?: string;
}

class CountLineDto {
  @IsUUID()
  inventoryId: string;

  // What the app showed when the shelf was counted. Only the difference from
  // this is applied, so sales made since then are kept.
  @IsNumber({ maxDecimalPlaces: 3 })
  expected: number;

  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0)
  counted: number;
}

export class StockCountDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(64)
  clientRef: string;

  @IsOptional()
  @IsString()
  @MaxLength(200)
  note?: string;

  @IsArray()
  @ArrayMinSize(1)
  @ValidateNested({ each: true })
  @Type(() => CountLineDto)
  lines: CountLineDto[];
}
