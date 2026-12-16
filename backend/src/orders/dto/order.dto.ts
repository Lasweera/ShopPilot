import { Type } from 'class-transformer';
import {
  ArrayMinSize,
  IsArray,
  IsBoolean,
  IsEmail,
  IsEnum,
  IsIn,
  IsNotEmpty,
  IsNumber,
  IsOptional,
  IsPositive,
  IsString,
  IsUUID,
  MaxLength,
  Min,
  ValidateIf,
  ValidateNested,
} from 'class-validator';
import { OrderType, PaymentMethod } from '@prisma/client';

// Either a catalogue item (itemId) or a one-off custom item (name + unitPrice).
class OrderLineDto {
  // One of the product's other units, such as a box.
  @IsOptional()
  @IsUUID()
  unitId?: string;

  @ValidateIf((l) => l.itemId !== undefined || l.name === undefined)
  @IsUUID()
  itemId?: string;

  @ValidateIf((l) => l.itemId === undefined)
  @IsString()
  @IsNotEmpty()
  @MaxLength(100)
  name?: string;

  // Required for a custom item; for a catalogue item it overrides the price.
  @ValidateIf((l) => l.itemId === undefined || l.unitPrice !== undefined)
  @IsNumber()
  @IsPositive()
  unitPrice?: number;

  @IsNumber({ maxDecimalPlaces: 3 })
  @IsPositive()
  quantity: number;

  // One per unit, for items tracked by serial number.
  @IsOptional()
  @IsArray()
  @IsString({ each: true })
  serials?: string[];

  // Amount off the whole line.
  @IsOptional()
  @IsNumber()
  @Min(0)
  discount?: number;
}

export class CreateOrderDto {
  // Client-generated id. Sending the same one again returns the first order.
  @IsOptional()
  @IsString()
  @MaxLength(64)
  clientRef?: string;

  @IsOptional()
  @IsEnum(OrderType)
  orderType?: OrderType;

  @IsOptional()
  @IsString()
  tableLabel?: string;

  @IsOptional()
  @IsArray()
  @IsUUID(undefined, { each: true })
  approvalIds?: string[];

  @IsOptional()
  @IsUUID()
  exchangeOfId?: string;

  @IsOptional()
  @IsUUID()
  staffId?: string;

  @IsOptional()
  @IsUUID()
  customerId?: string;

  @IsArray()
  @ArrayMinSize(1)
  @ValidateNested({ each: true })
  @Type(() => OrderLineDto)
  items: OrderLineDto[];
}

export class UpdateOrderItemsDto {
  @IsArray()
  @ArrayMinSize(0)
  @ValidateNested({ each: true })
  @Type(() => OrderLineDto)
  items: OrderLineDto[];
}

class SplitPaymentLineDto {
  @IsIn(['CASH', 'CARD', 'BANK_TRANSFER', 'OTHER', 'CREDIT', 'POINTS'])
  method: PaymentMethod;

  @IsNumber()
  @IsPositive()
  amount: number;

  // The shop's own name for an OTHER payment, such as "Cheque".
  @IsOptional()
  @IsString()
  @MaxLength(30)
  label?: string;
}

export class CheckoutOrderDto {
  // True when the sale was rung up with no connection and is being sent later.
  @IsOptional()
  @IsBoolean()
  offline?: boolean;

  @IsOptional()
  @IsNumber()
  @Min(0)
  discount?: number;

  @IsOptional()
  @IsArray()
  @IsUUID(undefined, { each: true })
  approvalIds?: string[];

  @IsArray()
  @ArrayMinSize(1)
  @ValidateNested({ each: true })
  @Type(() => SplitPaymentLineDto)
  payments: SplitPaymentLineDto[];
}

export class SendReceiptDto {
  @IsEmail()
  email: string;

  // The cashier confirms the customer asked for it.
  @IsBoolean()
  consent: boolean;
}
