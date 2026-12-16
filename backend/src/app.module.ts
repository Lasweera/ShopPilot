import { Module } from '@nestjs/common';
import { ConfigModule } from '@nestjs/config';
import { APP_GUARD } from '@nestjs/core';
import { ThrottlerModule, ThrottlerGuard } from '@nestjs/throttler';

import './common/decimal';
import { AppController } from './app.controller';
import { AuditModule } from './audit/audit.module';
import { BranchesModule } from './branches/branches.module';
import { ExternalModule } from './external/external.module';
import { InsightsModule } from './insights/insights.module';
import { ReceiptsModule } from './receipts/receipts.module';
import { SupportModule } from './support/support.module';
import { HelpersModule } from './helpers/helpers.module';
import { LicenseModule } from './license/license.module';
import { AdminModule } from './admin/admin.module';
import { SpecialOrdersModule } from './special-orders/special-orders.module';
import { ApprovalsModule } from './approvals/approvals.module';
import { PurchasingModule } from './purchasing/purchasing.module';

import { PrismaModule } from './prisma/prisma.module';
import { MailModule } from './mail/mail.module';
import { AuthModule } from './auth/auth.module';
import { BusinessModule } from './business/business.module';
import { ItemsModule } from './items/items.module';
import { InventoryModule } from './inventory/inventory.module';
import { SuppliersModule } from './suppliers/suppliers.module';
import { PurchasesModule } from './purchases/purchases.module';
import { OrdersModule } from './orders/orders.module';
import { StaffModule } from './staff/staff.module';
import { ReportsModule } from './reports/reports.module';
import { ReturnsModule } from './returns/returns.module';
import { StockModule } from './stock/stock.module';
import { ExpensesModule } from './expenses/expenses.module';
import { ShiftsModule } from './shifts/shifts.module';
import { CustomersModule } from './customers/customers.module';

@Module({
  imports: [
    ConfigModule.forRoot({ isGlobal: true }),

    // Global rate limit: 100 requests/minute/IP. AuthController overrides
    // this with a much stricter limit on login/register specifically.
    // Rate limits stay on everywhere except the automated tests, which sign in far more often than a person.
    ThrottlerModule.forRoot({ throttlers: [{ ttl: 60_000, limit: 100 }], skipIf: () => process.env.NODE_ENV === 'test' }),

    PrismaModule,
    MailModule,
    AuthModule,
    BusinessModule,
    ItemsModule,
    InventoryModule,
    SuppliersModule,
    PurchasesModule,
    OrdersModule,
    StaffModule,
    ReportsModule,
    ReturnsModule,
    StockModule,
    ExpensesModule,
    ShiftsModule,
    CustomersModule,
    AuditModule,
    BranchesModule,
    ExternalModule,
    InsightsModule,
    ReceiptsModule,
    ApprovalsModule,
    SpecialOrdersModule,
    LicenseModule,
    HelpersModule,
    SupportModule,
    AdminModule,
    PurchasingModule,
  ],

  controllers: [AppController],

  providers: [{ provide: APP_GUARD, useClass: ThrottlerGuard }],
})
export class AppModule {}