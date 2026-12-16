ALTER TYPE "PaymentMethod" ADD VALUE 'BANK_TRANSFER' BEFORE 'OTHER';

ALTER TABLE "Business"
  ADD COLUMN "address" TEXT,
  ADD COLUMN "phone" TEXT,
  ADD COLUMN "receiptFooter" TEXT,
  ADD COLUMN "cashierMaxDiscountPercent" INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN "cashierCanAddCustomItem" BOOLEAN NOT NULL DEFAULT false;

ALTER TABLE "Item" ADD COLUMN "sku" TEXT, ADD COLUMN "barcode" TEXT;
CREATE UNIQUE INDEX "Item_businessId_sku_key" ON "Item"("businessId", "sku");
CREATE UNIQUE INDEX "Item_businessId_barcode_key" ON "Item"("businessId", "barcode");

ALTER TABLE "OrderItem"
  ALTER COLUMN "itemId" DROP NOT NULL,
  ADD COLUMN "name" TEXT,
  ADD COLUMN "discount" DECIMAL(10,2) NOT NULL DEFAULT 0;
