-- ============================================================================
-- KRAEM ERP by GO·ON — Calidad Bloque 1: Plan de Control por N/P (IATF 16949)
-- y Registro de Mediciones Validadas en Vivo
-- ============================================================================

-- 1. Catálogo de Características del Plan de Control por Número de Parte
CREATE TABLE IF NOT EXISTS public.calidad_control_plan (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    part_id bigint NOT NULL REFERENCES public.parts(id) ON DELETE CASCADE,
    orden integer NOT NULL DEFAULT 10,
    proceso text NOT NULL DEFAULT 'INYECCION',
    caracteristica text NOT NULL,
    categoria text NOT NULL DEFAULT 'DIMENSIONAL'
        CHECK (categoria IN ('DIMENSIONAL', 'PESO', 'VISUAL', 'FUNCIONAL', 'MATERIAL', 'EMPAQUE')),
    criticidad text NOT NULL DEFAULT 'MAYOR'
        CHECK (criticidad IN ('CC', 'SC', 'MAYOR', 'MENOR')),
    tipo_evaluacion text NOT NULL DEFAULT 'NUMERICO'
        CHECK (tipo_evaluacion IN ('NUMERICO', 'OK_NOK', 'TEXTO')),
    nominal numeric(12, 4),
    tol_min numeric(12, 4),
    tol_max numeric(12, 4),
    unidad text DEFAULT 'mm',
    criterio_visual text,
    metodo_medicion text NOT NULL DEFAULT 'Vernier Digital',
    tamano_muestra text NOT NULL DEFAULT '5 pzas',
    frecuencia text NOT NULL DEFAULT 'Inicio de turno / Cada 2 hrs',
    aplica_primera_pieza boolean NOT NULL DEFAULT true,
    aplica_en_proceso boolean NOT NULL DEFAULT true,
    plan_reaccion text NOT NULL DEFAULT 'Detener prensa, retener lotes desde último chequeo en CUA-01 y notificar a Supervisor de Calidad.',
    revision text NOT NULL DEFAULT 'Rev. 00',
    activo boolean NOT NULL DEFAULT true,
    created_by uuid,
    created_by_email text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_calidad_cp_part_activo
    ON public.calidad_control_plan (part_id, activo, orden);

CREATE INDEX IF NOT EXISTS idx_calidad_cp_criticidad
    ON public.calidad_control_plan (criticidad)
    WHERE activo = true;

-- 2. Bitácora de Mediciones Validadas contra Plan de Control (1ª Pieza e Inspección de Lote)
CREATE TABLE IF NOT EXISTS public.calidad_inspeccion_mediciones (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    planta_id integer REFERENCES public.plantas(id),
    origen text NOT NULL
        CHECK (origen IN ('PRIMERA_PIEZA', 'INSPECCION_LOTE', 'AUDITORIA_PROCESO')),
    inspeccion_produccion_id uuid REFERENCES public.inspeccion_produccion(id) ON DELETE SET NULL,
    checklist_execution_id bigint REFERENCES public.checklist_executions(id) ON DELETE SET NULL,
    part_id bigint NOT NULL REFERENCES public.parts(id) ON DELETE RESTRICT,
    control_plan_id bigint REFERENCES public.calidad_control_plan(id) ON DELETE SET NULL,
    lot_number text,
    maquina text,
    turno integer,
    caracteristica text NOT NULL,
    criticidad text NOT NULL DEFAULT 'MAYOR',
    tipo_evaluacion text NOT NULL DEFAULT 'NUMERICO',
    nominal numeric(12, 4),
    tol_min numeric(12, 4),
    tol_max numeric(12, 4),
    unidad text,
    valor_medido numeric(12, 4),
    valor_texto text,
    conforme boolean NOT NULL,
    plan_reaccion_aplicado text,
    inspector_email text,
    inspector_nombre text,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_calidad_med_part_created
    ON public.calidad_inspeccion_mediciones (part_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_calidad_med_insp_prod
    ON public.calidad_inspeccion_mediciones (inspeccion_produccion_id)
    WHERE inspeccion_produccion_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_calidad_med_chk_exec
    ON public.calidad_inspeccion_mediciones (checklist_execution_id)
    WHERE checklist_execution_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_calidad_med_noconforme
    ON public.calidad_inspeccion_mediciones (conforme, created_at DESC)
    WHERE conforme = false;

-- 3. Extensión no destructiva a inspeccion_produccion para trazabilidad de Lote WMS y Conformidad CP
ALTER TABLE public.inspeccion_produccion
    ADD COLUMN IF NOT EXISTS lot_number text,
    ADD COLUMN IF NOT EXISTS control_plan_conforme boolean;

-- 4. Seguridad RLS y Grants explícitos para authenticated (sin SECURITY DEFINER ni auth.role())
ALTER TABLE public.calidad_control_plan ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.calidad_inspeccion_mediciones ENABLE ROW LEVEL SECURITY;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.calidad_control_plan TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.calidad_inspeccion_mediciones TO authenticated;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO authenticated;

DROP POLICY IF EXISTS calidad_cp_select_auth ON public.calidad_control_plan;
CREATE POLICY calidad_cp_select_auth ON public.calidad_control_plan
    FOR SELECT TO authenticated
    USING ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_cp_insert_auth ON public.calidad_control_plan;
CREATE POLICY calidad_cp_insert_auth ON public.calidad_control_plan
    FOR INSERT TO authenticated
    WITH CHECK ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_cp_update_auth ON public.calidad_control_plan;
CREATE POLICY calidad_cp_update_auth ON public.calidad_control_plan
    FOR UPDATE TO authenticated
    USING ((select auth.uid()) IS NOT NULL)
    WITH CHECK ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_cp_delete_auth ON public.calidad_control_plan;
CREATE POLICY calidad_cp_delete_auth ON public.calidad_control_plan
    FOR DELETE TO authenticated
    USING ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_med_select_auth ON public.calidad_inspeccion_mediciones;
CREATE POLICY calidad_med_select_auth ON public.calidad_inspeccion_mediciones
    FOR SELECT TO authenticated
    USING ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_med_insert_auth ON public.calidad_inspeccion_mediciones;
CREATE POLICY calidad_med_insert_auth ON public.calidad_inspeccion_mediciones
    FOR INSERT TO authenticated
    WITH CHECK ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_med_update_auth ON public.calidad_inspeccion_mediciones;
CREATE POLICY calidad_med_update_auth ON public.calidad_inspeccion_mediciones
    FOR UPDATE TO authenticated
    USING ((select auth.uid()) IS NOT NULL)
    WITH CHECK ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_med_delete_auth ON public.calidad_inspeccion_mediciones;
CREATE POLICY calidad_med_delete_auth ON public.calidad_inspeccion_mediciones
    FOR DELETE TO authenticated
    USING ((select auth.uid()) IS NOT NULL);
