import { Type } from 'class-transformer';
import { ArrayMaxSize, ArrayMinSize, IsArray, IsDateString, IsIn, IsNotEmpty, IsNumber, IsOptional, IsPositive, IsString, IsUUID, MaxLength, ValidateIf, ValidateNested } from 'class-validator';
import { PaymentMethod } from '@prisma/client';

const MONEY = ['CASH', 'CARD', 'BANK_TRANSFER', 'OTHER'];

class SpecialLineDto {
  @ValidateIf((l) => l.itemId !== undefined || l.name === undefined)
  @IsUUID()
  itemId?: string;

  @ValidateIf((l) => l.itemId === undefined)
  @IsString()
  @IsNotEmpty()
  @MaxLength(100)
  name?: string;

  @ValidateIf((l) => l.itemId === undefined || l.unitPrice !== undefined)
  @IsNumber({ maxDecimalPlaces: 2 })
  @IsPositive()
  unitPrice?: number;

  @IsNumber({ maxDecimalPlaces: 3 })
  @IsPositive()
  quantity: number;
}

class MoneyDto {
  @IsNumber({ maxDecimalPlaces: 2 })
  @IsPositive()
  amount: number;

  @IsIn(MONEY)
  method: PaymentMethod;
}

export class DepositDto extends MoneyDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(64)
  clientRef: string;
}

export class CreateSpecialOrderDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(64)
  clientRef: string;

  @IsUUID()
  customerId: string;

  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(50)
  @ValidateNested({ each: true })
  @Type(() => SpecialLineDto)
  lines: SpecialLineDto[];

  @IsOptional()
  @IsDateString()
  expectedAt?: string;

  @IsOptional()
  @IsString()
  @MaxLength(300)
  note?: string;

  @IsOptional()
  @ValidateNested()
  @Type(() => MoneyDto)
  deposit?: MoneyDto;

  @IsOptional()
  @IsArray()
  @IsUUID(undefined, { each: true })
  approvalIds?: string[];
}

export class StatusDto {
  @IsIn(['OPEN', 'ORDERED', 'READY'])
  status: 'OPEN' | 'ORDERED' | 'READY';
}

export class CollectDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(64)
  clientRef: string;

  // How the rest is paid; not needed when the deposit covers everything.
  @IsOptional()
  @IsIn(MONEY)
  method?: PaymentMethod;
}

export class CancelDto {
  // How the deposit is given back.
  @IsOptional()
  @IsIn(MONEY)
  method?: PaymentMethod;

  @IsOptional()
  @IsArray()
  @IsUUID(undefined, { each: true })
  approvalIds?: string[];
}
