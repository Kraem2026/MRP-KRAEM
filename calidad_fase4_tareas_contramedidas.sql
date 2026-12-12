-- ============================================================================
-- KRAEM ERP by GO·ON — Calidad Bloque 4 / Transversal:
-- Bandeja Personal de Tareas, Asignación de Contramedidas desde Alertas/8D
-- y Métricas SLA (Tiempo de Inicio, Tiempo de Cierre y Tareas Atrasadas)
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.erp_tareas (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    folio text NOT NULL UNIQUE,
    planta_id integer REFERENCES public.plantas(id),
    modulo text NOT NULL DEFAULT 'CALIDAD',
    tipo text NOT NULL DEFAULT 'CONTRAMEDIDA_ALERTA'
        CHECK (tipo IN ('CONTRAMEDIDA_ALERTA', 'RESPUESTA_8D', 'ACCION_CORRECTIVA', 'DESVIACION', 'GENERAL')),
    alerta_id bigint REFERENCES public.calidad_alertas(id) ON DELETE SET NULL,
    ncr_8d_id bigint REFERENCES public.calidad_ncr_8d(id) ON DELETE SET NULL,
    referencia_folio text,
    part_id bigint REFERENCES public.parts(id) ON DELETE SET NULL,
    part_number text,
    area text,
    maquina text,
    titulo text NOT NULL,
    descripcion text NOT NULL,
    prioridad text NOT NULL DEFAULT 'ALTA'
        CHECK (prioridad IN ('CRITICA', 'ALTA', 'MEDIA', 'BAJA')),
    asignado_empleado_id uuid REFERENCES public.rh_empleados(id) ON DELETE SET NULL,
    asignado_user_id uuid,
    asignado_nombre text NOT NULL,
    asignado_email text,
    asignado_por_user_id uuid,
    asignado_por_email text,
    asignado_por_nombre text,
    fecha_asignacion timestamptz NOT NULL DEFAULT now(),
    fecha_max_inicio timestamptz NOT NULL,
    fecha_compromiso date,
    fecha_inicio_real timestamptz,
    fecha_cierre_real timestamptz,
    tiempo_respuesta_horas numeric(10, 2),
    tiempo_cierre_horas numeric(10, 2),
    inicio_a_tiempo boolean,
    cierre_a_tiempo boolean,
    estatus text NOT NULL DEFAULT 'PENDIENTE'
        CHECK (estatus IN ('PENDIENTE', 'EN_PROCESO', 'EN_VALIDACION', 'COMPLETADA', 'RECHAZADA')),
    respuesta_contramedida text,
    causa_raiz_resp text,
    accion_permanente_resp text,
    evidencia_foto_url text,
    validado_por text,
    validado_at timestamptz,
    comentario_validacion text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_erp_tareas_asignado_user
    ON public.erp_tareas (asignado_user_id, estatus, fecha_max_inicio);

CREATE INDEX IF NOT EXISTS idx_erp_tareas_asignado_emp
    ON public.erp_tareas (asignado_empleado_id, estatus);

CREATE INDEX IF NOT EXISTS idx_erp_tareas_alerta
    ON public.erp_tareas (alerta_id)
    WHERE alerta_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_erp_tareas_8d
    ON public.erp_tareas (ncr_8d_id)
    WHERE ncr_8d_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_erp_tareas_estatus_sla
    ON public.erp_tareas (estatus, fecha_max_inicio, fecha_compromiso);

ALTER TABLE public.erp_tareas ENABLE ROW LEVEL SECURITY;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.erp_tareas TO authenticated;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO authenticated;

DROP POLICY IF EXISTS erp_tareas_select_auth ON public.erp_tareas;
CREATE POLICY erp_tareas_select_auth ON public.erp_tareas
    FOR SELECT TO authenticated
    USING ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS erp_tareas_insert_auth ON public.erp_tareas;
CREATE POLICY erp_tareas_insert_auth ON public.erp_tareas
    FOR INSERT TO authenticated
    WITH CHECK ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS erp_tareas_update_auth ON public.erp_tareas;
CREATE POLICY erp_tareas_update_auth ON public.erp_tareas
    FOR UPDATE TO authenticated
    USING ((select auth.uid()) IS NOT NULL)
    WITH CHECK ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS erp_tareas_delete_auth ON public.erp_tareas;
CREATE POLICY erp_tareas_delete_auth ON public.erp_tareas
    FOR DELETE TO authenticated
    USING ((select auth.uid()) IS NOT NULL);
