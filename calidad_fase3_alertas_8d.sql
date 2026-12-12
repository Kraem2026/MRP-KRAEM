-- ============================================================================
-- KRAEM ERP by GO·ON — Calidad Bloque 3:
-- Alertas de Calidad (Quality Alerts), Desviaciones/Concesiones y NCR 8D
-- ============================================================================

-- 1. Alertas de Calidad (Quality Alerts para piso)
CREATE TABLE IF NOT EXISTS public.calidad_alertas (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    folio text NOT NULL UNIQUE,
    planta_id integer REFERENCES public.plantas(id),
    part_id bigint REFERENCES public.parts(id) ON DELETE SET NULL,
    part_number text NOT NULL,
    part_name text,
    cliente text,
    lot_number text,
    area text,
    maquina text,
    wms_location text,
    defecto text NOT NULL,
    severidad text NOT NULL DEFAULT 'ALTA'
        CHECK (severidad IN ('CRITICA', 'ALTA', 'MEDIA')),
    origen text NOT NULL DEFAULT 'INTERNO'
        CHECK (origen IN ('CLIENTE', 'INTERNO', 'PROVEEDOR', 'AUDITORIA')),
    descripcion_falla text NOT NULL,
    criterio_ok text NOT NULL,
    criterio_nok text NOT NULL,
    accion_contencion text NOT NULL,
    fecha_inicio date NOT NULL DEFAULT current_date,
    fecha_vigencia date,
    estatus text NOT NULL DEFAULT 'ACTIVA'
        CHECK (estatus IN ('ACTIVA', 'VENCIDA', 'CERRADA')),
    foto_ok_url text,
    foto_nok_url text,
    emitida_por text,
    created_by uuid,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_calidad_alertas_estatus
    ON public.calidad_alertas (estatus, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_calidad_alertas_part
    ON public.calidad_alertas (part_id)
    WHERE part_id IS NOT NULL;

-- 2. Desviaciones / Concesiones Temporales
CREATE TABLE IF NOT EXISTS public.calidad_desviaciones (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    folio text NOT NULL UNIQUE,
    planta_id integer REFERENCES public.plantas(id),
    part_id bigint REFERENCES public.parts(id) ON DELETE SET NULL,
    part_number text NOT NULL,
    part_name text,
    cliente text,
    tipo text NOT NULL DEFAULT 'INTERNA'
        CHECK (tipo IN ('INTERNA', 'CLIENTE', 'PROVEEDOR')),
    motivo text NOT NULL,
    especificacion_original text NOT NULL,
    especificacion_temporal text NOT NULL,
    cantidad_limite integer,
    lot_number text,
    area text,
    maquina text,
    wms_location text,
    fecha_inicio date NOT NULL DEFAULT current_date,
    fecha_vencimiento date NOT NULL,
    estatus text NOT NULL DEFAULT 'PENDIENTE'
        CHECK (estatus IN ('PENDIENTE', 'APROBADA', 'RECHAZADA', 'VENCIDA', 'CERRADA')),
    solicitado_por text,
    aprobado_por text,
    aprobado_at timestamptz,
    comentarios_autorizacion text,
    created_by uuid,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_calidad_desv_estatus
    ON public.calidad_desviaciones (estatus, fecha_vencimiento);

CREATE INDEX IF NOT EXISTS idx_calidad_desv_part
    ON public.calidad_desviaciones (part_id)
    WHERE part_id IS NOT NULL;

-- 3. Reportes de No Conformidad y Acciones Correctivas 8D (NCR)
CREATE TABLE IF NOT EXISTS public.calidad_ncr_8d (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    folio text NOT NULL UNIQUE,
    planta_id integer REFERENCES public.plantas(id),
    origen text NOT NULL DEFAULT 'INTERNO'
        CHECK (origen IN ('CLIENTE', 'INTERNO', 'PROVEEDOR', 'CUARENTENA_WMS', 'AUDITORIA')),
    severidad text NOT NULL DEFAULT 'MAYOR'
        CHECK (severidad IN ('CRITICA', 'MAYOR', 'MENOR')),
    part_id bigint REFERENCES public.parts(id) ON DELETE SET NULL,
    part_number text NOT NULL,
    part_name text,
    cliente text,
    lot_number text,
    area text,
    maquina text,
    wms_location text,
    defecto text NOT NULL,
    cantidad_afectada numeric(12, 2) DEFAULT 0,
    estatus text NOT NULL DEFAULT 'ABIERTA'
        CHECK (estatus IN ('ABIERTA', 'CONTENCION', 'ANALISIS', 'IMPLEMENTACION', 'VERIFICACION', 'CERRADA')),
    lider_email text,
    fecha_compromiso date,
    d1_equipo text,
    d2_problema text NOT NULL,
    d3_contencion text,
    d4_causa_raiz text,
    d5_acciones_correctivas text,
    d6_implementacion text,
    d7_prevencion text,
    d8_cierre text,
    acciones_json jsonb NOT NULL DEFAULT '[]'::jsonb,
    foto_ok_url text,
    foto_nok_url text,
    cerrada_por text,
    cerrada_at timestamptz,
    created_by uuid,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_calidad_8d_estatus
    ON public.calidad_ncr_8d (estatus, fecha_compromiso);

CREATE INDEX IF NOT EXISTS idx_calidad_8d_part
    ON public.calidad_ncr_8d (part_id)
    WHERE part_id IS NOT NULL;

-- 4. Seguridad RLS y Grants explícitos para authenticated
ALTER TABLE public.calidad_alertas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.calidad_desviaciones ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.calidad_ncr_8d ENABLE ROW LEVEL SECURITY;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.calidad_alertas TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.calidad_desviaciones TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.calidad_ncr_8d TO authenticated;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO authenticated;

-- Políticas calidad_alertas
DROP POLICY IF EXISTS calidad_alertas_select_auth ON public.calidad_alertas;
CREATE POLICY calidad_alertas_select_auth ON public.calidad_alertas
    FOR SELECT TO authenticated
    USING ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_alertas_insert_auth ON public.calidad_alertas;
CREATE POLICY calidad_alertas_insert_auth ON public.calidad_alertas
    FOR INSERT TO authenticated
    WITH CHECK ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_alertas_update_auth ON public.calidad_alertas;
CREATE POLICY calidad_alertas_update_auth ON public.calidad_alertas
    FOR UPDATE TO authenticated
    USING ((select auth.uid()) IS NOT NULL)
    WITH CHECK ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_alertas_delete_auth ON public.calidad_alertas;
CREATE POLICY calidad_alertas_delete_auth ON public.calidad_alertas
    FOR DELETE TO authenticated
    USING ((select auth.uid()) IS NOT NULL);

-- Políticas calidad_desviaciones
DROP POLICY IF EXISTS calidad_desv_select_auth ON public.calidad_desviaciones;
CREATE POLICY calidad_desv_select_auth ON public.calidad_desviaciones
    FOR SELECT TO authenticated
    USING ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_desv_insert_auth ON public.calidad_desviaciones;
CREATE POLICY calidad_desv_insert_auth ON public.calidad_desviaciones
    FOR INSERT TO authenticated
    WITH CHECK ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_desv_update_auth ON public.calidad_desviaciones;
CREATE POLICY calidad_desv_update_auth ON public.calidad_desviaciones
    FOR UPDATE TO authenticated
    USING ((select auth.uid()) IS NOT NULL)
    WITH CHECK ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_desv_delete_auth ON public.calidad_desviaciones;
CREATE POLICY calidad_desv_delete_auth ON public.calidad_desviaciones
    FOR DELETE TO authenticated
    USING ((select auth.uid()) IS NOT NULL);

-- Políticas calidad_ncr_8d
DROP POLICY IF EXISTS calidad_8d_select_auth ON public.calidad_ncr_8d;
CREATE POLICY calidad_8d_select_auth ON public.calidad_ncr_8d
    FOR SELECT TO authenticated
    USING ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_8d_insert_auth ON public.calidad_ncr_8d;
CREATE POLICY calidad_8d_insert_auth ON public.calidad_ncr_8d
    FOR INSERT TO authenticated
    WITH CHECK ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_8d_update_auth ON public.calidad_ncr_8d;
CREATE POLICY calidad_8d_update_auth ON public.calidad_ncr_8d
    FOR UPDATE TO authenticated
    USING ((select auth.uid()) IS NOT NULL)
    WITH CHECK ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS calidad_8d_delete_auth ON public.calidad_ncr_8d;
CREATE POLICY calidad_8d_delete_auth ON public.calidad_ncr_8d
    FOR DELETE TO authenticated
    USING ((select auth.uid()) IS NOT NULL);
