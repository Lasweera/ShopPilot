-- AlterTable
ALTER TABLE "Customer" ADD COLUMN     "clientRef" TEXT;

-- CreateIndex
CREATE UNIQUE INDEX "Customer_businessId_clientRef_key" ON "Customer"("businessId", "clientRef");

