-- CreateEnum
CREATE TYPE "ApprovalType" AS ENUM ('DISCOUNT', 'PRICE_OVERRIDE', 'CUSTOM_ITEM', 'CREDIT_SALE', 'REFUND');

-- CreateEnum
CREATE TYPE "ApprovalStatus" AS ENUM ('PENDING', 'APPROVED', 'REJECTED', 'USED');

-- AlterEnum
ALTER TYPE "PaymentMethod" ADD VALUE 'POINTS';

-- AlterTable
ALTER TABLE "Business" ADD COLUMN     "cashierCanOverridePrice" BOOLEAN NOT NULL DEFAULT false,
ADD COLUMN     "loyaltyEnabled" BOOLEAN NOT NULL DEFAULT false,
ADD COLUMN     "pointValue" DECIMAL(10,2) NOT NULL DEFAULT 1,
ADD COLUMN     "pointsPerAmount" DECIMAL(10,2) NOT NULL DEFAULT 100;

-- AlterTable
ALTER TABLE "Order" ADD COLUMN     "approvalIds" TEXT[],
ADD COLUMN     "exchangeOfId" TEXT;

-- AlterTable
ALTER TABLE "Sale" ADD COLUMN     "pointsEarned" INTEGER NOT NULL DEFAULT 0,
ADD COLUMN     "pointsRedeemed" INTEGER NOT NULL DEFAULT 0,
ADD COLUMN     "shiftId" TEXT;

-- AlterTable
ALTER TABLE "Customer" ADD COLUMN     "groupId" TEXT,
ADD COLUMN     "points" INTEGER NOT NULL DEFAULT 0,
ADD COLUMN     "receiptConsent" BOOLEAN NOT NULL DEFAULT false;

-- CreateTable
CREATE TABLE "CustomerGroup" (
    "id" TEXT NOT NULL,
    "businessId" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "discountPercent" INTEGER NOT NULL DEFAULT 0,
    "wholesale" BOOLEAN NOT NULL DEFAULT false,

    CONSTRAINT "CustomerGroup_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "ApprovalRequest" (
    "id" TEXT NOT NULL,
    "businessId" TEXT NOT NULL,
    "requestedById" TEXT NOT NULL,
    "requestedBy" TEXT NOT NULL,
    "type" "ApprovalType" NOT NULL,
    "amount" DECIMAL(10,2) NOT NULL,
    "summary" TEXT NOT NULL,
    "status" "ApprovalStatus" NOT NULL DEFAULT 'PENDING',
    "decidedBy" TEXT,
    "decidedAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "ApprovalRequest_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "CustomerGroup_businessId_name_key" ON "CustomerGroup"("businessId", "name");

-- CreateIndex
CREATE INDEX "ApprovalRequest_businessId_status_createdAt_idx" ON "ApprovalRequest"("businessId", "status", "createdAt");

-- AddForeignKey
ALTER TABLE "Customer" ADD CONSTRAINT "Customer_groupId_fkey" FOREIGN KEY ("groupId") REFERENCES "CustomerGroup"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "CustomerGroup" ADD CONSTRAINT "CustomerGroup_businessId_fkey" FOREIGN KEY ("businessId") REFERENCES "Business"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ApprovalRequest" ADD CONSTRAINT "ApprovalRequest_businessId_fkey" FOREIGN KEY ("businessId") REFERENCES "Business"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

