import { Type } from 'class-transformer';
import { ArrayMinSize, IsArray, IsBoolean, IsIn, IsNumber, IsPositive, IsNotEmpty, IsString, IsUUID, MaxLength, ValidateNested, IsOptional } from 'class-validator';
import { PaymentMethod } from '@prisma/client';

class ReturnLineDto {
  @IsUUID()
  orderItemId: string;

  @IsNumber({ maxDecimalPlaces: 3 })
  @IsPositive()
  quantity: number;

  // False when the goods can't be sold again.
  @IsBoolean()
  restock: boolean;

  // Only when it did not go back on the shelf.
  @IsOptional()
  @IsIn(['DAMAGED', 'SUPPLIER_RETURN'])
  disposition?: 'DAMAGED' | 'SUPPLIER_RETURN';
}

export class CreateReturnDto {
  @IsUUID()
  orderId: string;

  // Sending the same one again returns the first refund instead of paying twice.
  @IsString()
  @IsNotEmpty()
  @MaxLength(64)
  clientRef: string;

  @IsOptional()
  @IsArray()
  @IsUUID(undefined, { each: true })
  approvalIds?: string[];

  @IsString()
  @IsNotEmpty()
  @MaxLength(200)
  reason: string;

  @IsIn(['CASH', 'CARD', 'BANK_TRANSFER', 'OTHER', 'CREDIT'])
  refundMethod: PaymentMethod;

  @IsArray()
  @ArrayMinSize(1)
  @ValidateNested({ each: true })
  @Type(() => ReturnLineDto)
  lines: ReturnLineDto[];
}
