import { ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { audit } from '../common/audit';
import { PrismaService } from '../prisma/prisma.service';
import { ImportSuppliersDto } from './dto/import-suppliers.dto';
import { CreateSupplierDto } from './dto/create-supplier.dto';
import { UpdateSupplierDto } from './dto/update-supplier.dto';

@Injectable()
export class SuppliersService {
  constructor(private prisma: PrismaService) {}

  create(businessId: string, dto: CreateSupplierDto) {
    return this.prisma.supplier.create({ data: { ...dto, businessId } });
  }

  /** Adds suppliers, or updates the one with the same name. */
  async import(user: AuthUser, dto: ImportSuppliersDto) {
    const { businessId } = user;
    const errors: { row: number; message: string }[] = [];
    let created = 0;
    let updated = 0;
    for (const [index, data] of dto.rows.entries()) {
      try {
        const existing = await this.prisma.supplier.findFirst({ where: { businessId, name: { equals: data.name, mode: 'insensitive' } } });
        if (existing) {
          await this.prisma.supplier.update({ where: { id: existing.id }, data });
          updated++;
        } else {
          await this.prisma.supplier.create({ data: { ...data, businessId } });
          created++;
        }
      } catch (err) {
        errors.push({ row: index + 1, message: (err as Error).message });
      }
    }
    await audit(this.prisma, user, 'IMPORT', `${created} suppliers added, ${updated} updated, ${errors.length} rejected`);
    return { created, updated, errors };
  }

  findAll(businessId: string) {
    return this.prisma.supplier.findMany({ where: { businessId }, orderBy: { name: 'asc' } });
  }

  async findOne(businessId: string, id: string) {
    const supplier = await this.prisma.supplier.findUnique({ where: { id } });
    if (!supplier) throw new NotFoundException('Supplier not found');
    if (supplier.businessId !== businessId) throw new ForbiddenException();
    return supplier;
  }

  async update(businessId: string, id: string, dto: UpdateSupplierDto) {
    await this.findOne(businessId, id);
    return this.prisma.supplier.update({ where: { id }, data: dto });
  }

  async remove(businessId: string, id: string) {
    await this.findOne(businessId, id);
    return this.prisma.supplier.delete({ where: { id } });
  }
}
