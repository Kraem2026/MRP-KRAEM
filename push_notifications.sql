-- ============================================================================
-- KRAEM ERP | NOTIFICACIONES WEB PUSH EN SEGUNDO PLANO (VAPID)
-- Tablas: public.erp_push_config, public.erp_push_subscriptions
-- Script 100% idempotente. Ya aplicado en Supabase.
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.erp_push_config (
  id integer PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  vapid_public_key text NOT NULL,
  vapid_private_key text NOT NULL,
  vapid_subject text NOT NULL DEFAULT 'mailto:notificaciones@kraem.mx',
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.erp_push_config ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.erp_push_config FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS public.erp_push_subscriptions (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  empleado_id uuid,
  email text,
  endpoint text NOT NULL UNIQUE,
  p256dh text NOT NULL,
  auth_key text NOT NULL,
  user_agent text,
  active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_erp_push_subs_user ON public.erp_push_subscriptions (user_id) WHERE active = true;
CREATE INDEX IF NOT EXISTS idx_erp_push_subs_email ON public.erp_push_subscriptions (lower(email)) WHERE active = true;

ALTER TABLE public.erp_push_subscriptions ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.erp_push_subscriptions TO authenticated;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO authenticated;

DROP POLICY IF EXISTS "erp_push_subs_select_own" ON public.erp_push_subscriptions;
DROP POLICY IF EXISTS "erp_push_subs_insert_own" ON public.erp_push_subscriptions;
DROP POLICY IF EXISTS "erp_push_subs_update_own" ON public.erp_push_subscriptions;
DROP POLICY IF EXISTS "erp_push_subs_delete_own" ON public.erp_push_subscriptions;

CREATE POLICY "erp_push_subs_select_own" ON public.erp_push_subscriptions
  FOR SELECT TO authenticated
  USING ((select auth.uid()) = user_id);

CREATE POLICY "erp_push_subs_insert_own" ON public.erp_push_subscriptions
  FOR INSERT TO authenticated
  WITH CHECK ((select auth.uid()) = user_id);

CREATE POLICY "erp_push_subs_update_own" ON public.erp_push_subscriptions
  FOR UPDATE TO authenticated
  USING ((select auth.uid()) = user_id)
  WITH CHECK ((select auth.uid()) = user_id);

CREATE POLICY "erp_push_subs_delete_own" ON public.erp_push_subscriptions
  FOR DELETE TO authenticated
  USING ((select auth.uid()) = user_id);
