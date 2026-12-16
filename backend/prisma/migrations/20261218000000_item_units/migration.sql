-- AlterTable
ALTER TABLE "OrderItem" ADD COLUMN     "unitFactor" DECIMAL(12,3) NOT NULL DEFAULT 1,
ADD COLUMN     "unitName" TEXT;

-- CreateTable
CREATE TABLE "ItemUnit" (
    "id" TEXT NOT NULL,
    "itemId" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "factor" DECIMAL(12,3) NOT NULL,
    "price" DECIMAL(10,2),

    CONSTRAINT "ItemUnit_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "ItemUnit_itemId_name_key" ON "ItemUnit"("itemId", "name");

-- AddForeignKey
ALTER TABLE "ItemUnit" ADD CONSTRAINT "ItemUnit_itemId_fkey" FOREIGN KEY ("itemId") REFERENCES "Item"("id") ON DELETE CASCADE ON UPDATE CASCADE;

