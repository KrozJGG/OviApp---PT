-- AlterEnum
ALTER TYPE "tipo_evento" ADD VALUE IF NOT EXISTS 'PARTO';

-- CreateEnum
CREATE TYPE "tipo_encaste" AS ENUM ('MONTA_NATURAL', 'INSEMINACION');

-- CreateEnum
CREATE TYPE "estado_ciclo_reproductivo" AS ENUM ('PROGRAMADO', 'ACTIVO', 'FINALIZADO', 'CANCELADO');

-- CreateEnum
CREATE TYPE "vigor_cria" AS ENUM ('EXCELENTE', 'BUENO', 'DEBIL');

-- CreateTable
CREATE TABLE "ciclo_reproductivo" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "id_predio" UUID NOT NULL,
    "id_madre" UUID NOT NULL,
    "id_padre" UUID,
    "id_creador" UUID NOT NULL,
    "tipo_encaste" "tipo_encaste" NOT NULL,
    "fecha_encaste" TIMESTAMPTZ(6) NOT NULL,
    "fecha_parto_estimada" DATE NOT NULL,
    "estado" "estado_ciclo_reproductivo" NOT NULL DEFAULT 'ACTIVO',
    "observaciones" TEXT,
    "id_evento_encaste" UUID,
    "id_evento_parto" UUID,
    "encaste_confirmado_en" TIMESTAMPTZ(6),
    "id_confirmador_encaste" UUID,
    "fecha_parto" TIMESTAMPTZ(6),
    "dias_gestacion" INTEGER,
    "observaciones_parto" TEXT,
    "id_registrador_parto" UUID,
    "motivo_cancelacion" TEXT,
    "cancelado_en" TIMESTAMPTZ(6),
    "created_at" TIMESTAMPTZ(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(6) NOT NULL,

    CONSTRAINT "ciclo_reproductivo_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "cria_parto" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "id_ciclo" UUID NOT NULL,
    "id_animal" UUID NOT NULL,
    "orden" INTEGER NOT NULL,
    "peso_nacer_kg" DECIMAL(6,2),
    "vigor" "vigor_cria" NOT NULL,
    "created_at" TIMESTAMPTZ(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "cria_parto_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "ciclo_reproductivo_id_predio_estado_idx" ON "ciclo_reproductivo"("id_predio", "estado");

-- CreateIndex
CREATE INDEX "ciclo_reproductivo_id_predio_id_madre_estado_idx" ON "ciclo_reproductivo"("id_predio", "id_madre", "estado");

-- CreateIndex
CREATE INDEX "ciclo_reproductivo_id_predio_fecha_parto_estimada_idx" ON "ciclo_reproductivo"("id_predio", "fecha_parto_estimada");

-- Indice unico parcial: garantiza a lo sumo un ciclo vigente (PROGRAMADO o ACTIVO) por hembra.
CREATE UNIQUE INDEX "uq_ciclo_madre_vigente"
ON "ciclo_reproductivo"("id_madre")
WHERE "estado" IN ('PROGRAMADO', 'ACTIVO');

-- CreateIndex
CREATE INDEX "cria_parto_id_ciclo_idx" ON "cria_parto"("id_ciclo");

-- CreateIndex
CREATE UNIQUE INDEX "uq_cria_parto_animal" ON "cria_parto"("id_ciclo", "id_animal");

-- AddForeignKey
ALTER TABLE "ciclo_reproductivo" ADD CONSTRAINT "ciclo_reproductivo_id_predio_fkey"
FOREIGN KEY ("id_predio") REFERENCES "predio"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ciclo_reproductivo" ADD CONSTRAINT "ciclo_reproductivo_id_madre_fkey"
FOREIGN KEY ("id_madre") REFERENCES "animal"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ciclo_reproductivo" ADD CONSTRAINT "ciclo_reproductivo_id_padre_fkey"
FOREIGN KEY ("id_padre") REFERENCES "animal"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ciclo_reproductivo" ADD CONSTRAINT "ciclo_reproductivo_id_creador_fkey"
FOREIGN KEY ("id_creador") REFERENCES "usuario"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ciclo_reproductivo" ADD CONSTRAINT "ciclo_reproductivo_id_confirmador_encaste_fkey"
FOREIGN KEY ("id_confirmador_encaste") REFERENCES "usuario"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ciclo_reproductivo" ADD CONSTRAINT "ciclo_reproductivo_id_registrador_parto_fkey"
FOREIGN KEY ("id_registrador_parto") REFERENCES "usuario"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ciclo_reproductivo" ADD CONSTRAINT "ciclo_reproductivo_id_evento_encaste_fkey"
FOREIGN KEY ("id_evento_encaste") REFERENCES "evento"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ciclo_reproductivo" ADD CONSTRAINT "ciclo_reproductivo_id_evento_parto_fkey"
FOREIGN KEY ("id_evento_parto") REFERENCES "evento"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "cria_parto" ADD CONSTRAINT "cria_parto_id_ciclo_fkey"
FOREIGN KEY ("id_ciclo") REFERENCES "ciclo_reproductivo"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "cria_parto" ADD CONSTRAINT "cria_parto_id_animal_fkey"
FOREIGN KEY ("id_animal") REFERENCES "animal"("id") ON DELETE CASCADE ON UPDATE CASCADE;
