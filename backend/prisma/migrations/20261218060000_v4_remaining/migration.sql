-- AlterTable
ALTER TABLE "Business" ADD COLUMN     "dateFormat" TEXT NOT NULL DEFAULT 'YMD',
ADD COLUMN     "features" TEXT[] DEFAULT ARRAY[]::TEXT[],
ADD COLUMN     "nextTaxFrom" TIMESTAMP(3),
ADD COLUMN     "nextTaxRate" DECIMAL(5,2),
ADD COLUMN     "numberFormat" TEXT NOT NULL DEFAULT 'PLAIN',
ADD COLUMN     "paymentTypes" TEXT[] DEFAULT ARRAY[]::TEXT[];

-- AlterTable
ALTER TABLE "Item" ADD COLUMN     "attributes" JSONB;

-- AlterTable
ALTER TABLE "Payment" ADD COLUMN     "label" TEXT;

-- AlterTable
ALTER TABLE "StockMovement" ADD COLUMN     "deviceId" TEXT;

