-- AlterTable
ALTER TABLE "Business" ADD COLUMN     "publicReceipts" BOOLEAN NOT NULL DEFAULT false;

-- AlterTable
ALTER TABLE "Item" ADD COLUMN     "warrantyMonths" INTEGER;

-- AlterTable
ALTER TABLE "Sale" ADD COLUMN     "shareToken" TEXT;

-- CreateIndex
CREATE UNIQUE INDEX "Sale_shareToken_key" ON "Sale"("shareToken");

