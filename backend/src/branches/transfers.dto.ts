import { Type } from 'class-transformer';
import { ArrayMinSize, IsArray, IsNotEmpty, IsNumber, IsOptional, IsPositive, IsString, IsUUID, MaxLength, Min, ValidateNested } from 'class-validator';

class SendLineDto {
  @IsUUID()
  inventoryId: string;

  @IsNumber({ maxDecimalPlaces: 3 })
  @IsPositive()
  quantity: number;
}

export class SendTransferDto {
  // "" is the main shop.
  @IsString()
  toBranchId: string;

  @IsOptional()
  @IsString()
  @MaxLength(300)
  note?: string;

  @IsString()
  @IsNotEmpty()
  @MaxLength(64)
  clientRef: string;

  @IsArray()
  @ArrayMinSize(1)
  @ValidateNested({ each: true })
  @Type(() => SendLineDto)
  lines: SendLineDto[];
}

class ReceiveLineDto {
  @IsUUID()
  lineId: string;

  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0)
  quantity: number;
}

export class ReceiveTransferDto {
  @IsArray()
  @ValidateNested({ each: true })
  @Type(() => ReceiveLineDto)
  lines: ReceiveLineDto[];
}
