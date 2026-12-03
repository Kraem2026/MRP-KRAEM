-- ==============================================================================
-- KRAEM MRP · FASE 2: MES ↔ MAQxx-WIP ↔ WMS (Pull del Materialista + OEE + Scrap Auto)
-- ==============================================================================
-- 1. Ubicaciones <machine_code>-WIP para cada máquina activa en public.mes_machines
INSERT INTO public.locations (location_code, type, area_id, qr_code, status_operativo)
SELECT
  upper(trim(m.machine_code)) || '-WIP',
  'PISO',
  CASE
    WHEN upper(m.production_area) = 'LS'     THEN 2
    WHEN upper(m.production_area) = 'NISSEI' THEN 1
    WHEN upper(m.production_area) = 'HDL'    THEN 12
    ELSE 2
  END,
  upper(trim(m.machine_code)) || '-WIP',
  'OPERATIVO'
FROM public.mes_machines m
WHERE coalesce(m.active, true) = true
  AND NOT EXISTS (
    SELECT 1 FROM public.locations l
     WHERE upper(l.location_code) = upper(trim(m.machine_code)) || '-WIP'
  );

-- 2. Columnas de soporte en runs, run_paros y run_defects
ALTER TABLE public.runs
  ADD COLUMN IF NOT EXISTS wip_location_id integer REFERENCES public.locations(id),
  ADD COLUMN IF NOT EXISTS pulled_good_pieces integer DEFAULT 0,
  ADD COLUMN IF NOT EXISTS paused_at timestamptz,
  ADD COLUMN IF NOT EXISTS paused_seconds integer DEFAULT 0,
  ADD COLUMN IF NOT EXISTS setup_seconds integer DEFAULT 0,
  ADD COLUMN IF NOT EXISTS oee_availability numeric,
  ADD COLUMN IF NOT EXISTS oee_performance numeric,
  ADD COLUMN IF NOT EXISTS oee_quality numeric,
  ADD COLUMN IF NOT EXISTS oee_pct numeric,
  ADD COLUMN IF NOT EXISTS orden_produccion_folio text;

ALTER TABLE public.run_paros
  ADD COLUMN IF NOT EXISTS categoria text DEFAULT 'PARO_NO_PLANEADO',
  ADD COLUMN IF NOT EXISTS motivo_texto text,
  ADD COLUMN IF NOT EXISTS duracion_segundos integer DEFAULT 0;

ALTER TABLE public.run_defects
  ADD COLUMN IF NOT EXISTS defect_name text,
  ADD COLUMN IF NOT EXISTS created_at timestamptz DEFAULT now();

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'paro' AND policyname = 'paro_select_auth'
  ) THEN
    CREATE POLICY paro_select_auth ON public.paro FOR SELECT TO authenticated USING (true);
  END IF;
END $$;

-- 3. RPC Atómica: Pull del Materialista desde Prensa MES (0 clics de entrada al operador)
CREATE OR REPLACE FUNCTION public.mes_pull_material_wip(
  p_run_id bigint,
  p_part_id integer,
  p_qty integer,
  p_to_location_id integer,
  p_to_container_id integer DEFAULT NULL,
  p_comment text DEFAULT ''
) RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid;
  v_run record;
  v_maq record;
  v_wip_loc_id integer;
  v_wip_loc_code text;
  v_wip_area_id integer;
  v_wip_area_name text;
  v_dest_area_id integer;
  v_dest_area_name text;
  v_lote text;
  v_group_id text;
  v_op_folio text;
  v_comm_final text;
  v_new_pulled integer;
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión para realizar un retiro (Pull) desde prensa MES.';
  END IF;

  IF p_qty IS NULL OR p_qty <= 0 THEN
    RAISE EXCEPTION 'La cantidad a recoger debe ser mayor a 0.';
  END IF;

  SELECT * INTO v_run FROM public.runs WHERE id = p_run_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'La corrida #RUN-% no existe.', p_run_id;
  END IF;
  IF upper(coalesce(v_run.status, '')) NOT IN ('RUNNING', 'PAUSED') THEN
    RAISE EXCEPTION 'La corrida #RUN-% ya está cerrada (%). Usa 3. REUBICAR normal si queda stock en WIP.', p_run_id, v_run.status;
  END IF;

  SELECT * INTO v_maq FROM public.mes_machines WHERE id = v_run.machine_id;

  v_wip_loc_id := v_run.wip_location_id;
  IF v_wip_loc_id IS NULL AND v_maq.machine_code IS NOT NULL THEN
    SELECT id INTO v_wip_loc_id
      FROM public.locations
     WHERE upper(location_code) = upper(trim(v_maq.machine_code)) || '-WIP'
     LIMIT 1;
  END IF;
  IF v_wip_loc_id IS NULL THEN
    RAISE EXCEPTION 'La máquina % no tiene ubicación WIP asignada en locations.', coalesce(v_maq.machine_code, v_run.machine_id::text);
  END IF;

  SELECT l.location_code, l.area_id, a.area_name
    INTO v_wip_loc_code, v_wip_area_id, v_wip_area_name
    FROM public.locations l
    LEFT JOIN public.areas a ON a.id = l.area_id
   WHERE l.id = v_wip_loc_id;

  SELECT l.area_id, a.area_name
    INTO v_dest_area_id, v_dest_area_name
    FROM public.locations l
    LEFT JOIN public.areas a ON a.id = l.area_id
   WHERE l.id = p_to_location_id;

  IF v_dest_area_id IS NULL THEN
    RAISE EXCEPTION 'La ubicación destino seleccionada no existe.';
  END IF;

  v_lote := to_char(now() AT TIME ZONE 'America/Mexico_City', 'YYYYMMDD');
  v_group_id := 'PULL-' || p_run_id::text || '-' || extract(epoch from clock_timestamp())::bigint::text;
  v_op_folio := coalesce(nullif(v_run.orden_produccion_folio, ''), 'RUN-' || p_run_id::text);
  v_comm_final := trim(format('[MES PULL #RUN-%s · %s] %s', p_run_id, coalesce(v_maq.machine_code, 'MAQ'), coalesce(nullif(trim(p_comment), ''), 'Retiro de producción por materialista')));

  INSERT INTO public.inventory_movements (
    part_id, area, area_id, quantity, to_location_id, to_container_id,
    movement_type, comment, user_id, lot_number, status_stock, es_parcial,
    orden_produccion_folio
  ) VALUES (
    p_part_id, coalesce(v_wip_area_name, 'Producción'), v_wip_area_id, p_qty, v_wip_loc_id, NULL,
    'ENTRADA', v_comm_final, v_uid, v_lote, 'DISPONIBLE', false,
    v_op_folio
  );

  INSERT INTO public.inventory_movements (
    part_id, area, area_id, quantity, from_location_id, from_container_id,
    movement_type, comment, user_id, lot_number, status_stock, es_parcial,
    transfer_group_id, orden_produccion_folio
  ) VALUES (
    p_part_id, coalesce(v_wip_area_name, 'Producción'), v_wip_area_id, -p_qty, v_wip_loc_id, NULL,
    'TRANSFERENCIA', v_comm_final, v_uid, v_lote, 'DISPONIBLE', false,
    v_group_id, v_op_folio
  );

  INSERT INTO public.inventory_movements (
    part_id, area, area_id, quantity, to_location_id, to_container_id,
    movement_type, comment, user_id, lot_number, status_stock, es_parcial,
    transfer_group_id, orden_produccion_folio
  ) VALUES (
    p_part_id, coalesce(v_dest_area_name, 'Almacén'), v_dest_area_id, p_qty, p_to_location_id, p_to_container_id,
    'TRANSFERENCIA', v_comm_final, v_uid, v_lote, 'DISPONIBLE', false,
    v_group_id, v_op_folio
  );

  UPDATE public.runs
     SET pulled_good_pieces = coalesce(pulled_good_pieces, 0) + p_qty,
         wip_location_id = coalesce(wip_location_id, v_wip_loc_id),
         updated_at = now()
   WHERE id = p_run_id
   RETURNING pulled_good_pieces INTO v_new_pulled;

  RETURN json_build_object(
    'success', true,
    'run_id', p_run_id,
    'wip_location', v_wip_loc_code,
    'lot_number', v_lote,
    'qty_pulled', p_qty,
    'pulled_total', v_new_pulled,
    'transfer_group_id', v_group_id
  );
END;
$$;

-- 4. Vista de Alerta: Máquinas paradas con piezas remanentes en WIP (> 0)
CREATE OR REPLACE VIEW public.v_mes_wip_pendiente
WITH (security_invoker = true) AS
SELECT
  v.part_id,
  v.part_number,
  v.part_name,
  v.area,
  v.location_id,
  v.location AS wip_location,
  v.container_code,
  v.lot_number,
  v.quantity,
  m.id AS machine_id,
  m.machine_code,
  m.machine_name,
  coalesce(m.status, 'AVAILABLE') AS machine_status,
  m.current_run_id
FROM public.v_inventory_by_location v
JOIN public.mes_machines m
  ON upper(v.location) = upper(trim(m.machine_code)) || '-WIP'
WHERE v.quantity > 0
  AND upper(coalesce(m.status, 'AVAILABLE')) NOT IN ('RUNNING', 'PAUSED');

GRANT SELECT ON public.v_mes_wip_pendiente TO anon, authenticated;
