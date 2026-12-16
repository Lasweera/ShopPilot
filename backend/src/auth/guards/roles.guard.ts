import { CanActivate, ExecutionContext, Injectable } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { Role } from '@prisma/client';
import { ROLES_KEY } from '../decorators/roles.decorator';

// The read-only accountant can look, never change. Money records need their own list because
// their routes already name the roles allowed.
const ACCOUNTANT_MONEY = ['ReportsController', 'ExpensesController', 'ShiftsController', 'CustomersController', 'SuppliersController', 'PurchasingController', 'PurchasesController'];
const ACCOUNTANT_OPEN = ['ItemsController', 'InventoryController', 'BusinessController', 'OrdersController', 'ReturnsController', 'BranchesController', 'StockController'];

const STOCK_MAY_READ = ['ItemsController', 'InventoryController', 'BusinessController', 'SuppliersController', 'BranchesController', 'PurchasesController'];

@Injectable()
export class RolesGuard implements CanActivate {
  constructor(private reflector: Reflector) {}

  canActivate(context: ExecutionContext): boolean {
    const requiredRoles = this.reflector.getAllAndOverride<Role[]>(ROLES_KEY, [context.getHandler(), context.getClass()]);
    const { user, method } = context.switchToHttp().getRequest();
    if (user?.role === 'ACCOUNTANT') {
      const cls = context.getClass().name;
      if (method !== 'GET') return false;
      // Anything that names its roles stays closed unless it is one of the money records.
      return requiredRoles && requiredRoles.length > 0 ? ACCOUNTANT_MONEY.includes(cls) && !requiredRoles.every((r) => r === 'OWNER') : [...ACCOUNTANT_MONEY, ...ACCOUNTANT_OPEN].includes(cls);
    }
    if (requiredRoles && requiredRoles.length > 0) return requiredRoles.includes(user?.role);
    // Routes open to all staff are closed to the stock role unless listed here,
    // so a new route is never open to it by accident.
    if (user?.role !== 'INVENTORY') return true;
    return method === 'GET' && STOCK_MAY_READ.includes(context.getClass().name);
  }
}
