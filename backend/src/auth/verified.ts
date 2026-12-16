import { ForbiddenException } from '@nestjs/common';
import type { PrismaService } from '../prisma/prisma.service';

const mailIsSetUp = () => !!(process.env.SMTP_HOST && process.env.SMTP_PORT && process.env.SMTP_USER && process.env.SMTP_PASS);

/**
 * Sensitive account actions need a checked email address. Where the server cannot
 * send email at all there is no way to check one, so this stays out of the way.
 */
export async function requireVerified(prisma: PrismaService, userId: string) {
  if (!mailIsSetUp()) return;
  const user = await prisma.user.findUnique({ where: { id: userId }, select: { emailVerifiedAt: true } });
  if (!user?.emailVerifiedAt) {
    throw new ForbiddenException({ statusCode: 403, code: 'EMAIL_NOT_VERIFIED', message: 'Check your email address first. Open Settings and enter the code we sent you.' });
  }
}
