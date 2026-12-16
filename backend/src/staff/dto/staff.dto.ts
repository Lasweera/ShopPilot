import { IsEmail, IsIn, IsNotEmpty, IsOptional, IsUUID } from 'class-validator';

export class InviteStaffDto {
  @IsNotEmpty()
  name: string;

  @IsEmail()
  email: string;

  @IsIn(['ADMIN', 'MANAGER', 'CASHIER', 'INVENTORY', 'ACCOUNTANT'])
  role: 'ADMIN' | 'MANAGER' | 'CASHIER' | 'INVENTORY';

  // Instead of the plain role: one the owner made. Its base role wins.
  @IsOptional()
  @IsUUID()
  staffRoleId?: string;
}

export class UpdateStaffRoleDto {
  @IsIn(['ADMIN', 'MANAGER', 'CASHIER', 'INVENTORY', 'ACCOUNTANT'])
  role: 'ADMIN' | 'MANAGER' | 'CASHIER' | 'INVENTORY';

  // Instead of the plain role: one the owner made. Its base role wins.
  @IsOptional()
  @IsUUID()
  staffRoleId?: string;
}
