import { ArrayMaxSize, IsArray, IsDateString, ValidateIf, IsBoolean, IsIn, Matches, IsInt, IsNotEmpty, IsNumber, IsOptional, IsString, Max, MaxLength, Min, IsPositive } from 'class-validator';

export class UpdateBusinessDto {
  @IsOptional()
  @IsString()
  @IsNotEmpty()
  name?: string;

  @IsOptional()
  @IsString()
  logoBase64?: string;

  @IsOptional()
  @IsString()
  @MaxLength(200)
  address?: string;

  @IsOptional()
  @IsString()
  @MaxLength(40)
  phone?: string;

  @IsOptional()
  @IsString()
  @MaxLength(200)
  receiptFooter?: string;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(100)
  cashierMaxDiscountPercent?: number;

  @IsOptional()
  @IsBoolean()
  cashierCanAddCustomItem?: boolean;

  @IsOptional()
  @IsBoolean()
  cashierCanRefund?: boolean;

  @IsOptional()
  @IsBoolean()
  cashierCanSellOnCredit?: boolean;

  @IsOptional()
  @IsBoolean()
  cashierCanOverridePrice?: boolean;

  @IsOptional()
  @IsBoolean()
  loyaltyEnabled?: boolean;

  @IsOptional()
  @IsBoolean()
  advancedMode?: boolean;

  @IsOptional()
  @IsIn(['GROCERY', 'CLOTHING', 'ELECTRONICS', 'HARDWARE', 'COSMETICS', 'STATIONERY', 'GENERAL'])
  shopCategory?: string;

  // A zone name such as Asia/Colombo.
  @IsOptional()
  @IsString()
  @Matches(/^[A-Za-z_]+(\/[A-Za-z_+-]+){0,2}$/)
  timezone?: string;

  @IsOptional()
  @IsIn(['en', 'si', 'ta'])
  locale?: string;

  @IsOptional()
  @IsBoolean()
  allowNegativeStock?: boolean;

  @IsOptional()
  @IsIn(['BLOCK', 'ALLOW_OFFLINE', 'RESERVE_DEVICE'])
  oversellPolicy?: 'BLOCK' | 'ALLOW_OFFLINE' | 'RESERVE_DEVICE';

  @IsOptional()
  @IsBoolean()
  aiFeatures?: boolean;

  @IsOptional()
  @IsNumber()
  @IsPositive()
  pointsPerAmount?: number;

  @IsOptional()
  @IsNumber()
  @IsPositive()
  pointValue?: number;

  @IsOptional()
  @IsString()
  @MaxLength(6)
  currencySymbol?: string;

  @IsOptional()
  @IsString()
  @IsNotEmpty()
  @MaxLength(20)
  taxName?: string;

  @IsOptional()
  @IsNumber()
  @Min(0)
  @Max(100)
  taxRate?: number;

  @IsOptional()
  @IsBoolean()
  taxInclusive?: boolean;

  @IsOptional()
  @IsNumber()
  @Min(0)
  @Max(100)
  cashRounding?: number;

  @IsOptional()
  @IsString()
  @MaxLength(10)
  invoicePrefix?: string;

  @IsOptional()
  @IsInt()
  @Min(3)
  @Max(9)
  invoiceDigits?: number;

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(12)
  @IsString({ each: true })
  @IsNotEmpty({ each: true })
  @MaxLength(30, { each: true })
  paymentTypes?: string[];

  @IsOptional()
  @IsArray()
  @IsIn(['specialOrders', 'transfers', 'stockValue', 'wholesaleTax', 'variantsBundles', 'units', 'customerCredit'], { each: true })
  features?: string[];

  // Both together schedule a new rate; both null cancel it.
  @IsOptional()
  @ValidateIf((o) => o.nextTaxRate !== null)
  @IsNumber()
  @Min(0)
  @Max(100)
  nextTaxRate?: number | null;

  @IsOptional()
  @ValidateIf((o) => o.nextTaxFrom !== null)
  @IsDateString()
  nextTaxFrom?: string | null;

  @IsOptional()
  @IsIn(['YMD', 'DMY', 'MDY'])
  dateFormat?: string;

  @IsOptional()
  @IsIn(['PLAIN', 'COMMA'])
  numberFormat?: string;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(999999999)
  nextInvoiceNumber?: number;

  @IsOptional()
  @IsBoolean()
  publicReceipts?: boolean;

  @IsOptional()
  @IsString()
  @MaxLength(100)
  receiptHeader?: string;

  @IsOptional()
  @IsBoolean()
  receiptShowLogo?: boolean;

  @IsOptional()
  @IsBoolean()
  receiptShowCashier?: boolean;
}
