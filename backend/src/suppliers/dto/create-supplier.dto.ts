import { IsInt, Max, MaxLength, Min } from 'class-validator';
import { IsEmail, IsNotEmpty, IsOptional, IsString } from 'class-validator';

export class CreateSupplierDto {
  @IsNotEmpty()
  @IsString()
  name: string;

  @IsOptional()
  @IsString()
  phone?: string;

  @IsOptional()
  @IsEmail()
  email?: string;

  @IsOptional()
  @IsString()
  @MaxLength(200)
  address?: string;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  terms?: string;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(365)
  leadDays?: number | null;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(365)
  termDays?: number | null;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  note?: string;
}
