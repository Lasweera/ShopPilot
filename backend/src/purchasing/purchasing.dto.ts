import { Type } from 'class-transformer';
import {
  ArrayMinSize,
  IsArray,
  IsBoolean,
  IsDateString,
  IsIn,
  IsNotEmpty,
  IsNumber,
  IsOptional,
  IsPositive,
  IsString,
  IsUUID,
  MaxLength,
  ValidateNested,
} from 'class-validator';
import { PaymentMethod } from '@prisma/client';

class OrderLineDto {
  @IsUUID()
  itemId: string;

  @IsNumber({ maxDecimalPlaces: 3 })
  @IsPositive()
  quantity: number;

  @IsNumber()
  @IsPositive()
  unitCost: number;
}

export class PurchaseOrderDto {
  @IsUUID()
  supplierId: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  note?: string;

  @IsOptional()
  @IsDateString()
  expectedAt?: string;

  // True once it has been sent to the supplier.
  @IsOptional()
  @IsBoolean()
  ordered?: boolean;

  @IsArray()
  @ArrayMinSize(1)
  @ValidateNested({ each: true })
  @Type(() => OrderLineDto)
  lines: OrderLineDto[];
}

export class SupplierPaymentDto {
  @IsNumber()
  @IsPositive()
  amount: number;

  @IsIn(['CASH', 'CARD', 'BANK_TRANSFER', 'OTHER'])
  method: PaymentMethod;

  @IsOptional()
  @IsString()
  @MaxLength(200)
  note?: string;

  @IsString()
  @IsNotEmpty()
  @MaxLength(64)
  clientRef: string;
}

class ReturnLineDto {
  @IsUUID()
  inventoryId: string;

  @IsNumber({ maxDecimalPlaces: 3 })
  @IsPositive()
  quantity: number;
}

export class PurchaseReturnDto {
  @IsUUID()
  supplierId: string;

  @IsString()
  @IsNotEmpty()
  @MaxLength(200)
  reason: string;

  @IsString()
  @IsNotEmpty()
  @MaxLength(64)
  clientRef: string;

  @IsArray()
  @ArrayMinSize(1)
  @ValidateNested({ each: true })
  @Type(() => ReturnLineDto)
  lines: ReturnLineDto[];
}
