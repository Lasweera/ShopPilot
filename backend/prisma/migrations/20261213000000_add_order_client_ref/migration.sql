-- AlterTable
ALTER TABLE "Order" ADD COLUMN     "clientRef" TEXT;

-- CreateIndex
CREATE UNIQUE INDEX "Order_businessId_clientRef_key" ON "Order"("businessId", "clientRef");
