-- ============================================================================
-- KRAEM ERP by GO·ON — Calidad Bloque 3B:
-- Extensión para Área/Nave, Ubicación WMS y Evidencia Fotográfica OK / NG
-- ============================================================================

ALTER TABLE public.calidad_alertas
    ADD COLUMN IF NOT EXISTS area text,
    ADD COLUMN IF NOT EXISTS wms_location text,
    ADD COLUMN IF NOT EXISTS foto_ok_url text,
    ADD COLUMN IF NOT EXISTS foto_nok_url text;

ALTER TABLE public.calidad_ncr_8d
    ADD COLUMN IF NOT EXISTS area text,
    ADD COLUMN IF NOT EXISTS wms_location text,
    ADD COLUMN IF NOT EXISTS foto_ok_url text,
    ADD COLUMN IF NOT EXISTS foto_nok_url text;

ALTER TABLE public.calidad_desviaciones
    ADD COLUMN IF NOT EXISTS area text,
    ADD COLUMN IF NOT EXISTS maquina text,
    ADD COLUMN IF NOT EXISTS wms_location text;
