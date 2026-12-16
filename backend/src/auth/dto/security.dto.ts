import { IsEmail, IsNotEmpty, IsOptional, IsString, Matches, MaxLength, MinLength } from 'class-validator';

export class RefreshDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(200)
  refreshToken: string;
}

export class CodeDto {
  @Matches(/^\d{6}$/, { message: 'The code is six digits' })
  code: string;
}

export class MfaOffDto {
  @IsString()
  @MaxLength(200)
  password: string;

  @IsOptional()
  @IsString()
  @MaxLength(10)
  code?: string;
}

export class ForgotDto {
  @IsEmail()
  email: string;
}

export class ResetDto {
  @IsEmail()
  email: string;

  @Matches(/^\d{6}$/, { message: 'The code is six digits' })
  code: string;

  @IsString()
  @MinLength(8)
  @MaxLength(100)
  newPassword: string;
}
