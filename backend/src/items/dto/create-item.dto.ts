import { Type } from 'class-transformer';
import { ArrayMaxSize, ArrayMinSize, IsArray, IsBoolean, IsInt, IsNotEmpty, IsNumber, IsObject,
  IsOptional, IsPositive, IsString, IsUUID, Max, MaxLength, Min, ValidateNested, IsIn } from 'class-validator';

export class ComponentDto {
  @IsUUID()
  itemId: string;

  @IsNumber({ maxDecimalPlaces: 3 })
  @IsPositive()
  @Max(100000)
  quantity: number;
}

export class VariantGridDto {
  // "S", "M", "L"... Either list may be empty, but not both.
  @IsOptional()
  @IsArray()
  @ArrayMaxSize(30)
  @IsString({ each: true })
  @MaxLength(20, { each: true })
  sizes?: string[];

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(30)
  @IsString({ each: true })
  @MaxLength(20, { each: true })
  colours?: string[];

  // Opening stock for each new variant.
  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0)
  stock?: number;
}

export class UnitDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(20)
  name: string;

  @IsNumber({ maxDecimalPlaces: 3 })
  @IsPositive()
  @Max(100000)
  factor: number;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 2 })
  @IsPositive()
  price?: number | null;
}

export class CreateItemDto {
  // Other units it is sold in. Replaces the list when sent.
  @IsOptional()
  @IsArray()
  @ArrayMaxSize(6)
  @ValidateNested({ each: true })
  @Type(() => UnitDto)
  units?: UnitDto[];

  @IsOptional()
  @IsBoolean()
  isBundle?: boolean;

  // What a bundle is made of. Replaces the list when sent.
  @IsOptional()
  @IsArray()
  @ArrayMaxSize(30)
  @ValidateNested({ each: true })
  @Type(() => ComponentDto)
  components?: ComponentDto[];

  @IsNotEmpty()
  @IsString()
  @MaxLength(150)
  name: string;

  @IsOptional()
  @IsString()
  category?: string;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  brand?: string | null;

  @IsOptional()
  @IsString()
  @MaxLength(1000)
  description?: string | null;

  @IsOptional()
  @IsString()
  @IsNotEmpty()
  @MaxLength(12)
  unit?: string;

  @IsOptional()
  @IsBoolean()
  fractional?: boolean;

  @IsOptional()
  @IsString()
  @MaxLength(12)
  packName?: string | null;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0)
  @Max(100000)
  packSize?: number | null;

  @IsOptional()
  @IsString()
  imageBase64?: string | null;

  // null or "" clears the value.
  @IsOptional()
  @IsString()
  @MaxLength(64)
  sku?: string | null;

  @IsOptional()
  @IsString()
  @MaxLength(64)
  barcode?: string | null;

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(10)
  @IsString({ each: true })
  extraBarcodes?: string[];

  // The shop's own details: { "Material": "Cotton" }.
  @IsOptional()
  @IsObject()
  attributes?: Record<string, string>;

  @IsNumber()
  @IsPositive()
  basePrice: number;

  @IsOptional()
  @IsNumber()
  @Min(0)
  costPrice?: number | null;

  @IsOptional()
  @IsNumber()
  @IsPositive()
  wholesalePrice?: number | null;

  @IsOptional()
  @IsUUID()
  parentId?: string | null;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  variantName?: string | null;

  @IsOptional()
  @IsNumber()
  @Min(0)
  minStock?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(600)
  warrantyMonths?: number;

  @IsOptional()
  @IsNumber()
  @Min(0)
  @Max(100)
  taxRate?: number | null;

  @IsOptional()
  @IsBoolean()
  trackSerial?: boolean;
}

export class BulkPriceDto {
  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(2000)
  @IsUUID(undefined, { each: true })
  ids: string[];

  // Add a percentage, add an amount, or set the price.
  @IsIn(['PERCENT', 'AMOUNT', 'SET'])
  mode: 'PERCENT' | 'AMOUNT' | 'SET';

  @IsNumber()
  value: number;
}

class ImportRowDto {
  @IsString()
  @IsNotEmpty()
  name: string;

  @IsOptional()
  @IsString()
  category?: string;

  @IsOptional()
  @IsString()
  brand?: string;

  @IsOptional()
  @IsString()
  @IsNotEmpty()
  @MaxLength(12)
  unit?: string;

  @IsOptional()
  @IsBoolean()
  fractional?: boolean;

  @IsOptional()
  @IsString()
  @MaxLength(12)
  packName?: string | null;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0)
  @Max(100000)
  packSize?: number | null;

  @IsOptional()
  @IsString()
  sku?: string;

  @IsOptional()
  @IsString()
  barcode?: string;

  @IsNumber()
  @IsPositive()
  basePrice: number;

  @IsOptional()
  @IsNumber()
  @Min(0)
  costPrice?: number;

  @IsOptional()
  @IsNumber()
  @Min(0)
  minStock?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(600)
  warrantyMonths?: number;

  // Opening stock, added as a batch.
  @IsOptional()
  @IsNumber()
  @Min(0)
  stock?: number;
}

export class ImportItemsDto {
  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(1000)
  @ValidateNested({ each: true })
  @Type(() => ImportRowDto)
  rows: ImportRowDto[];
}
