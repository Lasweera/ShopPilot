import { MovementType, Prisma } from '@prisma/client';

type Movement = {
  businessId: string;
  batch: { id: string; itemId: string; batchNumber: string };
  type: MovementType;
  quantity: number; // signed: positive adds stock
  userId?: string;
  reason?: string;
  reference?: string; // the order or purchase that caused it
  clientRef?: string;
};

/** Writes one line of the stock ledger. Call it in the same transaction as the stock change. */
export function recordMovement(tx: Prisma.TransactionClient, m: Movement) {
  const { batch, ...rest } = m;
  return tx.stockMovement.create({
    data: { ...rest, inventoryId: batch.id, itemId: batch.itemId, batchNumber: batch.batchNumber },
  });
}
