-- ==============================================================================
-- KRAEM MRP · WMS & PLANEACIÓN · Áreas de Calidad (REWORK y CUARENTENA)
-- Regla de negocio:
--   1. Crea la sub-área CUARENTENA bajo Calidad (area_general_id = 4) y las
--      ubicaciones fijas operativas RWK-01 (en REWORK) y CUA-01 (en CUARENTENA).
--   2. Crea la vista oficial public.v_inventory_disponible_planeacion que
--      excluye automáticamente todo inventario en REWORK/RETRABAJO, CUARENTENA,
--      SCRAP o marcado con estatus CALIDAD/CUARENTENA/RETRABAJO/BLOQUEADO.
--   3. Actualiza las vistas de Planeación / MRP / APS para consumir solo stock
--      hábil disponible (v_inventory_disponible_planeacion).
-- ==============================================================================

INSERT INTO public.areas (area_code, area_name, active, area_general_id)
SELECT 'CUARENTENA', 'CUARENTENA', true, 4
WHERE NOT EXISTS (
  SELECT 1 FROM public.areas WHERE upper(area_name) = 'CUARENTENA' OR upper(area_code) = 'CUARENTENA'
);

INSERT INTO public.locations (location_code, type, area_id, qr_code, status_operativo)
SELECT 'RWK-01', 'PISO', a.id, 'RWK-01', 'OPERATIVO'
FROM public.areas a
WHERE upper(a.area_name) = 'REWORK'
  AND NOT EXISTS (SELECT 1 FROM public.locations l WHERE l.area_id = a.id AND coalesce(l.type, '') NOT IN ('Móvil', 'Contenedor'));

INSERT INTO public.locations (location_code, type, area_id, qr_code, status_operativo)
SELECT 'CUA-01', 'PISO', a.id, 'CUA-01', 'OPERATIVO'
FROM public.areas a
WHERE upper(a.area_name) = 'CUARENTENA'
  AND NOT EXISTS (SELECT 1 FROM public.locations l WHERE l.area_id = a.id AND coalesce(l.type, '') NOT IN ('Móvil', 'Contenedor'));

CREATE OR REPLACE VIEW public.v_inventory_disponible_planeacion
WITH (security_invoker = true) AS
WITH status_marks AS (
  SELECT DISTINCT ON (
    m.part_id,
    upper(coalesce(nullif(substring(m.comment FROM 'LOC:([^|\]]+)'), ''), 'SIN UBICACION')),
    upper(coalesce(nullif(substring(m.comment FROM 'CONT:([^|\]]+)'), ''), 'SIN CONTENEDOR')),
    upper(coalesce(nullif(m.lot_number, ''), 'S/L'))
  )
    m.part_id,
    upper(coalesce(nullif(substring(m.comment FROM 'LOC:([^|\]]+)'), ''), 'SIN UBICACION')) AS loc_key,
    upper(coalesce(nullif(substring(m.comment FROM 'CONT:([^|\]]+)'), ''), 'SIN CONTENEDOR')) AS cont_key,
    upper(coalesce(nullif(m.lot_number, ''), 'S/L')) AS lot_key,
    upper(coalesce(nullif(substring(m.comment FROM '\[KRAEM_STATUS:([^|\]]+)'), ''), m.status_stock, 'DISPONIBLE')) AS eff_status
  FROM public.inventory_movements m
  WHERE m.comment ILIKE '%[KRAEM_STATUS:%'
  ORDER BY
    m.part_id,
    upper(coalesce(nullif(substring(m.comment FROM 'LOC:([^|\]]+)'), ''), 'SIN UBICACION')),
    upper(coalesce(nullif(substring(m.comment FROM 'CONT:([^|\]]+)'), ''), 'SIN CONTENEDOR')),
    upper(coalesce(nullif(m.lot_number, ''), 'S/L')),
    m.created_at DESC,
    m.id DESC
)
SELECT
  v.part_id,
  v.part_number,
  v.part_name,
  v.project,
  v.area,
  v.location_id,
  v.location,
  v.container_id,
  v.container_code,
  v.lot_number,
  v.quantity,
  v.created_at
FROM public.v_inventory_by_location v
LEFT JOIN status_marks sm
  ON sm.part_id = v.part_id
 AND sm.loc_key = upper(coalesce(nullif(v.location, ''), 'SIN UBICACION'))
 AND sm.cont_key = upper(coalesce(nullif(v.container_code, ''), 'SIN CONTENEDOR'))
 AND sm.lot_key = upper(coalesce(nullif(v.lot_number, ''), 'S/L'))
WHERE v.quantity > 0
  AND upper(coalesce(v.area, '')) NOT LIKE '%REWORK%'
  AND upper(coalesce(v.area, '')) NOT LIKE '%RETRABAJO%'
  AND upper(coalesce(v.area, '')) NOT LIKE '%CUARENTENA%'
  AND upper(coalesce(v.area, '')) NOT LIKE '%SCRAP%'
  AND upper(coalesce(v.location, '')) NOT LIKE '%REWORK%'
  AND upper(coalesce(v.location, '')) NOT LIKE '%RETRABAJO%'
  AND upper(coalesce(v.location, '')) NOT LIKE 'RWK%'
  AND upper(coalesce(v.location, '')) NOT LIKE '%CUARENTENA%'
  AND upper(coalesce(v.location, '')) NOT LIKE 'CUA%'
  AND upper(coalesce(v.location, '')) NOT LIKE 'SCR%'
  AND upper(coalesce(v.location, '')) NOT LIKE '%SCRAP%'
  AND coalesce(sm.eff_status, 'DISPONIBLE') NOT IN ('CALIDAD', 'CUARENTENA', 'RETRABAJO', 'REWORK', 'BLOQUEADO');

GRANT SELECT ON public.v_inventory_disponible_planeacion TO anon, authenticated;

CREATE OR REPLACE VIEW public.v_requerimientos_detalle
WITH (security_invoker = true) AS
SELECT
    r.id AS requerimiento_id,
    r.part_id,
    p.part_number,
    p.part_name,
    p.project,
    p.abc_class,
    r.quantity AS required_qty,
    r.due_date,
    r.status,
    COALESCE(inv.total_quantity, 0::bigint) AS current_inventory,
    r.folio_demanda,
    r.tipo_demanda,
    COALESCE(r.cliente, p.client) AS cliente,
    r.prioridad,
    r.notas
FROM public.requerimientos r
JOIN public.parts p ON p.id = r.part_id
LEFT JOIN (
    SELECT part_id, SUM(quantity)::bigint AS total_quantity
    FROM public.v_inventory_disponible_planeacion
    GROUP BY part_id
) inv ON inv.part_id = p.id;

CREATE OR REPLACE VIEW public.v_planning_demand
WITH (security_invoker = true) AS
SELECT
    r.id AS requerimiento_id,
    r.part_id,
    p.part_number,
    p.part_name,
    r.due_date,
    r.quantity AS required_qty,
    COALESCE(inv.total_quantity, 0::bigint) AS current_inventory,
    GREATEST(r.quantity - COALESCE(inv.total_quantity, 0::bigint), 0::bigint) AS net_demand,
    r.status,
    r.tipo_demanda,
    COALESCE(r.cliente, p.client) AS cliente,
    COALESCE(r.proyecto, p.project) AS proyecto,
    r.folio_demanda
FROM public.requerimientos r
JOIN public.parts p ON p.id = r.part_id
LEFT JOIN (
    SELECT part_id, SUM(quantity)::bigint AS total_quantity
    FROM public.v_inventory_disponible_planeacion
    GROUP BY part_id
) inv ON inv.part_id = p.id
WHERE r.status = ANY (ARRAY['ABIERTO'::text, 'open'::text]);

CREATE OR REPLACE VIEW public.v_cobertura_demanda_pt
WITH (security_invoker = true) AS
WITH stk AS (
    SELECT v.part_id, COALESCE(SUM(v.quantity), 0)::numeric AS qty
    FROM public.v_inventory_disponible_planeacion v
    WHERE v.quantity > 0
    GROUP BY v.part_id
),
wo AS (
    SELECT po.part_id, COALESCE(SUM(po.quantity_planned), 0)::numeric AS qty
    FROM public.production_orders po
    WHERE po.part_id IS NOT NULL
      AND po.status = ANY (ARRAY['PROGRAMADA'::text, 'planned'::text, 'EN_PROCESO'::text])
    GROUP BY po.part_id
),
req AS (
    SELECT
        r.part_id,
        COALESCE(SUM(r.quantity) FILTER (WHERE r.tipo_demanda = 'PEDIDO_FIRME'), 0)::numeric AS firm_qty,
        COALESCE(SUM(r.quantity) FILTER (WHERE r.tipo_demanda = 'FORECAST'), 0)::numeric AS fcst_qty
    FROM public.requerimientos r
    WHERE r.status = ANY (ARRAY['ABIERTO'::text, 'open'::text])
    GROUP BY r.part_id
),
mov AS (
    SELECT im.part_id, COALESCE(SUM(ABS(im.quantity)), 0)::numeric AS out_30d
    FROM public.inventory_movements im
    WHERE im.movement_type = ANY (ARRAY['SALIDA'::text, 'OUT'::text])
      AND COALESCE(im.reversado, false) = false
      AND COALESCE(im.es_reversa, false) = false
      AND im.created_at >= (now() - interval '30 days')
    GROUP BY im.part_id
)
SELECT
    p.id AS part_id,
    p.part_number,
    p.part_name,
    p.product_type,
    p.client,
    p.project,
    COALESCE(p.safety_stock, 0)::numeric AS safety_stock,
    COALESCE(ep.standard_pack, NULLIF(p.std_pack, 0), 0)::int AS std_pack,
    COALESCE(stk.qty, 0)::numeric AS current_inventory,
    COALESCE(wo.qty, 0)::numeric AS open_wo_qty,
    COALESCE(req.firm_qty, 0)::numeric AS firm_demand_qty,
    COALESCE(req.fcst_qty, 0)::numeric AS forecast_demand_qty,
    COALESCE(mov.out_30d, 0)::numeric AS outflow_30d,
    round(COALESCE(mov.out_30d, 0)::numeric / 30.0, 2) AS avg_daily_consumption,
    round(COALESCE(mov.out_30d, 0)::numeric, 1) AS avg_monthly_consumption,
    CASE
        WHEN COALESCE(mov.out_30d, 0) > 0
            THEN round(COALESCE(stk.qty, 0)::numeric / (mov.out_30d::numeric / 30.0), 1)
        WHEN (COALESCE(req.firm_qty, 0) + COALESCE(req.fcst_qty, 0)) > 0
            THEN round(COALESCE(stk.qty, 0)::numeric / ((COALESCE(req.firm_qty, 0) + COALESCE(req.fcst_qty, 0))::numeric / 30.0), 1)
        ELSE NULL::numeric
    END AS coverage_days
FROM public.parts p
LEFT JOIN stk ON stk.part_id = p.id
LEFT JOIN wo ON wo.part_id = p.id
LEFT JOIN req ON req.part_id = p.id
LEFT JOIN mov ON mov.part_id = p.id
LEFT JOIN LATERAL (
    SELECT ep1.standard_pack
    FROM public.empaques_partes ep1
    WHERE (ep1.part_id = p.id OR ep1.part_number = p.part_number)
      AND COALESCE(ep1.active, true) = true
    ORDER BY ep1.es_empaque_primario DESC, ep1.created_at
    LIMIT 1
) ep ON true
WHERE NOT COALESCE(p.is_archived_duplicate, false)
  AND NOT COALESCE(p.obsolete, false)
  AND p.product_type = ANY (ARRAY['PT'::text, 'SUB-ENSAMBLE'::text]);

CREATE OR REPLACE VIEW public.v_aps_kitting_pendiente
WITH (security_invoker = true) AS
SELECT
  po.id AS production_order_id,
  po.folio,
  po.status AS wo_status,
  po.kitting_status,
  po.machine_id,
  m.machine_code,
  po.mold_id,
  mo.mold_code,
  po.part_id AS pt_part_id,
  pt.part_number AS pt_part_number,
  po.quantity_planned,
  ch.id AS child_part_id,
  ch.part_number AS child_part_number,
  ch.part_name AS child_part_name,
  COALESCE(
    ch.unit_of_measure,
    CASE WHEN ch.product_type = 'RESINA' THEN 'KG' ELSE 'PZA' END
  ) AS uom,
  CEIL(
    po.quantity_planned
    * COALESCE(b.usage_qty, b.quantity, 0)
    * (1 + COALESCE(b.scrap_pct, ch.scrap_pct, 0) / 100.0)
  )::bigint AS qty_needed,
  COALESCE(inv.stock_wms, 0)::numeric AS stock_wms,
  GREATEST(
    0,
    CEIL(
      po.quantity_planned
      * COALESCE(b.usage_qty, b.quantity, 0)
      * (1 + COALESCE(b.scrap_pct, ch.scrap_pct, 0) / 100.0)
    ) - COALESCE(inv.stock_wms, 0)
  )::numeric AS shortage_qty
FROM public.production_orders po
JOIN public.parts pt ON pt.id = po.part_id
LEFT JOIN public.machines m ON m.id = po.machine_id
LEFT JOIN public.molds mo ON mo.id = po.mold_id
JOIN public.bom_structures b
  ON b.parent_id = po.part_id
  AND COALESCE(b.is_active, true) = true
  AND b.parent_id <> b.child_id
JOIN public.parts ch ON ch.id = b.child_id
LEFT JOIN (
  SELECT part_id, SUM(quantity) AS stock_wms
  FROM public.v_inventory_disponible_planeacion
  GROUP BY part_id
) inv ON inv.part_id = ch.id
WHERE UPPER(COALESCE(po.status, '')) IN ('PROGRAMADA', 'EN_PROCESO');

GRANT SELECT ON public.v_aps_kitting_pendiente TO anon, authenticated;

-- ==============================================================================
-- CANDADOS DE CALIDAD Y SCRAP EN BD (AJUSTES Y REVERSAS)
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.wms_validar_reglas_calidad_scrap()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_loc_code text := '';
  v_area_up  text := upper(coalesce(new.area, ''));
  v_comm_up  text := upper(coalesce(new.comment, ''));
  v_es_rework_cua boolean := false;
  v_es_scrap_loc  boolean := false;
  v_es_motivo_scrap boolean := false;
BEGIN
  IF new.movement_type <> 'AJUSTE' OR coalesce(new.quantity, 0) = 0 THEN
    RETURN new;
  END IF;

  SELECT upper(coalesce(location_code, '')) INTO v_loc_code
    FROM public.locations
   WHERE id = coalesce(CASE WHEN new.quantity < 0 THEN new.from_location_id ELSE new.to_location_id END,
                       new.to_location_id, new.from_location_id);
  v_loc_code := coalesce(v_loc_code, '');

  v_es_rework_cua := (
    v_area_up LIKE '%REWORK%' OR v_area_up LIKE '%RETRABAJO%' OR v_area_up LIKE '%CUARENTENA%'
    OR v_loc_code LIKE '%REWORK%' OR v_loc_code LIKE 'RWK%' OR v_loc_code LIKE '%CUARENTENA%' OR v_loc_code LIKE 'CUA%'
  );

  IF v_es_rework_cua THEN
    RAISE EXCEPTION 'Candado de Calidad: No se permiten ajustes de inventario en ubicaciones de REWORK o CUARENTENA. Usa 3. REUBICAR para liberar a piso o enviar a Scrap.';
  END IF;

  v_es_scrap_loc := (v_area_up LIKE '%SCRAP%' OR v_loc_code LIKE '%SCRAP%' OR v_loc_code LIKE 'SCR%');
  v_es_motivo_scrap := (v_comm_up LIKE '%[AJUSTE:%SCRAP%');

  IF v_es_motivo_scrap AND (NOT v_es_scrap_loc OR new.quantity >= 0) THEN
    RAISE EXCEPTION 'Regla de Scrap: Los ajustes por motivo Scrap solo se permiten como Ajuste (-) Negativo dentro del área Scrap (SCR-01). Primero transfiere el material a Scrap en 3. REUBICAR.';
  END IF;

  IF v_es_scrap_loc AND (new.quantity > 0 OR NOT v_es_motivo_scrap) THEN
    RAISE EXCEPTION 'Regla de Scrap: En el área Scrap (SCR-01) solo se permiten ajustes (-) Negativos con motivo Scrap (baja definitiva).';
  END IF;

  RETURN new;
END;
$$;

CREATE OR REPLACE TRIGGER trg_wms_c_reglas_calidad_scrap
  BEFORE INSERT ON public.inventory_movements
  FOR EACH ROW EXECUTE FUNCTION public.wms_validar_reglas_calidad_scrap();

CREATE OR REPLACE FUNCTION public.reversar_movimiento_seguro(
  p_movement_id text,
  p_motivo text,
  p_explicacion text,
  p_usuario text default 'SUPERVISOR'
) RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_mov record;
  v_pair record;
  v_ent record;
  v_stock numeric;
  v_id1 text;
  v_uid uuid;
  v_huerfana boolean := false;
  v_loc_from text := '';
  v_loc_to   text := '';
BEGIN
  IF p_motivo IS NULL OR trim(p_motivo) = '' THEN
    RAISE EXCEPTION 'Candado 3: Debes seleccionar un motivo oficial para autorizar la reversa.';
  END IF;
  IF p_explicacion IS NULL OR length(trim(p_explicacion)) < 6 THEN
    RAISE EXCEPTION 'Candado 3: Es obligatorio redactar una explicación detallada (mínimo 6 caracteres).';
  END IF;

  SELECT * INTO v_mov FROM public.inventory_movements WHERE id::text = p_movement_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'El movimiento con folio #% no existe en el sistema.', p_movement_id;
  END IF;
  IF v_mov.reversado IS TRUE THEN
    RAISE EXCEPTION 'Este movimiento (#%) YA FUE REVERSADO anteriormente por % el %.',
      p_movement_id, coalesce(v_mov.reversado_por, 'un usuario'),
      coalesce(to_char(v_mov.reversado_at, 'DD/MM/YYYY HH24:MI'), '');
  END IF;
  IF v_mov.es_reversa IS TRUE OR v_mov.movement_type = 'REVERSA' THEN
    RAISE EXCEPTION 'Regla de auditoría: No se puede reversar un movimiento que ya es una reversa.';
  END IF;
  IF v_mov.quantity = 0 THEN
    RAISE EXCEPTION 'Este registro es solo una marca de estatus/auditoría (0 pzs); no mueve inventario y no se reversa.';
  END IF;

  SELECT upper(coalesce(location_code, '')) INTO v_loc_from FROM public.locations WHERE id = v_mov.from_location_id;
  SELECT upper(coalesce(location_code, '')) INTO v_loc_to   FROM public.locations WHERE id = v_mov.to_location_id;
  IF upper(coalesce(v_mov.area, '')) LIKE '%REWORK%'
     OR upper(coalesce(v_mov.area, '')) LIKE '%RETRABAJO%'
     OR upper(coalesce(v_mov.area, '')) LIKE '%CUARENTENA%'
     OR coalesce(v_loc_from, '') LIKE 'RWK%' OR coalesce(v_loc_from, '') LIKE 'CUA%'
     OR coalesce(v_loc_to, '')   LIKE 'RWK%' OR coalesce(v_loc_to, '')   LIKE 'CUA%' THEN
    RAISE EXCEPTION 'Candado 4 (Calidad): No se permiten reversas en movimientos de REWORK o CUARENTENA. Usa 3. REUBICAR para liberar a piso o enviar a Scrap.';
  END IF;

  v_uid := coalesce(auth.uid(), v_mov.user_id);

  IF v_mov.movement_type = 'TRANSFERENCIA' THEN
    IF v_mov.transfer_group_id IS NOT NULL THEN
      SELECT * INTO v_pair FROM public.inventory_movements
       WHERE transfer_group_id = v_mov.transfer_group_id
         AND id <> v_mov.id
         AND movement_type = 'TRANSFERENCIA'
         AND part_id = v_mov.part_id
         AND coalesce(lot_number, '') = coalesce(v_mov.lot_number, '')
         AND quantity = -v_mov.quantity
         AND es_reversa IS NOT TRUE
       ORDER BY id LIMIT 1;
    ELSE
      SELECT * INTO v_pair FROM public.inventory_movements
       WHERE id <> v_mov.id
         AND movement_type = 'TRANSFERENCIA'
         AND part_id = v_mov.part_id
         AND coalesce(lot_number, '') = coalesce(v_mov.lot_number, '')
         AND quantity = -v_mov.quantity
         AND es_reversa IS NOT TRUE
         AND coalesce(comment, '') = coalesce(v_mov.comment, '')
         AND abs(id - v_mov.id) <= 3
       ORDER BY abs(id - v_mov.id) LIMIT 1;
    END IF;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Candado de Integridad: no se encontró el movimiento par de esta transferencia; no se puede reversar de forma segura.';
    END IF;

    SELECT upper(coalesce(location_code, '')) INTO v_loc_from FROM public.locations WHERE id = v_pair.from_location_id;
    SELECT upper(coalesce(location_code, '')) INTO v_loc_to   FROM public.locations WHERE id = v_pair.to_location_id;
    IF upper(coalesce(v_pair.area, '')) LIKE '%REWORK%'
       OR upper(coalesce(v_pair.area, '')) LIKE '%RETRABAJO%'
       OR upper(coalesce(v_pair.area, '')) LIKE '%CUARENTENA%'
       OR coalesce(v_loc_from, '') LIKE 'RWK%' OR coalesce(v_loc_from, '') LIKE 'CUA%'
       OR coalesce(v_loc_to, '')   LIKE 'RWK%' OR coalesce(v_loc_to, '')   LIKE 'CUA%' THEN
      RAISE EXCEPTION 'Candado 4 (Calidad): No se permiten reversas en transferencias que involucren REWORK o CUARENTENA. Usa 3. REUBICAR para mover el material.';
    END IF;

    v_huerfana := (v_pair.reversado IS TRUE);

    IF NOT v_huerfana THEN
      IF v_mov.quantity > 0 THEN v_ent := v_mov; ELSE v_ent := v_pair; END IF;

      SELECT coalesce(sum(quantity), 0) INTO v_stock
        FROM public.inventory_movements
       WHERE part_id = v_ent.part_id
         AND coalesce(to_location_id, from_location_id) = v_ent.to_location_id
         AND coalesce(to_container_id, from_container_id) IS NOT DISTINCT FROM v_ent.to_container_id
         AND coalesce(lot_number, '') = coalesce(v_ent.lot_number, '');
      IF v_stock < abs(v_ent.quantity) THEN
        RAISE EXCEPTION 'Candado 1 (Bloqueo Físico): no se puede reversar la transferencia porque el material ya fue movido o consumido en el destino. Existencia actual en destino: % pzs, a reversar: % pzs.',
          v_stock, abs(v_ent.quantity);
      END IF;

      INSERT INTO public.inventory_movements (
        part_id, area, quantity, from_location_id, from_container_id, to_location_id, to_container_id,
        movement_type, comment, user_id, lot_number, status_stock, es_parcial,
        es_reversa, original_movement_id, motivo_reversa, reversado_por, reversado_at, transfer_group_id,
        orden_produccion_folio, orden_embarque_folio)
      SELECT x.part_id, x.area, -x.quantity, x.to_location_id, x.to_container_id, x.from_location_id, x.from_container_id,
             'REVERSA',
             format('[REVERSA ATÓMICA DE TRANSFERENCIA #%s/#%s] Motivo: %s | %s | Por: %s',
                    x.id, CASE WHEN x.id = v_mov.id THEN v_pair.id ELSE v_mov.id END, p_motivo, p_explicacion, p_usuario),
             v_uid, x.lot_number, x.status_stock, x.es_parcial,
             true, x.id::text, p_motivo || ': ' || p_explicacion, p_usuario, now(), x.transfer_group_id,
             x.orden_produccion_folio, x.orden_embarque_folio
        FROM (SELECT * FROM public.inventory_movements WHERE id IN (v_mov.id, v_pair.id)
               ORDER BY quantity DESC) x;

      UPDATE public.inventory_movements
         SET reversado = true, reversado_por = p_usuario, reversado_at = now(),
             motivo_reversa = p_motivo || ': ' || p_explicacion
       WHERE id IN (v_mov.id, v_pair.id);

      RETURN json_build_object(
        'success', true,
        'message', format('Transferencia completa (#%s y #%s) reversada atómicamente. El material regresó a su origen sin descuadres.', v_mov.id, v_pair.id),
        'original_id', p_movement_id,
        'piezas_reversadas', abs(v_mov.quantity));
    END IF;
  END IF;

  IF v_mov.quantity > 0 AND v_mov.to_location_id IS NOT NULL THEN
    SELECT coalesce(sum(quantity), 0) INTO v_stock
      FROM public.inventory_movements
     WHERE part_id = v_mov.part_id
       AND coalesce(to_location_id, from_location_id) = v_mov.to_location_id
       AND coalesce(to_container_id, from_container_id) IS NOT DISTINCT FROM v_mov.to_container_id
       AND coalesce(lot_number, '') = coalesce(v_mov.lot_number, '');
    IF v_stock < v_mov.quantity THEN
      RAISE EXCEPTION 'Candado 1 (Orden Cronológico): no puedes reversar este movimiento porque el material ya fue transferido o consumido. Primero reversa el movimiento posterior. (Stock actual en la ubicación: % pzs, a reversar: % pzs).',
        v_stock, v_mov.quantity;
    END IF;
  END IF;

  INSERT INTO public.inventory_movements (
    part_id, area, quantity, from_location_id, from_container_id, to_location_id, to_container_id,
    movement_type, comment, user_id, lot_number, status_stock, es_parcial,
    es_reversa, original_movement_id, motivo_reversa, reversado_por, reversado_at,
    orden_produccion_folio, orden_embarque_folio, transfer_group_id)
  VALUES (
    v_mov.part_id, v_mov.area, -v_mov.quantity,
    v_mov.to_location_id, v_mov.to_container_id, v_mov.from_location_id, v_mov.from_container_id,
    'REVERSA',
    format('[REVERSA OFICIAL DE FOLIO #%s%s] Motivo: %s | Explicación: %s | Por: %s',
           v_mov.id, CASE WHEN v_huerfana THEN ' (saneamiento de transferencia huérfana)' ELSE '' END,
           p_motivo, p_explicacion, p_usuario),
    v_uid, v_mov.lot_number, v_mov.status_stock, v_mov.es_parcial,
    true, v_mov.id::text, p_motivo || ': ' || p_explicacion, p_usuario, now(),
    v_mov.orden_produccion_folio, v_mov.orden_embarque_folio, v_mov.transfer_group_id)
  RETURNING id::text INTO v_id1;

  UPDATE public.inventory_movements
     SET reversado = true, reversado_por = p_usuario, reversado_at = now(),
         motivo_reversa = p_motivo || ': ' || p_explicacion
   WHERE id = v_mov.id;

  RETURN json_build_object(
    'success', true,
    'message', format('Movimiento #%s reversado exitosamente con Candados 1 y 3.', p_movement_id),
    'original_id', p_movement_id,
    'reversal_id', v_id1,
    'piezas_reversadas', abs(v_mov.quantity));
END;
$$;
