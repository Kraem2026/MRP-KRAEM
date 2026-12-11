-- ============================================================================
-- KRAEM ERP / WMS - Estandarización Maestra de Unidades de Medida (UoM)
-- Ejecutar este script una vez en Supabase -> SQL Editor
-- Seguro e idempotente (puede ejecutarse múltiples veces sin perder datos)
-- ============================================================================

-- 1. Normalizar y sincronizar unit_of_measure <-> uom en public.parts
UPDATE public.parts
SET
    unit_of_measure = CASE
        WHEN upper(trim(COALESCE(product_type, ''))) = 'RESINA'
             AND upper(trim(COALESCE(NULLIF(unit_of_measure, ''), NULLIF(uom, ''), 'KG'))) IN ('PZA', 'PZS', 'EA', '')
            THEN 'KG'
        ELSE CASE upper(replace(trim(COALESCE(NULLIF(unit_of_measure, ''), NULLIF(uom, ''), 'PZA')), '.', ''))
            WHEN 'GR' THEN 'G' WHEN 'GRS' THEN 'G' WHEN 'GRAMO' THEN 'G' WHEN 'GRAMOS' THEN 'G'
            WHEN 'KGS' THEN 'KG' WHEN 'KILO' THEN 'KG' WHEN 'KILOS' THEN 'KG'
            WHEN 'PZS' THEN 'PZA' WHEN 'PCS' THEN 'PZA' WHEN 'PIEZA' THEN 'PZA' WHEN 'PIEZAS' THEN 'PZA'
            WHEN 'LT' THEN 'L' WHEN 'LTS' THEN 'L' WHEN 'LITRO' THEN 'L' WHEN 'LITROS' THEN 'L'
            WHEN 'TON' THEN 'T' WHEN 'TONS' THEN 'T' WHEN 'TONELADA' THEN 'T' WHEN 'TONELADAS' THEN 'T'
            WHEN 'MTS' THEN 'M' WHEN 'METRO' THEN 'M' WHEN 'METROS' THEN 'M'
            ELSE upper(replace(trim(COALESCE(NULLIF(unit_of_measure, ''), NULLIF(uom, ''), 'PZA')), '.', ''))
        END
    END,
    uom = CASE
        WHEN upper(trim(COALESCE(product_type, ''))) = 'RESINA'
             AND upper(trim(COALESCE(NULLIF(unit_of_measure, ''), NULLIF(uom, ''), 'KG'))) IN ('PZA', 'PZS', 'EA', '')
            THEN 'KG'
        ELSE CASE upper(replace(trim(COALESCE(NULLIF(unit_of_measure, ''), NULLIF(uom, ''), 'PZA')), '.', ''))
            WHEN 'GR' THEN 'G' WHEN 'GRS' THEN 'G' WHEN 'GRAMO' THEN 'G' WHEN 'GRAMOS' THEN 'G'
            WHEN 'KGS' THEN 'KG' WHEN 'KILO' THEN 'KG' WHEN 'KILOS' THEN 'KG'
            WHEN 'PZS' THEN 'PZA' WHEN 'PCS' THEN 'PZA' WHEN 'PIEZA' THEN 'PZA' WHEN 'PIEZAS' THEN 'PZA'
            WHEN 'LT' THEN 'L' WHEN 'LTS' THEN 'L' WHEN 'LITRO' THEN 'L' WHEN 'LITROS' THEN 'L'
            WHEN 'TON' THEN 'T' WHEN 'TONS' THEN 'T' WHEN 'TONELADA' THEN 'T' WHEN 'TONELADAS' THEN 'T'
            WHEN 'MTS' THEN 'M' WHEN 'METRO' THEN 'M' WHEN 'METROS' THEN 'M'
            ELSE upper(replace(trim(COALESCE(NULLIF(unit_of_measure, ''), NULLIF(uom, ''), 'PZA')), '.', ''))
        END
    END;

-- Trigger para mantener sincronizadas unit_of_measure y uom en cada alta/edición de parts
CREATE OR REPLACE FUNCTION public.sync_parts_uom()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_raw TEXT;
    v_norm TEXT;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.unit_of_measure IS DISTINCT FROM OLD.unit_of_measure AND NULLIF(trim(NEW.unit_of_measure), '') IS NOT NULL THEN
            v_raw := NEW.unit_of_measure;
        ELSIF NEW.uom IS DISTINCT FROM OLD.uom AND NULLIF(trim(NEW.uom), '') IS NOT NULL THEN
            v_raw := NEW.uom;
        ELSE
            v_raw := COALESCE(NULLIF(trim(NEW.unit_of_measure), ''), NULLIF(trim(NEW.uom), ''), 'PZA');
        END IF;
    ELSE
        v_raw := COALESCE(NULLIF(trim(NEW.unit_of_measure), ''), NULLIF(trim(NEW.uom), ''));
        IF v_raw IS NULL THEN
            v_raw := CASE WHEN upper(trim(COALESCE(NEW.product_type, ''))) = 'RESINA' THEN 'KG' ELSE 'PZA' END;
        END IF;
    END IF;

    v_norm := CASE upper(replace(trim(v_raw), '.', ''))
        WHEN 'GR' THEN 'G' WHEN 'GRS' THEN 'G' WHEN 'GRAMO' THEN 'G' WHEN 'GRAMOS' THEN 'G'
        WHEN 'KGS' THEN 'KG' WHEN 'KILO' THEN 'KG' WHEN 'KILOS' THEN 'KG'
        WHEN 'PZS' THEN 'PZA' WHEN 'PCS' THEN 'PZA' WHEN 'PIEZA' THEN 'PZA' WHEN 'PIEZAS' THEN 'PZA'
        WHEN 'LT' THEN 'L' WHEN 'LTS' THEN 'L' WHEN 'LITRO' THEN 'L' WHEN 'LITROS' THEN 'L'
        WHEN 'TON' THEN 'T' WHEN 'TONS' THEN 'T' WHEN 'TONELADA' THEN 'T' WHEN 'TONELADAS' THEN 'T'
        WHEN 'MTS' THEN 'M' WHEN 'METRO' THEN 'M' WHEN 'METROS' THEN 'M'
        ELSE upper(replace(trim(v_raw), '.', ''))
    END;

    NEW.unit_of_measure := v_norm;
    NEW.uom := v_norm;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_parts_uom ON public.parts;
CREATE TRIGGER trg_sync_parts_uom
BEFORE INSERT OR UPDATE ON public.parts
FOR EACH ROW EXECUTE FUNCTION public.sync_parts_uom();

-- 2. Normalizar public.bom_structures.unit (respetando G vs KG en el BOM)
UPDATE public.bom_structures b
SET unit = COALESCE(
    CASE upper(replace(trim(COALESCE(b.unit, '')), '.', ''))
        WHEN '' THEN NULL
        WHEN 'GR' THEN 'G' WHEN 'GRS' THEN 'G' WHEN 'GRAMO' THEN 'G' WHEN 'GRAMOS' THEN 'G'
        WHEN 'KGS' THEN 'KG' WHEN 'KILO' THEN 'KG' WHEN 'KILOS' THEN 'KG'
        WHEN 'PZS' THEN 'PZA' WHEN 'PCS' THEN 'PZA' WHEN 'PIEZA' THEN 'PZA' WHEN 'PIEZAS' THEN 'PZA'
        WHEN 'LT' THEN 'L' WHEN 'LTS' THEN 'L' WHEN 'LITRO' THEN 'L' WHEN 'LITROS' THEN 'L'
        WHEN 'TON' THEN 'T' WHEN 'TONS' THEN 'T' WHEN 'TONELADA' THEN 'T' WHEN 'TONELADAS' THEN 'T'
        WHEN 'MTS' THEN 'M' WHEN 'METRO' THEN 'M' WHEN 'METROS' THEN 'M'
        ELSE upper(replace(trim(b.unit), '.', ''))
    END,
    (SELECT p.unit_of_measure FROM public.parts p WHERE p.id = b.child_id),
    'PZA'
);

-- 3. Función SQL de conversión automática entre unidades compatibles
CREATE OR REPLACE FUNCTION public.convert_uom(
    p_qty NUMERIC,
    p_from TEXT,
    p_to TEXT
)
RETURNS NUMERIC
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
    v_from TEXT;
    v_to TEXT;
    v_from_dim TEXT;
    v_to_dim TEXT;
    v_from_factor NUMERIC;
    v_to_factor NUMERIC;
BEGIN
    IF p_qty IS NULL THEN
        RETURN NULL;
    END IF;

    v_from := CASE upper(replace(trim(COALESCE(p_from, 'PZA')), '.', ''))
        WHEN 'GR' THEN 'G' WHEN 'GRS' THEN 'G' WHEN 'GRAMO' THEN 'G' WHEN 'GRAMOS' THEN 'G'
        WHEN 'KGS' THEN 'KG' WHEN 'KILO' THEN 'KG' WHEN 'KILOS' THEN 'KG'
        WHEN 'PZS' THEN 'PZA' WHEN 'PCS' THEN 'PZA' WHEN 'PIEZA' THEN 'PZA' WHEN 'PIEZAS' THEN 'PZA'
        WHEN 'LT' THEN 'L' WHEN 'LTS' THEN 'L' WHEN 'LITRO' THEN 'L' WHEN 'LITROS' THEN 'L'
        WHEN 'TON' THEN 'T' WHEN 'TONS' THEN 'T' WHEN 'TONELADA' THEN 'T' WHEN 'TONELADAS' THEN 'T'
        WHEN 'MTS' THEN 'M' WHEN 'METRO' THEN 'M' WHEN 'METROS' THEN 'M'
        ELSE upper(replace(trim(COALESCE(p_from, 'PZA')), '.', ''))
    END;

    v_to := CASE upper(replace(trim(COALESCE(p_to, v_from)), '.', ''))
        WHEN 'GR' THEN 'G' WHEN 'GRS' THEN 'G' WHEN 'GRAMO' THEN 'G' WHEN 'GRAMOS' THEN 'G'
        WHEN 'KGS' THEN 'KG' WHEN 'KILO' THEN 'KG' WHEN 'KILOS' THEN 'KG'
        WHEN 'PZS' THEN 'PZA' WHEN 'PCS' THEN 'PZA' WHEN 'PIEZA' THEN 'PZA' WHEN 'PIEZAS' THEN 'PZA'
        WHEN 'LT' THEN 'L' WHEN 'LTS' THEN 'L' WHEN 'LITRO' THEN 'L' WHEN 'LITROS' THEN 'L'
        WHEN 'TON' THEN 'T' WHEN 'TONS' THEN 'T' WHEN 'TONELADA' THEN 'T' WHEN 'TONELADAS' THEN 'T'
        WHEN 'MTS' THEN 'M' WHEN 'METRO' THEN 'M' WHEN 'METROS' THEN 'M'
        ELSE upper(replace(trim(COALESCE(p_to, v_from)), '.', ''))
    END;

    IF v_from = v_to OR (v_from IN ('PZA', 'EA') AND v_to IN ('PZA', 'EA')) THEN
        RETURN p_qty;
    END IF;

    v_from_dim := CASE
        WHEN v_from IN ('KG', 'G', 'MG', 'T', 'LB') THEN 'MASS'
        WHEN v_from IN ('M', 'CM', 'MM') THEN 'LENGTH'
        WHEN v_from IN ('L', 'ML') THEN 'VOLUME'
        ELSE 'OTHER'
    END;

    v_to_dim := CASE
        WHEN v_to IN ('KG', 'G', 'MG', 'T', 'LB') THEN 'MASS'
        WHEN v_to IN ('M', 'CM', 'MM') THEN 'LENGTH'
        WHEN v_to IN ('L', 'ML') THEN 'VOLUME'
        ELSE 'OTHER'
    END;

    IF v_from_dim = 'OTHER' OR v_from_dim <> v_to_dim THEN
        RETURN p_qty;
    END IF;

    v_from_factor := CASE v_from
        WHEN 'KG' THEN 1 WHEN 'G' THEN 0.001 WHEN 'MG' THEN 0.000001 WHEN 'T' THEN 1000 WHEN 'LB' THEN 0.45359237
        WHEN 'M' THEN 1 WHEN 'CM' THEN 0.01 WHEN 'MM' THEN 0.001
        WHEN 'L' THEN 1 WHEN 'ML' THEN 0.001
        ELSE 1
    END;

    v_to_factor := CASE v_to
        WHEN 'KG' THEN 1 WHEN 'G' THEN 0.001 WHEN 'MG' THEN 0.000001 WHEN 'T' THEN 1000 WHEN 'LB' THEN 0.45359237
        WHEN 'M' THEN 1 WHEN 'CM' THEN 0.01 WHEN 'MM' THEN 0.001
        WHEN 'L' THEN 1 WHEN 'ML' THEN 0.001
        ELSE 1
    END;

    RETURN p_qty * (v_from_factor / v_to_factor);
END;
$$;

-- 4. Upgrade transaccional de public.inventory_movements:
--    - Columna uom
--    - quantity como NUMERIC(14,4) (para soportar decimales en KG, M, L)
--      recreando automáticamente las vistas dependientes en orden topológico.
ALTER TABLE public.inventory_movements ADD COLUMN IF NOT EXISTS uom TEXT DEFAULT 'PZA';

DO $$
DECLARE
    v_col_type TEXT;
    r_view RECORD;
BEGIN
    SELECT data_type INTO v_col_type
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'inventory_movements'
      AND column_name = 'quantity';

    IF v_col_type IS NOT NULL AND v_col_type NOT IN ('numeric', 'double precision', 'real') THEN
        CREATE TEMP TABLE IF NOT EXISTS _tmp_dep_views (
            oid OID PRIMARY KEY,
            schema_name TEXT,
            view_name TEXT,
            depth INT,
            view_def TEXT
        ) ON COMMIT DROP;

        TRUNCATE TABLE _tmp_dep_views;

        INSERT INTO _tmp_dep_views (oid, schema_name, view_name, depth, view_def)
        WITH RECURSIVE dep_views AS (
            SELECT DISTINCT v.oid, n.nspname::text AS schema_name, v.relname::text AS view_name, 1 AS depth
            FROM pg_depend d
            JOIN pg_rewrite r ON r.oid = d.objid
            JOIN pg_class v ON v.oid = r.ev_class
            JOIN pg_namespace n ON n.oid = v.relnamespace
            JOIN pg_class t ON t.oid = d.refobjid
            JOIN pg_namespace nt ON nt.oid = t.relnamespace
            JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum = d.refobjsubid
            WHERE nt.nspname = 'public'
              AND t.relname = 'inventory_movements'
              AND a.attname = 'quantity'
              AND v.relkind = 'v'
            UNION
            SELECT DISTINCT v2.oid, n2.nspname::text, v2.relname::text, dv.depth + 1
            FROM dep_views dv
            JOIN pg_depend d2 ON d2.refobjid = dv.oid
            JOIN pg_rewrite r2 ON r2.oid = d2.objid
            JOIN pg_class v2 ON v2.oid = r2.ev_class
            JOIN pg_namespace n2 ON n2.oid = v2.relnamespace
            WHERE v2.relkind = 'v' AND v2.oid <> dv.oid
        )
        SELECT oid, schema_name, view_name, MAX(depth) AS depth, pg_get_viewdef(oid, true) AS view_def
        FROM dep_views
        GROUP BY oid, schema_name, view_name;

        FOR r_view IN
            SELECT schema_name, view_name FROM _tmp_dep_views ORDER BY depth DESC, view_name DESC
        LOOP
            EXECUTE format('DROP VIEW IF EXISTS %I.%I;', r_view.schema_name, r_view.view_name);
        END LOOP;

        ALTER TABLE public.inventory_movements
            ALTER COLUMN quantity TYPE NUMERIC(14,4)
            USING quantity::NUMERIC(14,4);

        FOR r_view IN
            SELECT schema_name, view_name, view_def FROM _tmp_dep_views ORDER BY depth ASC, view_name ASC
        LOOP
            EXECUTE format('CREATE OR REPLACE VIEW %I.%I AS %s', r_view.schema_name, r_view.view_name, r_view.view_def);
            EXECUTE format('GRANT SELECT ON %I.%I TO authenticated, anon;', r_view.schema_name, r_view.view_name);
        END LOOP;
    END IF;
END $$;

UPDATE public.inventory_movements m
SET uom = COALESCE(
    (SELECT p.unit_of_measure FROM public.parts p WHERE p.id = m.part_id),
    'PZA'
)
WHERE m.uom IS NULL OR trim(m.uom) = '' OR upper(trim(m.uom)) = 'PZA';

CREATE OR REPLACE FUNCTION public.inventory_movements_default_uom()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_part_uom TEXT;
BEGIN
    IF NEW.uom IS NULL OR trim(NEW.uom) = '' THEN
        SELECT unit_of_measure INTO v_part_uom FROM public.parts WHERE id = NEW.part_id;
        NEW.uom := COALESCE(NULLIF(trim(v_part_uom), ''), 'PZA');
    END IF;
    NEW.uom := CASE upper(replace(trim(NEW.uom), '.', ''))
        WHEN 'GR' THEN 'G' WHEN 'GRS' THEN 'G' WHEN 'GRAMO' THEN 'G' WHEN 'GRAMOS' THEN 'G'
        WHEN 'KGS' THEN 'KG' WHEN 'KILO' THEN 'KG' WHEN 'KILOS' THEN 'KG'
        WHEN 'PZS' THEN 'PZA' WHEN 'PCS' THEN 'PZA' WHEN 'PIEZA' THEN 'PZA' WHEN 'PIEZAS' THEN 'PZA'
        WHEN 'LT' THEN 'L' WHEN 'LTS' THEN 'L' WHEN 'LITRO' THEN 'L' WHEN 'LITROS' THEN 'L'
        WHEN 'TON' THEN 'T' WHEN 'TONS' THEN 'T' WHEN 'TONELADA' THEN 'T' WHEN 'TONELADAS' THEN 'T'
        WHEN 'MTS' THEN 'M' WHEN 'METRO' THEN 'M' WHEN 'METROS' THEN 'M'
        ELSE upper(replace(trim(NEW.uom), '.', ''))
    END;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_inventory_movements_default_uom ON public.inventory_movements;
CREATE TRIGGER trg_inventory_movements_default_uom
BEFORE INSERT ON public.inventory_movements
FOR EACH ROW EXECUTE FUNCTION public.inventory_movements_default_uom();

REVOKE ALL ON FUNCTION public.sync_parts_uom() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.inventory_movements_default_uom() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.convert_uom(NUMERIC, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.convert_uom(NUMERIC, TEXT, TEXT) TO authenticated, anon;

-- 5. Upgrade de public.cycle_count_results: soporte decimal (NUMERIC) + columna uom
ALTER TABLE public.cycle_count_results ADD COLUMN IF NOT EXISTS uom TEXT DEFAULT 'PZA';

DO $$
DECLARE
    v_col RECORD;
BEGIN
    FOR v_col IN
        SELECT column_name
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'cycle_count_results'
          AND column_name IN ('system_quantity', 'physical_quantity', 'difference')
          AND data_type NOT IN ('numeric', 'double precision', 'real')
    LOOP
        EXECUTE format(
            'ALTER TABLE public.cycle_count_results ALTER COLUMN %I TYPE NUMERIC(14,4) USING %I::NUMERIC(14,4);',
            v_col.column_name, v_col.column_name
        );
    END LOOP;
END $$;

UPDATE public.cycle_count_results c
SET uom = COALESCE(
    (SELECT p.unit_of_measure FROM public.parts p WHERE p.id = c.part_id),
    'PZA'
)
WHERE c.uom IS NULL OR trim(c.uom) = '' OR upper(trim(c.uom)) = 'PZA';

-- 6. Normalizar public.compras_ordenes_det.unidad_medida
UPDATE public.compras_ordenes_det d
SET unidad_medida = COALESCE(
    CASE upper(replace(trim(COALESCE(d.unidad_medida, '')), '.', ''))
        WHEN '' THEN NULL
        WHEN 'GR' THEN 'G' WHEN 'GRS' THEN 'G' WHEN 'GRAMO' THEN 'G' WHEN 'GRAMOS' THEN 'G'
        WHEN 'KGS' THEN 'KG' WHEN 'KILO' THEN 'KG' WHEN 'KILOS' THEN 'KG'
        WHEN 'PZS' THEN 'PZA' WHEN 'PCS' THEN 'PZA' WHEN 'PIEZA' THEN 'PZA' WHEN 'PIEZAS' THEN 'PZA'
        WHEN 'LT' THEN 'L' WHEN 'LTS' THEN 'L' WHEN 'LITRO' THEN 'L' WHEN 'LITROS' THEN 'L'
        WHEN 'TON' THEN 'T' WHEN 'TONS' THEN 'T' WHEN 'TONELADA' THEN 'T' WHEN 'TONELADAS' THEN 'T'
        WHEN 'MTS' THEN 'M' WHEN 'METRO' THEN 'M' WHEN 'METROS' THEN 'M'
        ELSE upper(replace(trim(d.unidad_medida), '.', ''))
    END,
    (SELECT p.unit_of_measure FROM public.parts p WHERE p.id = d.part_id),
    'PZA'
);

-- 7. Corregir vista public.v_aps_kitting_pendiente con conversión automática de UoM (G -> KG, etc.)
DROP VIEW IF EXISTS public.v_aps_kitting_pendiente;
CREATE VIEW public.v_aps_kitting_pendiente AS
WITH base_kit AS (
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
            NULLIF(trim(ch.unit_of_measure), ''),
            CASE WHEN upper(COALESCE(ch.product_type, '')) = 'RESINA' THEN 'KG'::text ELSE 'PZA'::text END
        ) AS stock_uom,
        (
            po.quantity_planned::NUMERIC
            * public.convert_uom(
                COALESCE(b.usage_qty, b.quantity, 0)::NUMERIC,
                COALESCE(NULLIF(trim(b.unit), ''), NULLIF(trim(ch.unit_of_measure), ''), 'PZA'),
                COALESCE(
                    NULLIF(trim(ch.unit_of_measure), ''),
                    CASE WHEN upper(COALESCE(ch.product_type, '')) = 'RESINA' THEN 'KG'::text ELSE 'PZA'::text END
                )
            )
            * (1 + COALESCE(b.scrap_pct, ch.scrap_pct, 0)::NUMERIC / 100.0)
        ) AS raw_needed,
        COALESCE(inv.stock_wms, 0::NUMERIC) AS stock_wms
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
        SELECT
            v_inventory_disponible_planeacion.part_id,
            sum(v_inventory_disponible_planeacion.quantity) AS stock_wms
        FROM public.v_inventory_disponible_planeacion
        GROUP BY v_inventory_disponible_planeacion.part_id
    ) inv ON inv.part_id = ch.id
    WHERE upper(COALESCE(po.status, '')) = ANY (ARRAY['PROGRAMADA'::text, 'EN_PROCESO'::text])
)
SELECT
    production_order_id,
    folio,
    wo_status,
    kitting_status,
    machine_id,
    machine_code,
    mold_id,
    mold_code,
    pt_part_id,
    pt_part_number,
    quantity_planned,
    child_part_id,
    child_part_number,
    child_part_name,
    stock_uom AS uom,
    (CASE
        WHEN stock_uom IN ('KG', 'G', 'MG', 'T', 'LB', 'M', 'CM', 'MM', 'L', 'ML')
            THEN round(raw_needed, 4)
        ELSE ceil(raw_needed)
    END)::NUMERIC(14,4) AS qty_needed,
    stock_wms,
    GREATEST(
        0::NUMERIC,
        (CASE
            WHEN stock_uom IN ('KG', 'G', 'MG', 'T', 'LB', 'M', 'CM', 'MM', 'L', 'ML')
                THEN round(raw_needed, 4)
            ELSE ceil(raw_needed)
        END) - stock_wms
    )::NUMERIC(14,4) AS shortage_qty
FROM base_kit;

GRANT SELECT ON public.v_aps_kitting_pendiente TO authenticated, anon;
