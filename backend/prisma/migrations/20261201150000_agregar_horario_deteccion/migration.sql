-- Agrega configuracion de horario diario de deteccion y pausa manual por dispositivo edge.
ALTER TABLE "dispositivo_edge"
  ADD COLUMN "horario_deteccion" JSONB,
  ADD COLUMN "deteccion_pausada" BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN "pausada_hasta" TIMESTAMPTZ(6),
  ADD COLUMN "horario_deteccion_updated_at" TIMESTAMPTZ(6);
