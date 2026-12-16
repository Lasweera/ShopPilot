import { IsIn, IsNotEmpty, IsNumber, IsOptional, IsString, MaxLength, Min } from 'class-validator';

export class OpenShiftDto {
  @IsOptional()
  @IsString()
  @MaxLength(64)
  clientRef?: string;

  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0)
  openingCash: number;
}

export const VARIANCE_REASONS = ['MISCOUNT', 'CHANGE_ERROR', 'UNRECORDED_PAYOUT', 'UNRECORDED_REFUND', 'TIP', 'BANK_DELAY', 'OTHER'];

export class CloseShiftDto {
  @IsOptional()
  @IsString()
  @MaxLength(64)
  clientRef?: string;

  // Needed when anything counted differs from what was expected.
  @IsOptional()
  @IsIn(VARIANCE_REASONS)
  varianceReason?: string;

  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0)
  countedCash: number;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 2 })
  countedCard?: number;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 2 })
  countedBank?: number;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 2 })
  countedOther?: number;

  @IsOptional()
  @IsString()
  @MaxLength(200)
  note?: string;
}

export class CashMovementDto {
  @IsIn(['IN', 'OUT'])
  type: 'IN' | 'OUT';

  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0.01)
  amount: number;

  @IsString()
  @IsNotEmpty()
  @MaxLength(200)
  reason: string;

  @IsString()
  @IsNotEmpty()
  @MaxLength(64)
  clientRef: string;
}

export class ReviewShiftDto {
  @IsOptional()
  @IsIn(['OK', 'FOLLOW_UP'])
  outcome?: 'OK' | 'FOLLOW_UP';

  @IsOptional()
  @IsString()
  @MaxLength(300)
  note?: string;
}
