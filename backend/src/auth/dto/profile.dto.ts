import { IsNotEmpty, IsOptional, IsString, MinLength } from 'class-validator';

export class UpdateProfileDto {
  @IsOptional()
  @IsString()
  @IsNotEmpty()
  name?: string;

  // Raw base64 (no data: URI prefix) of a small, client-resized JPEG/PNG.
  @IsOptional()
  @IsString()
  avatarBase64?: string;
}

export class ChangePasswordDto {
  @IsNotEmpty()
  currentPassword: string;

  @MinLength(8)
  newPassword: string;
}

export class DeleteAccountDto {
  @IsNotEmpty()
  password: string;
}
