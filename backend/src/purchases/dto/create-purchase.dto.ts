import { Type } from 'class-transformer';
import { ArrayMinSize, IsArray, IsDateString, IsIn, IsNotEmpty, IsNumber, IsOptional, IsPositive, IsString, IsUUID, MaxLength, Min, ValidateNested } from 'class-validator';

class PurchaseLineDto {
  @IsUUID()
  itemId: string;

  @IsNotEmpty()
  batchNumber: string;

  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0)
  quantity: number;

  @IsOptional()
  @IsString({ each: true })
  serials?: string[];

  // Arrived unusable: noted, but not stocked or charged.
  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0)
  damaged?: number;

  @IsNumber()
  @IsPositive()
  unitCost: number;

  @IsNumber()
  @IsPositive()
  salesPrice: number;

  @IsOptional()
  @IsDateString()
  expireDate?: string;
}

export class CreatePurchaseDto {
  @IsUUID()
  supplierId: string;

  @IsOptional()
  @IsUUID()
  purchaseOrderId?: string;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  invoiceNumber?: string;

  @IsOptional()
  @IsDateString()
  invoiceDate?: string;

  /** Pay-by date of this invoice, when it differs from the supplier's usual terms. */
  @IsOptional()
  @IsDateString()
  dueDate?: string;

  @IsOptional()
  @IsNumber()
  @Min(0)
  tax?: number;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  note?: string;

  // Paid at the time of purchase.
  @IsOptional()
  @IsNumber()
  @Min(0)
  paid?: number;

  @IsOptional()
  @IsIn(['CASH', 'CARD', 'BANK_TRANSFER', 'OTHER'])
  paidBy?: 'CASH' | 'CARD' | 'BANK_TRANSFER' | 'OTHER';

  @IsOptional()
  @IsString()
  @MaxLength(64)
  clientRef?: string;

  @IsArray()
  @ArrayMinSize(1)
  @ValidateNested({ each: true })
  @Type(() => PurchaseLineDto)
  items: PurchaseLineDto[];
}
