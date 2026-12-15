-- ============================================================================
-- KRAEM ERP | MÓDULO 1.7 MANTENIMIENTO CMMS & ANDON (COMPLETO)
-- Tablas: mtto_planes_preventivos, mtto_ordenes_servicio,
--         mtto_horometros_log, mtto_refacciones, mtto_refacciones_movimientos
-- Script 100% idempotente. Ejecutar en Supabase -> SQL Editor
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
  mold_name text,
  nombre_servicio text NOT NULL,
  categoria text NOT NULL DEFAULT 'HIDRAULICO',
  criterio_pm text NOT NULL DEFAULT 'DUAL',
  frecuencia_dias integer NOT NULL DEFAULT 30,
  frecuencia_horas numeric(10,2),
  frecuencia_disparos bigint,
  horas_ultimo_pm numeric(12,2) NOT NULL DEFAULT 0,
  disparos_ultimo_pm bigint NOT NULL DEFAULT 0,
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

-- Columnas adicionales si ya existía la tabla base
ALTER TABLE public.mtto_planes_preventivos
  ADD COLUMN IF NOT EXISTS criterio_pm text NOT NULL DEFAULT 'DUAL',
  ADD COLUMN IF NOT EXISTS frecuencia_horas numeric(10,2),
  ADD COLUMN IF NOT EXISTS frecuencia_disparos bigint,
  ADD COLUMN IF NOT EXISTS horas_ultimo_pm numeric(12,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS disparos_ultimo_pm bigint NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS mold_name text;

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

-- Bitácora de Horómetro de Prensas y Disparos de Moldes
CREATE TABLE IF NOT EXISTS public.mtto_horometros_log (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  planta_id integer DEFAULT 1,
  fecha date NOT NULL DEFAULT CURRENT_DATE,
  turno integer,
  machine_id bigint REFERENCES public.mes_machines(id) ON DELETE SET NULL,
  machine_code text,
  machine_name text,
  area_nombre text,
  mold_id bigint REFERENCES public.molds(id) ON DELETE SET NULL,
  mold_code text,
  mold_name text,
  horas_corridas numeric(10,2) NOT NULL DEFAULT 0,
  disparos_realizados bigint NOT NULL DEFAULT 0,
  origen text NOT NULL DEFAULT 'MANUAL',
  run_id bigint,
  registrado_por text,
  notas text,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- Catálogo / Inventario de Refacciones (MRO)
CREATE TABLE IF NOT EXISTS public.mtto_refacciones (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  planta_id integer DEFAULT 1,
  codigo text NOT NULL UNIQUE,
  nombre text NOT NULL,
  categoria text NOT NULL DEFAULT 'MECANICO',
  ubicacion text,
  unidad text NOT NULL DEFAULT 'PZA',
  stock_actual numeric(12,2) NOT NULL DEFAULT 0,
  stock_minimo numeric(12,2) NOT NULL DEFAULT 2,
  stock_maximo numeric(12,2) DEFAULT 10,
  costo_unitario numeric(12,2) NOT NULL DEFAULT 0,
  proveedor text,
  numero_parte_fab text,
  maquinas_compatibles text,
  activo boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Kardex / Movimientos de Refacciones (Entradas, Salidas a OT, Ajustes)
CREATE TABLE IF NOT EXISTS public.mtto_refacciones_movimientos (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  planta_id integer DEFAULT 1,
  refaccion_id bigint NOT NULL REFERENCES public.mtto_refacciones(id) ON DELETE CASCADE,
  tipo text NOT NULL,
  cantidad numeric(12,2) NOT NULL,
  costo_unitario numeric(12,2) DEFAULT 0,
  costo_total numeric(12,2) DEFAULT 0,
  stock_anterior numeric(12,2),
  stock_nuevo numeric(12,2),
  orden_id bigint REFERENCES public.mtto_ordenes_servicio(id) ON DELETE SET NULL,
  orden_folio text,
  machine_code text,
  motivo text,
  usuario text,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- Índices para rendimiento en consultas frecuentes
CREATE INDEX IF NOT EXISTS idx_mtto_planes_proximo ON public.mtto_planes_preventivos (proximo_servicio);
CREATE INDEX IF NOT EXISTS idx_mtto_planes_machine ON public.mtto_planes_preventivos (machine_id);

CREATE INDEX IF NOT EXISTS idx_mtto_ot_estatus_prio ON public.mtto_ordenes_servicio (estatus, prioridad);
CREATE INDEX IF NOT EXISTS idx_mtto_ot_machine_fecha ON public.mtto_ordenes_servicio (machine_id, fecha_reporte DESC);
CREATE INDEX IF NOT EXISTS idx_mtto_ot_tipo_fecha ON public.mtto_ordenes_servicio (tipo, fecha_reporte DESC);
CREATE INDEX IF NOT EXISTS idx_mtto_ot_plan ON public.mtto_ordenes_servicio (plan_id);

CREATE INDEX IF NOT EXISTS idx_mtto_horo_machine_fecha ON public.mtto_horometros_log (machine_id, fecha DESC);
CREATE INDEX IF NOT EXISTS idx_mtto_horo_mold_fecha ON public.mtto_horometros_log (mold_id, fecha DESC);
CREATE UNIQUE INDEX IF NOT EXISTS idx_mtto_horo_run_unique ON public.mtto_horometros_log (run_id) WHERE run_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_mtto_ref_cat_activo ON public.mtto_refacciones (categoria, activo);
CREATE INDEX IF NOT EXISTS idx_mtto_refmov_ref_fecha ON public.mtto_refacciones_movimientos (refaccion_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_mtto_refmov_orden ON public.mtto_refacciones_movimientos (orden_id);

-- Seguridad RLS & Grants
ALTER TABLE public.mtto_planes_preventivos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.mtto_ordenes_servicio ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.mtto_horometros_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.mtto_refacciones ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.mtto_refacciones_movimientos ENABLE ROW LEVEL SECURITY;

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.mtto_planes_preventivos TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.mtto_ordenes_servicio TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.mtto_horometros_log TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.mtto_refacciones TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.mtto_refacciones_movimientos TO authenticated;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO authenticated;

-- Políticas explícitas RLS para usuarios autenticados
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

DROP POLICY IF EXISTS "mtto_horo_select_auth" ON public.mtto_horometros_log;
DROP POLICY IF EXISTS "mtto_horo_insert_auth" ON public.mtto_horometros_log;
DROP POLICY IF EXISTS "mtto_horo_update_auth" ON public.mtto_horometros_log;
DROP POLICY IF EXISTS "mtto_horo_delete_auth" ON public.mtto_horometros_log;
CREATE POLICY "mtto_horo_select_auth" ON public.mtto_horometros_log FOR SELECT TO authenticated USING ((select auth.uid()) IS NOT NULL);
CREATE POLICY "mtto_horo_insert_auth" ON public.mtto_horometros_log FOR INSERT TO authenticated WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY "mtto_horo_update_auth" ON public.mtto_horometros_log FOR UPDATE TO authenticated USING ((select auth.uid()) IS NOT NULL) WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY "mtto_horo_delete_auth" ON public.mtto_horometros_log FOR DELETE TO authenticated USING ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS "mtto_ref_select_auth" ON public.mtto_refacciones;
DROP POLICY IF EXISTS "mtto_ref_insert_auth" ON public.mtto_refacciones;
DROP POLICY IF EXISTS "mtto_ref_update_auth" ON public.mtto_refacciones;
DROP POLICY IF EXISTS "mtto_ref_delete_auth" ON public.mtto_refacciones;
CREATE POLICY "mtto_ref_select_auth" ON public.mtto_refacciones FOR SELECT TO authenticated USING ((select auth.uid()) IS NOT NULL);
CREATE POLICY "mtto_ref_insert_auth" ON public.mtto_refacciones FOR INSERT TO authenticated WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY "mtto_ref_update_auth" ON public.mtto_refacciones FOR UPDATE TO authenticated USING ((select auth.uid()) IS NOT NULL) WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY "mtto_ref_delete_auth" ON public.mtto_refacciones FOR DELETE TO authenticated USING ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS "mtto_refmov_select_auth" ON public.mtto_refacciones_movimientos;
DROP POLICY IF EXISTS "mtto_refmov_insert_auth" ON public.mtto_refacciones_movimientos;
DROP POLICY IF EXISTS "mtto_refmov_update_auth" ON public.mtto_refacciones_movimientos;
DROP POLICY IF EXISTS "mtto_refmov_delete_auth" ON public.mtto_refacciones_movimientos;
CREATE POLICY "mtto_refmov_select_auth" ON public.mtto_refacciones_movimientos FOR SELECT TO authenticated USING ((select auth.uid()) IS NOT NULL);
CREATE POLICY "mtto_refmov_insert_auth" ON public.mtto_refacciones_movimientos FOR INSERT TO authenticated WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY "mtto_refmov_update_auth" ON public.mtto_refacciones_movimientos FOR UPDATE TO authenticated USING ((select auth.uid()) IS NOT NULL) WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY "mtto_refmov_delete_auth" ON public.mtto_refacciones_movimientos FOR DELETE TO authenticated USING ((select auth.uid()) IS NOT NULL);
