-- AlterEnum
ALTER TYPE "Role" ADD VALUE 'INVENTORY';

-- AlterTable
ALTER TABLE "Business" ADD COLUMN     "receiptHeader" TEXT,
ADD COLUMN     "receiptShowCashier" BOOLEAN NOT NULL DEFAULT true,
ADD COLUMN     "receiptShowLogo" BOOLEAN NOT NULL DEFAULT true;

-- AlterTable
ALTER TABLE "Item" ADD COLUMN     "fractional" BOOLEAN NOT NULL DEFAULT false,
ADD COLUMN     "packName" TEXT,
ADD COLUMN     "packSize" DECIMAL(12,3);

-- AlterTable
ALTER TABLE "AuditLog" ADD COLUMN     "deviceName" TEXT;

-- AlterTable
ALTER TABLE "Branch" ADD COLUMN     "transferCost" DECIMAL(10,2) NOT NULL DEFAULT 0;

