ALTER TABLE "Shift" ADD COLUMN "expectedCard" DECIMAL(10,2), ADD COLUMN "countedCard" DECIMAL(10,2),
  ADD COLUMN "expectedBank" DECIMAL(10,2), ADD COLUMN "countedBank" DECIMAL(10,2),
  ADD COLUMN "expectedOther" DECIMAL(10,2), ADD COLUMN "countedOther" DECIMAL(10,2),
  ADD COLUMN "reviewedBy" TEXT, ADD COLUMN "reviewedAt" TIMESTAMP(3);
