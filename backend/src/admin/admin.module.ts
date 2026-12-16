import { Body, CanActivate, Controller, ExecutionContext, Get, Injectable, Module, Param, ParseUUIDPipe, Post, Put, Query, Req, SetMetadata, UnauthorizedException, UseGuards, createParamDecorator } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { JwtModule } from '@nestjs/jwt';
import { Throttle } from '@nestjs/throttler';
import { IsBoolean, IsEmail, IsIn, IsInt, IsNotEmpty, IsNumber, IsOptional, IsString, Matches, Max, MaxLength, Min } from 'class-validator';
import type { Request } from 'express';
import { Admin, AdminService } from './admin.service';
import { BusinessModule } from '../business/business.module';

const ROLES = 'adminRoles';
const AdminRoles = (...roles: string[]) => SetMetadata(ROLES, roles);
const CurrentAdmin = createParamDecorator((_: unknown, ctx: ExecutionContext): Admin => ctx.switchToHttp().getRequest().admin);

/** The admin's own sign-in, separate from the shops' accounts. */
@Injectable()
class AdminGuard implements CanActivate {
  constructor(
    private admins: AdminService,
    private reflector: Reflector,
  ) {}

  async canActivate(ctx: ExecutionContext) {
    const req = ctx.switchToHttp().getRequest<Request & { admin?: Admin }>();
    const header = req.headers.authorization ?? '';
    if (!header.startsWith('Bearer ')) throw new UnauthorizedException('Sign in');
    const admin = await this.admins.verify(header.slice(7));
    admin.ip = req.ip;
    const roles = this.reflector.getAllAndOverride<string[] | undefined>(ROLES, [ctx.getHandler(), ctx.getClass()]);
    if (roles && !roles.includes(admin.role) && admin.role !== 'SUPER_ADMIN') throw new UnauthorizedException('Your role cannot do this');
    req.admin = admin;
    return true;
  }
}

class LoginDto {
  @IsEmail()
  email: string;

  @IsString()
  @MaxLength(200)
  password: string;

  @Matches(/^\d{6}$/)
  code: string;
}

class ReasonDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(300)
  reason: string;
}

class RefundDto {
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0.01)
  amount: number;

  @IsString()
  @IsNotEmpty()
  @MaxLength(300)
  reason: string;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  reference?: string;
}

class SupportUpdateDto {
  @IsIn(['OPEN', 'IN_PROGRESS', 'CLOSED'])
  status: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  note?: string;
}

class PlanDto {
  @Matches(/^[a-z0-9-]{2,30}$/)
  code: string;

  @IsString()
  @IsNotEmpty()
  @MaxLength(60)
  name: string;

  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0)
  amount: number;

  @IsOptional()
  @IsString()
  @MaxLength(3)
  currency?: string;

  @IsInt()
  @Min(1)
  @Max(1000)
  maxDevices: number;

  @IsInt()
  @Min(1)
  @Max(1000)
  maxUsers: number;

  @IsInt()
  @Min(1)
  @Max(1000)
  maxBranches: number;

  @IsOptional()
  @IsBoolean()
  active?: boolean;
}

// Its own address space, its own tokens and roles. Nothing here is reachable with a shop login.
@Controller('admin')
class AdminController {
  constructor(private admin: AdminService) {}

  @Post('login')
  @Throttle({ default: { limit: 8, ttl: 60_000 } })
  login(@Body() dto: LoginDto, @Req() req: Request) {
    return this.admin.login(dto.email, dto.password, dto.code, req.ip);
  }

  @Get('dashboard')
  @UseGuards(AdminGuard)
  dashboard() {
    return this.admin.dashboard();
  }

  @Get('payments')
  @UseGuards(AdminGuard)
  @AdminRoles('FINANCE')
  payments(@Query('status') status?: string) {
    return this.admin.payments(status);
  }

  @Get('payments/:id/receipt')
  @UseGuards(AdminGuard)
  @AdminRoles('FINANCE')
  receipt(@Param('id') id: string) {
    return this.admin.receipt(id);
  }

  @Post('payments/:id/approve')
  @UseGuards(AdminGuard)
  @AdminRoles('FINANCE')
  approve(@CurrentAdmin() a: Admin, @Param('id') id: string) {
    return this.admin.approve(a, id);
  }

  @Post('payments/:id/reject')
  @UseGuards(AdminGuard)
  @AdminRoles('FINANCE')
  reject(@CurrentAdmin() a: Admin, @Param('id') id: string, @Body() dto: ReasonDto) {
    return this.admin.reject(a, id, dto.reason);
  }

  @Get('businesses')
  @UseGuards(AdminGuard)
  @AdminRoles('SUPPORT', 'FINANCE')
  businesses(@Query('q') q?: string) {
    return this.admin.businesses(q);
  }

  @Get('licenses')
  @UseGuards(AdminGuard)
  @AdminRoles('SUPPORT', 'FINANCE')
  licenses() {
    return this.admin.licenses();
  }

  @Get('licenses/:id')
  @UseGuards(AdminGuard)
  @AdminRoles('SUPPORT', 'FINANCE')
  license(@Param('id') id: string) {
    return this.admin.licenseDetail(id);
  }

  @Post('licenses/:id/resend')
  @UseGuards(AdminGuard)
  @AdminRoles('SUPPORT', 'FINANCE')
  resend(@CurrentAdmin() a: Admin, @Param('id') id: string) {
    return this.admin.resend(a, id);
  }

  // Only the top role may take a licence away, and always with a reason.
  @Post('licenses/:id/suspend')
  @UseGuards(AdminGuard)
  @AdminRoles()
  suspend(@CurrentAdmin() a: Admin, @Param('id') id: string, @Body() dto: ReasonDto) {
    return this.admin.setStatus(a, id, 'SUSPENDED', dto.reason);
  }

  @Post('licenses/:id/reactivate')
  @UseGuards(AdminGuard)
  @AdminRoles()
  reactivate(@CurrentAdmin() a: Admin, @Param('id') id: string, @Body() dto: ReasonDto) {
    return this.admin.setStatus(a, id, 'ACTIVE', dto.reason);
  }

  @Post('licenses/:id/revoke')
  @UseGuards(AdminGuard)
  @AdminRoles()
  revoke(@CurrentAdmin() a: Admin, @Param('id') id: string, @Body() dto: ReasonDto) {
    return this.admin.setStatus(a, id, 'REVOKED', dto.reason);
  }

  @Post('devices/:businessId/:id/deactivate')
  @UseGuards(AdminGuard)
  @AdminRoles('SUPPORT')
  deactivate(@CurrentAdmin() a: Admin, @Param('businessId') businessId: string, @Param('id') id: string, @Body() dto: ReasonDto) {
    return this.admin.deactivateDevice(a, businessId, id, dto.reason);
  }

  @Get('plans')
  @UseGuards(AdminGuard)
  plans() {
    return this.admin.plans();
  }

  @Put('plans')
  @UseGuards(AdminGuard)
  @AdminRoles()
  savePlan(@CurrentAdmin() a: Admin, @Body() dto: PlanDto) {
    return this.admin.savePlan(a, dto);
  }

  @Post('orders/:id/refund')
  @UseGuards(AdminGuard)
  @AdminRoles('FINANCE')
  refund(@CurrentAdmin() a: Admin, @Param('id') id: string, @Body() dto: RefundDto) {
    return this.admin.recordRefund(a, id, dto.amount, dto.reason, dto.reference);
  }

  @Get('licenses/:id/refunds')
  @UseGuards(AdminGuard)
  @AdminRoles('SUPPORT', 'FINANCE')
  refunds(@Param('id') id: string) {
    return this.admin.refunds(id);
  }

  @Get('support')
  @UseGuards(AdminGuard)
  @AdminRoles('SUPPORT')
  support(@Query('status') status?: string) {
    return this.admin.supportList(status);
  }

  @Post('support/:id')
  @UseGuards(AdminGuard)
  @AdminRoles('SUPPORT')
  supportUpdate(@CurrentAdmin() a: Admin, @Param('id') id: string, @Body() dto: SupportUpdateDto) {
    return this.admin.supportUpdate(a, id, dto.status, dto.note);
  }

  @Get('export/businesses')
  @UseGuards(AdminGuard)
  @AdminRoles()
  exportBusinesses(@CurrentAdmin() a: Admin) {
    return this.admin.exportBusinesses(a);
  }

  // A whole shop's records, for when its owner asks for them. Top role only, with a reason; a POST so the reason stays out of URLs and logs.
  @Post('businesses/:id/export')
  @UseGuards(AdminGuard)
  @AdminRoles()
  @Throttle({ default: { limit: 6, ttl: 60_000 } })
  exportBusiness(@CurrentAdmin() a: Admin, @Param('id', ParseUUIDPipe) id: string, @Body() dto: ReasonDto) {
    return this.admin.exportBusiness(a, id, dto.reason);
  }

  @Get('audit')
  @UseGuards(AdminGuard)
  @AdminRoles('FINANCE')
  audit(@Query('q') q?: string) {
    return this.admin.audit(q);
  }
}

@Module({
  imports: [
    BusinessModule,
    JwtModule.register({
      // Never the shops' secret: a shop token can't pass here, nor an admin token there.
      secret: (process.env.ADMIN_JWT_SECRET ?? (process.env.JWT_SECRET ?? '') + '-admin').padEnd(32, '-'),
      signOptions: { expiresIn: '30m' },
    }),
  ],
  controllers: [AdminController],
  providers: [AdminService, AdminGuard],
})
export class AdminModule {}
