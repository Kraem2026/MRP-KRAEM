-- ============================================================================
-- KRAEM ERP | CALENDARIO DE JUNTAS, MINUTAS Y SALAS DE VIDEO (ESTILO TEAMS)
-- Tablas: public.erp_juntas, public.erp_juntas_acuerdos
-- Script 100% idempotente. Ejecutar una sola vez en Supabase -> SQL Editor
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.erp_juntas (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  planta_id integer DEFAULT 1,
  folio text NOT NULL UNIQUE,
  titulo text NOT NULL,
  tipo text NOT NULL DEFAULT 'OPERATIVA',
  area_nombre text,
  fecha date NOT NULL,
  hora_inicio time NOT NULL,
  hora_fin time NOT NULL,
  modalidad text NOT NULL DEFAULT 'VIDEO_KRAEM',
  sala_codigo text NOT NULL UNIQUE,
  ubicacion_o_link text,
  organizador_user_id uuid,
  organizador_nombre text,
  organizador_email text,
  participantes jsonb NOT NULL DEFAULT '[]'::jsonb,
  agenda text,
  minuta_notas text,
  estatus text NOT NULL DEFAULT 'PROGRAMADA',
  iniciada_at timestamptz,
  finalizada_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.erp_juntas_acuerdos (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  planta_id integer DEFAULT 1,
  junta_id bigint NOT NULL REFERENCES public.erp_juntas(id) ON DELETE CASCADE,
  descripcion text NOT NULL,
  responsable_empleado_id uuid,
  responsable_user_id uuid,
  responsable_nombre text,
  responsable_email text,
  fecha_compromiso date,
  prioridad text NOT NULL DEFAULT 'MEDIA',
  tarea_erp_id bigint REFERENCES public.erp_tareas(id) ON DELETE SET NULL,
  estatus text NOT NULL DEFAULT 'PENDIENTE',
  created_at timestamptz NOT NULL DEFAULT now()
);

-- Índices para calendario, filtros y acuerdos por junta
CREATE INDEX IF NOT EXISTS idx_erp_juntas_fecha_hora ON public.erp_juntas (fecha, hora_inicio);
CREATE INDEX IF NOT EXISTS idx_erp_juntas_estatus ON public.erp_juntas (estatus);
CREATE INDEX IF NOT EXISTS idx_erp_juntas_acuerdos_junta ON public.erp_juntas_acuerdos (junta_id);

-- Seguridad RLS & Grants
ALTER TABLE public.erp_juntas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.erp_juntas_acuerdos ENABLE ROW LEVEL SECURITY;

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.erp_juntas TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.erp_juntas_acuerdos TO authenticated;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO authenticated;

DROP POLICY IF EXISTS "erp_juntas_select_auth" ON public.erp_juntas;
DROP POLICY IF EXISTS "erp_juntas_insert_auth" ON public.erp_juntas;
DROP POLICY IF EXISTS "erp_juntas_update_auth" ON public.erp_juntas;
DROP POLICY IF EXISTS "erp_juntas_delete_auth" ON public.erp_juntas;
CREATE POLICY "erp_juntas_select_auth" ON public.erp_juntas FOR SELECT TO authenticated
  USING (
    (select auth.uid()) IS NOT NULL
    AND (
      (modalidad NOT IN ('PERSONAL_PRIVADO', 'RECORDATORIO_PRIVADO') AND tipo <> 'PERSONAL')
      OR organizador_user_id = (select auth.uid())
    )
  );
CREATE POLICY "erp_juntas_insert_auth" ON public.erp_juntas FOR INSERT TO authenticated WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY "erp_juntas_update_auth" ON public.erp_juntas FOR UPDATE TO authenticated
  USING (
    (select auth.uid()) IS NOT NULL
    AND (
      (modalidad NOT IN ('PERSONAL_PRIVADO', 'RECORDATORIO_PRIVADO') AND tipo <> 'PERSONAL')
      OR organizador_user_id = (select auth.uid())
    )
  )
  WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY "erp_juntas_delete_auth" ON public.erp_juntas FOR DELETE TO authenticated
  USING (
    (select auth.uid()) IS NOT NULL
    AND (
      (modalidad NOT IN ('PERSONAL_PRIVADO', 'RECORDATORIO_PRIVADO') AND tipo <> 'PERSONAL')
      OR organizador_user_id = (select auth.uid())
    )
  );

DROP POLICY IF EXISTS "erp_acuerdos_select_auth" ON public.erp_juntas_acuerdos;
DROP POLICY IF EXISTS "erp_acuerdos_insert_auth" ON public.erp_juntas_acuerdos;
DROP POLICY IF EXISTS "erp_acuerdos_update_auth" ON public.erp_juntas_acuerdos;
DROP POLICY IF EXISTS "erp_acuerdos_delete_auth" ON public.erp_juntas_acuerdos;
CREATE POLICY "erp_acuerdos_select_auth" ON public.erp_juntas_acuerdos FOR SELECT TO authenticated USING ((select auth.uid()) IS NOT NULL);
CREATE POLICY "erp_acuerdos_insert_auth" ON public.erp_juntas_acuerdos FOR INSERT TO authenticated WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY "erp_acuerdos_update_auth" ON public.erp_juntas_acuerdos FOR UPDATE TO authenticated USING ((select auth.uid()) IS NOT NULL) WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY "erp_acuerdos_delete_auth" ON public.erp_juntas_acuerdos FOR DELETE TO authenticated USING ((select auth.uid()) IS NOT NULL);
