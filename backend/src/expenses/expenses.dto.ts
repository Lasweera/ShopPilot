import { IsBoolean, IsDateString, IsIn, IsNotEmpty, IsNumber, IsOptional, IsString, MaxLength, Min } from 'class-validator';
import { PaymentMethod } from '@prisma/client';

export class CreateExpenseDto {
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0.01)
  amount: number;

  @IsString()
  @IsNotEmpty()
  @MaxLength(60)
  category: string;

  @IsOptional()
  @IsString()
  @MaxLength(100)
  payee?: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  note?: string;

  @IsIn(['CASH', 'CARD', 'BANK_TRANSFER', 'OTHER'])
  paymentMethod: PaymentMethod;

  // Cash taken out of the till, so it counts against the open shift.
  @IsOptional()
  @IsBoolean()
  fromDrawer?: boolean;

  // A photo of the receipt.
  @IsOptional()
  @IsString()
  @MaxLength(2_000_000)
  attachmentBase64?: string;

  @IsDateString()
  date: string;

  @IsString()
  @IsNotEmpty()
  @MaxLength(64)
  clientRef: string;
}
