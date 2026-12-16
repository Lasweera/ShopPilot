import { MovementType, Prisma } from '@prisma/client';
import { AsyncLocalStorage } from 'async_hooks';

/** The device the current request came from, so every ledger line can say where it was made. */
export const requestDevice = new AsyncLocalStorage<string | undefined>();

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
    data: { ...rest, deviceId: requestDevice.getStore(), inventoryId: batch.id, itemId: batch.itemId, batchNumber: batch.batchNumber },
  });
}
