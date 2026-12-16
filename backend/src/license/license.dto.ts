import { IsDateString, IsNotEmpty, IsNumber, IsOptional, IsPositive, IsString, MaxLength } from 'class-validator';

export class CreateOrderDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(40)
  planCode: string;
}

export class SubmitPaymentDto {
  @IsDateString()
  transferDate: string;

  @IsNumber({ maxDecimalPlaces: 2 })
  @IsPositive()
  amount: number;

  @IsString()
  @IsNotEmpty()
  @MaxLength(80)
  bankReference: string;

  // A JPEG or PNG of the transfer slip, as base64.
  @IsOptional()
  @IsString()
  @MaxLength(2_000_000)
  receiptBase64?: string;
}

export class ActivateDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(2000)
  key: string;
}

