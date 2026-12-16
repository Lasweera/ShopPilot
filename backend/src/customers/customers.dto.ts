import { Type } from 'class-transformer';
import { ArrayMaxSize, ArrayMinSize, IsArray, IsInt, Max, Min, ValidateNested, IsBoolean, IsUUID, IsEmail, IsIn, IsNotEmpty, IsNumber, IsOptional, IsPositive, IsString, MaxLength } from 'class-validator';
import { PartialType } from '@nestjs/mapped-types';
import { PaymentMethod } from '@prisma/client';

export class CreateCustomerDto {
  @IsOptional()
  @IsString()
  @MaxLength(64)
  clientRef?: string;

  @IsString()
  @IsNotEmpty()
  @MaxLength(100)
  name: string;

  @IsOptional()
  @IsString()
  @MaxLength(40)
  phone?: string;

  @IsOptional()
  @IsEmail()
  email?: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  note?: string;

  @IsOptional()
  @IsUUID()
  groupId?: string | null;

  // The customer agreed to be sent receipts and statements.
  @IsOptional()
  @IsBoolean()
  receiptConsent?: boolean;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0)
  @Max(99999999)
  creditLimit?: number | null;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(365)
  creditDays?: number | null;
}

export class ImportCustomersDto {
  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(1000)
  @ValidateNested({ each: true })
  @Type(() => CreateCustomerDto)
  rows: CreateCustomerDto[];
}

export class UpdateCustomerDto extends PartialType(CreateCustomerDto) {}

export class CustomerPaymentDto {
  @IsNumber({ maxDecimalPlaces: 2 })
  @IsPositive()
  amount: number;

  @IsIn(['CASH', 'CARD', 'BANK_TRANSFER', 'OTHER'])
  method: PaymentMethod;

  @IsOptional()
  @IsString()
  @MaxLength(200)
  note?: string;

  // Sending the same one again records the payment once.
  @IsString()
  @IsNotEmpty()
  @MaxLength(64)
  clientRef: string;
}
