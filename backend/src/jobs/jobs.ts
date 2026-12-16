import { CallHandler, Controller, ExecutionContext, Get, Injectable, Module, NestInterceptor, NotFoundException, Param, UseGuards } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { lastValueFrom, Observable, of } from 'rxjs';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { PrismaService } from '../prisma/prisma.service';

/** A job still "running" after this long was cut off, for instance by a restart. */
const GIVE_UP_AFTER_MS = 30 * 60_000;

/**
 * Lets a slow endpoint run in the background. Without the `x-background` header nothing changes;
 * with it the caller gets `{ jobId }` at once and reads the outcome from GET /jobs/:id.
 * Guards (sign-in, role) have already run by the time this does.
 */
@Injectable()
export class BackgroundInterceptor implements NestInterceptor {
  constructor(private prisma: PrismaService) {}

  async intercept(context: ExecutionContext, next: CallHandler): Promise<Observable<unknown>> {
    const req = context.switchToHttp().getRequest<{ headers: Record<string, unknown>; user: AuthUser }>();
    if (!req.headers['x-background']) return next.handle();
    const { businessId, userId } = req.user;
    await this.prisma.job.deleteMany({ where: { businessId, createdAt: { lt: new Date(Date.now() - 7 * 86_400_000) } } });
    const job = await this.prisma.job.create({ data: { businessId, userId } });
    void lastValueFrom(next.handle())
      .then((result) => this.prisma.job.update({ where: { id: job.id }, data: { status: 'DONE', result: JSON.parse(JSON.stringify(result ?? null)) ?? Prisma.JsonNull } }))
      .catch((e: Error & { getStatus?: () => number }) => {
        if (!e.getStatus) console.error('Background job failed', e);
        return this.prisma.job.update({ where: { id: job.id }, data: { status: 'FAILED', error: e.getStatus ? e.message : 'It could not be finished. Try again.' } });
      })
      .catch((e) => console.error('Could not record a background job', e));
    return of({ jobId: job.id });
  }
}

@Controller('jobs')
@UseGuards(JwtAuthGuard)
export class JobsController {
  constructor(private prisma: PrismaService) {}

  @Get(':id')
  async one(@CurrentUser() user: AuthUser, @Param('id') id: string) {
    // Only the person who started it: the result can hold what their role may see.
    const job = await this.prisma.job.findFirst({ where: { id, businessId: user.businessId, userId: user.userId } });
    if (!job) throw new NotFoundException('That job was not found');
    if (job.status === 'RUNNING' && Date.now() - job.createdAt.getTime() > GIVE_UP_AFTER_MS) return { status: 'FAILED', error: 'It was interrupted. Try again.' };
    return { status: job.status, result: job.result, error: job.error };
  }
}

@Module({ controllers: [JobsController] })
export class JobsModule {}
