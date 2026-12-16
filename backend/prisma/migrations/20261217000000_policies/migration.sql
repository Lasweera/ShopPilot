-- AlterTable
ALTER TABLE "Business" ADD COLUMN     "allowNegativeStock" BOOLEAN NOT NULL DEFAULT false;

-- AlterTable
ALTER TABLE "Device" ADD COLUMN     "clockSkewSec" INTEGER;

-- AlterTable
ALTER TABLE "ReturnLine" ADD COLUMN     "disposition" TEXT;

