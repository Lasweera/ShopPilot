import { Body, Controller, Module, Post, UseGuards } from '@nestjs/common';
import { Throttle } from '@nestjs/throttler';
import { IsIn, IsNotEmpty, IsString, MaxLength } from 'class-validator';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { PrismaService } from '../prisma/prisma.service';

class SupportDto {
  @IsIn(['PAYMENT', 'ACTIVATION', 'ACCOUNT', 'PRODUCT', 'OTHER'])
  category: string;

  @IsString()
  @IsNotEmpty()
  @MaxLength(2000)
  message: string;
}

// Open to everyone signed in, including a shop whose licence is not live: those are the people who need help.
@UseGuards(JwtAuthGuard)
@Controller('support')
class SupportController {
  constructor(private db: PrismaService) {}

  @Post()
  @Throttle({ default: { limit: 5, ttl: 60_000 } })
  async ask(@CurrentUser() u: AuthUser, @Body() dto: SupportDto) {
    const user = await this.db.user.findUniqueOrThrow({ where: { id: u.userId }, select: { name: true, email: true } });
    const row = await this.db.supportRequest.create({ data: { businessId: u.businessId, email: user.email, name: user.name, category: dto.category, message: dto.message.trim() } });
    return { id: row.id, status: row.status };
  }
}

@Module({ controllers: [SupportController] })
export class SupportModule {}
