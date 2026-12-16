-- CreateEnum
CREATE TYPE "SpecialOrderStatus" AS ENUM ('OPEN', 'ORDERED', 'READY', 'COLLECTED', 'CANCELLED');

-- AlterEnum
ALTER TYPE "PaymentMethod" ADD VALUE 'DEPOSIT';

-- CreateTable
CREATE TABLE "SpecialOrder" (
    "id" TEXT NOT NULL,
    "businessId" TEXT NOT NULL,
    "number" INTEGER NOT NULL,
    "customerId" TEXT NOT NULL,
    "status" "SpecialOrderStatus" NOT NULL DEFAULT 'OPEN',
    "expectedAt" TIMESTAMP(3),
    "note" TEXT,
    "orderId" TEXT,
    "clientRef" TEXT NOT NULL,
    "userId" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "SpecialOrder_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "SpecialOrderLine" (
    "id" TEXT NOT NULL,
    "specialOrderId" TEXT NOT NULL,
    "itemId" TEXT,
    "name" TEXT NOT NULL,
    "quantity" DECIMAL(10,3) NOT NULL,
    "unitPrice" DECIMAL(10,2) NOT NULL,

    CONSTRAINT "SpecialOrderLine_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "SpecialOrderPayment" (
    "id" TEXT NOT NULL,
    "businessId" TEXT NOT NULL,
    "specialOrderId" TEXT NOT NULL,
    "amount" DECIMAL(10,2) NOT NULL,
    "method" "PaymentMethod" NOT NULL,
    "userId" TEXT,
    "clientRef" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "SpecialOrderPayment_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "SpecialOrder_businessId_clientRef_key" ON "SpecialOrder"("businessId", "clientRef");

-- CreateIndex
CREATE UNIQUE INDEX "SpecialOrder_businessId_number_key" ON "SpecialOrder"("businessId", "number");

-- CreateIndex
CREATE INDEX "SpecialOrderLine_specialOrderId_idx" ON "SpecialOrderLine"("specialOrderId");

-- CreateIndex
CREATE INDEX "SpecialOrderPayment_businessId_createdAt_idx" ON "SpecialOrderPayment"("businessId", "createdAt");

-- CreateIndex
CREATE UNIQUE INDEX "SpecialOrderPayment_specialOrderId_clientRef_key" ON "SpecialOrderPayment"("specialOrderId", "clientRef");

-- AddForeignKey
ALTER TABLE "SpecialOrder" ADD CONSTRAINT "SpecialOrder_businessId_fkey" FOREIGN KEY ("businessId") REFERENCES "Business"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "SpecialOrder" ADD CONSTRAINT "SpecialOrder_customerId_fkey" FOREIGN KEY ("customerId") REFERENCES "Customer"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "SpecialOrderLine" ADD CONSTRAINT "SpecialOrderLine_specialOrderId_fkey" FOREIGN KEY ("specialOrderId") REFERENCES "SpecialOrder"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "SpecialOrderPayment" ADD CONSTRAINT "SpecialOrderPayment_specialOrderId_fkey" FOREIGN KEY ("specialOrderId") REFERENCES "SpecialOrder"("id") ON DELETE CASCADE ON UPDATE CASCADE;

