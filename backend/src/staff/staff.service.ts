import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { hashPassword } from '../common/passwords';
import * as crypto from 'crypto';
import { PrismaService } from '../prisma/prisma.service';
import { audit } from '../common/audit';
import { assertRoom } from '../license/limits';
import { requireVerified } from '../auth/verified';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { MailService } from '../mail/mail.service';
import { InviteStaffDto, UpdateStaffRoleDto } from './dto/staff.dto';

const SELECT_SAFE_FIELDS = { id: true, name: true, email: true, role: true, isActive: true, createdAt: true, staffRoleId: true, staffRole: { select: { name: true } } };

@Injectable()
export class StaffService {
  constructor(
    private prisma: PrismaService,
    private mail: MailService,
  ) {}

  findAll(businessId: string) {
    return this.prisma.user.findMany({ where: { businessId }, select: SELECT_SAFE_FIELDS, orderBy: { createdAt: 'asc' } });
  }

  async invite(businessId: string, inviterUserId: string, dto: InviteStaffDto) {
    await requireVerified(this.prisma, inviterUserId);
    await assertRoom(this.prisma, businessId, 'users');
    const email = dto.email.trim().toLowerCase();
    const existing = await this.prisma.user.findUnique({ where: { email } });
    if (existing) throw new ConflictException('An account with this email already exists');

    const business = await this.prisma.business.findUnique({ where: { id: businessId } });
    const inviter = await this.prisma.user.findUnique({ where: { id: inviterUserId } });

    const staffRole = dto.staffRoleId ? await this.prisma.staffRole.findFirst({ where: { id: dto.staffRoleId, businessId } }) : null;
    if (dto.staffRoleId && !staffRole) throw new BadRequestException('Role not found');
    const role = staffRole ? staffRole.baseRole : dto.role;
    const tempPassword = crypto.randomBytes(12).toString('base64url');
    const hashed = await hashPassword(tempPassword);

    const user = await this.prisma.user.create({
      data: { name: dto.name, email, password: hashed, role, businessId, staffRoleId: staffRole?.id },
      select: SELECT_SAFE_FIELDS,
    });

    const emailSent = await this.mail.sendStaffInvite({
      to: email,
      staffName: dto.name,
      businessName: business?.name ?? 'your business',
      inviterName: inviter?.name ?? 'An admin',
      tempPassword,
      role: staffRole?.name ?? dto.role,
    });

    return { ...user, emailSent, temporaryPassword: emailSent ? undefined : tempPassword };
  }

  async updateRole(businessId: string, targetUserId: string, dto: UpdateStaffRoleDto, by?: AuthUser) {
    await this.assertTargetInBusiness(businessId, targetUserId);
    const staffRole = dto.staffRoleId ? await this.prisma.staffRole.findFirst({ where: { id: dto.staffRoleId, businessId } }) : null;
    if (dto.staffRoleId && !staffRole) throw new BadRequestException('Role not found');
    const changed = await this.prisma.user.update({ where: { id: targetUserId }, data: { role: staffRole ? staffRole.baseRole : dto.role, staffRoleId: staffRole?.id ?? null }, select: SELECT_SAFE_FIELDS });
    if (by) await audit(this.prisma, by, 'STAFF', `${changed.name} is now ${staffRole?.name ?? dto.role}`, targetUserId);
    return changed;
  }

  async setActive(businessId: string, targetUserId: string, isActive: boolean, requestingUserId: string, by?: AuthUser) {
    if (targetUserId === requestingUserId) {
      throw new BadRequestException('You cannot deactivate your own account');
    }
    await this.assertTargetInBusiness(businessId, targetUserId);
    if (isActive) await assertRoom(this.prisma, businessId, 'users');
    const changed = await this.prisma.user.update({ where: { id: targetUserId }, data: { isActive }, select: SELECT_SAFE_FIELDS });
    if (!isActive) await this.prisma.session.updateMany({ where: { userId: targetUserId, revokedAt: null }, data: { revokedAt: new Date() } });
    if (by) await audit(this.prisma, by, 'STAFF', `${isActive ? 'Restored' : 'Suspended'} ${changed.name}`, targetUserId);
    return changed;
  }

  async remove(businessId: string, targetUserId: string, requestingUserId: string) {
    if (targetUserId === requestingUserId) {
      throw new BadRequestException('You cannot delete your own account here - use Settings to delete your own account');
    }
    await this.assertTargetInBusiness(businessId, targetUserId);
    await this.prisma.user.delete({ where: { id: targetUserId } });
    return { success: true };
  }

  private async assertTargetInBusiness(businessId: string, userId: string) {
    const target = await this.prisma.user.findUnique({ where: { id: userId } });
    if (!target) throw new NotFoundException('Staff member not found');
    if (target.businessId !== businessId) throw new ForbiddenException();
    if (target.role === 'OWNER') throw new ForbiddenException('Cannot modify the business owner');
  }
}
