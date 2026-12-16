-- AlterEnum
ALTER TYPE "Role" ADD VALUE 'ACCOUNTANT';

-- AlterTable
ALTER TABLE "Business" ADD COLUMN     "locale" TEXT NOT NULL DEFAULT 'en',
ADD COLUMN     "shopCategory" TEXT,
ADD COLUMN     "timezone" TEXT NOT NULL DEFAULT 'Asia/Colombo';

-- AlterTable
ALTER TABLE "Item" ADD COLUMN     "isSample" BOOLEAN NOT NULL DEFAULT false;

