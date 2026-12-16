import { IsDateString, IsNotEmpty, IsNumber, IsOptional, IsPositive, IsString, IsUUID, Min } from 'class-validator';

export class CreateInventoryDto {
  @IsUUID()
  itemId: string;

  @IsNotEmpty()
  batchNumber: string;

  @IsNumber()
  @IsPositive()
  purchasePrice: number;

  @IsNumber()
  @IsPositive()
  salesPrice: number;

  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0)
  stock: number;

  @IsOptional()
  @IsString({ each: true })
  serials?: string[];

  @IsOptional()
  @IsDateString()
  expireDate?: string;
}
