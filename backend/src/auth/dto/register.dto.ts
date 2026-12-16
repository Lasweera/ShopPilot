import { IsEmail, IsNotEmpty, IsOptional, IsString, MaxLength, MinLength } from 'class-validator';

// Registering creates a brand-new Business (tenant) plus its first
// user, who becomes the OWNER. logoBase64 is optional - a client can
// register without branding and add a logo later from Settings.
export class RegisterDto {
  @IsOptional()
  @IsString()
  @MaxLength(64)
  deviceId?: string;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  deviceName?: string;

  @IsNotEmpty()
  businessName: string;

  @IsOptional()
  @IsString()
  logoBase64?: string;

  @IsNotEmpty()
  name: string;

  @IsEmail()
  email: string;

  @MinLength(8)
  password: string;
}
