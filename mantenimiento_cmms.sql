-- ============================================================================
-- KRAEM ERP | MÓDULO 1.7 MANTENIMIENTO CMMS & ANDON
-- Tablas: public.mtto_planes_preventivos, public.mtto_ordenes_servicio
-- Ejecutar una sola vez en Supabase -> SQL Editor
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.mtto_planes_preventivos (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  planta_id integer DEFAULT 1,
  codigo text NOT NULL UNIQUE,
  asset_tipo text NOT NULL DEFAULT 'PRENSA',
  machine_id bigint REFERENCES public.mes_machines(id) ON DELETE SET NULL,
  machine_code text,
  machine_name text,
  area_nombre text,
  mold_id bigint REFERENCES public.molds(id) ON DELETE SET NULL,
  mold_code text,
  nombre_servicio text NOT NULL,
  categoria text NOT NULL DEFAULT 'HIDRAULICO',
  frecuencia_dias integer NOT NULL DEFAULT 30,
  checklist_items jsonb NOT NULL DEFAULT '[]'::jsonb,
  ultimo_servicio_at timestamptz,
  proximo_servicio date NOT NULL,
  responsable_empleado_id uuid,
  responsable_nombre text,
  duracion_estimada_min integer DEFAULT 60,
  estatus text NOT NULL DEFAULT 'ACTIVO',
  notas text,
  created_by text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.mtto_ordenes_servicio (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  planta_id integer DEFAULT 1,
  folio text NOT NULL UNIQUE,
  tipo text NOT NULL DEFAULT 'CORRECTIVO',
  plan_id bigint REFERENCES public.mtto_planes_preventivos(id) ON DELETE SET NULL,
  asset_tipo text NOT NULL DEFAULT 'PRENSA',
  machine_id bigint REFERENCES public.mes_machines(id) ON DELETE SET NULL,
  machine_code text,
  machine_name text,
  area_nombre text,
  mold_id bigint REFERENCES public.molds(id) ON DELETE SET NULL,
  mold_code text,
  prioridad text NOT NULL DEFAULT 'ALTA',
  maquina_detenida boolean NOT NULL DEFAULT false,
  categoria_falla text NOT NULL DEFAULT 'MECANICO',
  sintoma text NOT NULL,
  descripcion text,
  reportado_por text,
  reportado_email text,
  tecnico_empleado_id uuid,
  tecnico_user_id uuid,
  tecnico_nombre text,
  tecnico_email text,
  tarea_erp_id bigint REFERENCES public.erp_tareas(id) ON DELETE SET NULL,
  estatus text NOT NULL DEFAULT 'ABIERTO',
  fecha_reporte timestamptz NOT NULL DEFAULT now(),
  fecha_inicio_atencion timestamptz,
  fecha_cierre timestamptz,
  tiempo_respuesta_min numeric(10,2),
  tiempo_reparacion_min numeric(10,2),
  tiempo_paro_min numeric(10,2) DEFAULT 0,
  causa_raiz text,
  accion_realizada text,
  refacciones_usadas text,
  costo_refacciones numeric(12,2) DEFAULT 0,
  checklist_resultado jsonb NOT NULL DEFAULT '[]'::jsonb,
  foto_falla_url text,
  foto_reparacion_url text,
  validado_produccion_por text,
  validado_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Índices para filtros frecuentes, KPIs y bitácora por prensa
CREATE INDEX IF NOT EXISTS idx_mtto_planes_proximo ON public.mtto_planes_preventivos (proximo_servicio);
CREATE INDEX IF NOT EXISTS idx_mtto_planes_machine ON public.mtto_planes_preventivos (machine_id);

CREATE INDEX IF NOT EXISTS idx_mtto_ot_estatus_prio ON public.mtto_ordenes_servicio (estatus, prioridad);
CREATE INDEX IF NOT EXISTS idx_mtto_ot_machine_fecha ON public.mtto_ordenes_servicio (machine_id, fecha_reporte DESC);
CREATE INDEX IF NOT EXISTS idx_mtto_ot_tipo_fecha ON public.mtto_ordenes_servicio (tipo, fecha_reporte DESC);
CREATE INDEX IF NOT EXISTS idx_mtto_ot_plan ON public.mtto_ordenes_servicio (plan_id);

-- Seguridad RLS & Grants
ALTER TABLE public.mtto_planes_preventivos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.mtto_ordenes_servicio ENABLE ROW LEVEL SECURITY;

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.mtto_planes_preventivos TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.mtto_ordenes_servicio TO authenticated;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO authenticated;

DROP POLICY IF EXISTS "mtto_planes_select_auth" ON public.mtto_planes_preventivos;
DROP POLICY IF EXISTS "mtto_planes_insert_auth" ON public.mtto_planes_preventivos;
DROP POLICY IF EXISTS "mtto_planes_update_auth" ON public.mtto_planes_preventivos;
DROP POLICY IF EXISTS "mtto_planes_delete_auth" ON public.mtto_planes_preventivos;

CREATE POLICY "mtto_planes_select_auth" ON public.mtto_planes_preventivos FOR SELECT TO authenticated USING ((select auth.uid()) IS NOT NULL);
CREATE POLICY "mtto_planes_insert_auth" ON public.mtto_planes_preventivos FOR INSERT TO authenticated WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY "mtto_planes_update_auth" ON public.mtto_planes_preventivos FOR UPDATE TO authenticated USING ((select auth.uid()) IS NOT NULL) WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY "mtto_planes_delete_auth" ON public.mtto_planes_preventivos FOR DELETE TO authenticated USING ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS "mtto_ot_select_auth" ON public.mtto_ordenes_servicio;
DROP POLICY IF EXISTS "mtto_ot_insert_auth" ON public.mtto_ordenes_servicio;
DROP POLICY IF EXISTS "mtto_ot_update_auth" ON public.mtto_ordenes_servicio;
DROP POLICY IF EXISTS "mtto_ot_delete_auth" ON public.mtto_ordenes_servicio;

CREATE POLICY "mtto_ot_select_auth" ON public.mtto_ordenes_servicio FOR SELECT TO authenticated USING ((select auth.uid()) IS NOT NULL);
CREATE POLICY "mtto_ot_insert_auth" ON public.mtto_ordenes_servicio FOR INSERT TO authenticated WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY "mtto_ot_update_auth" ON public.mtto_ordenes_servicio FOR UPDATE TO authenticated USING ((select auth.uid()) IS NOT NULL) WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY "mtto_ot_delete_auth" ON public.mtto_ordenes_servicio FOR DELETE TO authenticated USING ((select auth.uid()) IS NOT NULL);
