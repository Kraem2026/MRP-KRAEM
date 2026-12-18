-- ============================================================================
-- KRAEM ERP by GO·ON — Migración Opción 1: 2.1 Comercial, Embarques FIFO & Retornables
-- Tablas: embarques_ordenes, embarques_det, embarques_retornables_movs
-- Vista: v_retornables_saldo_cliente (security_invoker = true)
-- SGC ISO: KR-SYS-EMB-0001 y KR-SYS-EMB-0002
-- ============================================================================

-- 1. Cabecera de Órdenes de Embarque / Remisiones
CREATE TABLE IF NOT EXISTS public.embarques_ordenes (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  folio text NOT NULL UNIQUE,
  planta_id integer REFERENCES public.plantas(id) ON DELETE SET NULL,
  cliente_id bigint NOT NULL REFERENCES public.clientes(id) ON DELETE RESTRICT,
  cliente_nombre text NOT NULL,
  planta_destino text,
  fecha_embarque date NOT NULL DEFAULT CURRENT_DATE,
  estatus text NOT NULL DEFAULT 'BORRADOR'
    CHECK (estatus IN ('BORRADOR', 'CARGANDO', 'DESPACHADO', 'ENTREGADO', 'CANCELADO')),
  transportista text,
  placas text,
  chofer text,
  sello text,
  factura_remision text,
  orden_compra_cliente text,
  observaciones text,
  total_piezas numeric(14,4) NOT NULL DEFAULT 0,
  total_bultos integer NOT NULL DEFAULT 0,
  peso_bruto_kg numeric(12,2) NOT NULL DEFAULT 0,
  creado_por_id uuid,
  creado_por text,
  despachado_por text,
  despachado_at timestamptz,
  entregado_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_embarques_ordenes_cliente ON public.embarques_ordenes (cliente_id);
CREATE INDEX IF NOT EXISTS idx_embarques_ordenes_fecha ON public.embarques_ordenes (fecha_embarque DESC);
CREATE INDEX IF NOT EXISTS idx_embarques_ordenes_estatus ON public.embarques_ordenes (estatus);
CREATE INDEX IF NOT EXISTS idx_embarques_ordenes_planta ON public.embarques_ordenes (planta_id);

-- 2. Detalle de Lotes / Partidas por Embarque
CREATE TABLE IF NOT EXISTS public.embarques_det (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  embarque_id bigint NOT NULL REFERENCES public.embarques_ordenes(id) ON DELETE CASCADE,
  requerimiento_id bigint REFERENCES public.requerimientos(id) ON DELETE SET NULL,
  part_id bigint NOT NULL REFERENCES public.parts(id) ON DELETE RESTRICT,
  part_number text NOT NULL,
  part_name text,
  uom text NOT NULL DEFAULT 'PZA',
  lot_number text,
  area_origen text,
  area_id integer,
  location_id integer,
  location_origen text,
  container_id integer,
  container_code text,
  cantidad numeric(14,4) NOT NULL CHECK (cantidad > 0),
  cajas_tarimas integer NOT NULL DEFAULT 1,
  peso_bruto_kg numeric(12,2) NOT NULL DEFAULT 0,
  fifo_validado boolean NOT NULL DEFAULT true,
  fifo_nota text,
  inventory_movement_id integer,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_embarques_det_embarque ON public.embarques_det (embarque_id);
CREATE INDEX IF NOT EXISTS idx_embarques_det_part ON public.embarques_det (part_id);
CREATE INDEX IF NOT EXISTS idx_embarques_det_req ON public.embarques_det (requerimiento_id);

-- 3. Bitácora de Movimientos de Empaques Retornables por Cliente
CREATE TABLE IF NOT EXISTS public.embarques_retornables_movs (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  planta_id integer REFERENCES public.plantas(id) ON DELETE SET NULL,
  cliente_id bigint NOT NULL REFERENCES public.clientes(id) ON DELETE RESTRICT,
  cliente_nombre text NOT NULL,
  embarque_id bigint REFERENCES public.embarques_ordenes(id) ON DELETE SET NULL,
  empaque_id uuid REFERENCES public.empaques(id) ON DELETE SET NULL,
  codigo_retornable text NOT NULL,
  descripcion text NOT NULL,
  tipo_movimiento text NOT NULL
    CHECK (tipo_movimiento IN ('SALIDA_CLIENTE', 'RETORNO_CLIENTE', 'AJUSTE_POS', 'AJUSTE_NEG')),
  cantidad integer NOT NULL CHECK (cantidad > 0),
  referencia text,
  fecha_movimiento date NOT NULL DEFAULT CURRENT_DATE,
  usuario_id uuid,
  usuario_email text,
  notas text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_retornables_cliente ON public.embarques_retornables_movs (cliente_id, codigo_retornable);
CREATE INDEX IF NOT EXISTS idx_retornables_embarque ON public.embarques_retornables_movs (embarque_id);
CREATE INDEX IF NOT EXISTS idx_retornables_fecha ON public.embarques_retornables_movs (fecha_movimiento DESC);
CREATE INDEX IF NOT EXISTS idx_retornables_planta ON public.embarques_retornables_movs (planta_id);
CREATE INDEX IF NOT EXISTS idx_retornables_empaque ON public.embarques_retornables_movs (empaque_id);

-- 4. Vista consolidada de Saldo de Retornables en Planta Cliente
CREATE OR REPLACE VIEW public.v_retornables_saldo_cliente
WITH (security_invoker = true) AS
SELECT
  m.cliente_id,
  MAX(m.cliente_nombre) AS cliente_nombre,
  m.empaque_id,
  m.codigo_retornable,
  MAX(m.descripcion) AS descripcion,
  COALESCE(SUM(CASE WHEN m.tipo_movimiento IN ('SALIDA_CLIENTE', 'AJUSTE_POS') THEN m.cantidad ELSE 0 END), 0)::bigint AS enviados,
  COALESCE(SUM(CASE WHEN m.tipo_movimiento IN ('RETORNO_CLIENTE', 'AJUSTE_NEG') THEN m.cantidad ELSE 0 END), 0)::bigint AS devueltos,
  COALESCE(SUM(
    CASE
      WHEN m.tipo_movimiento IN ('SALIDA_CLIENTE', 'AJUSTE_POS') THEN m.cantidad
      WHEN m.tipo_movimiento IN ('RETORNO_CLIENTE', 'AJUSTE_NEG') THEN -m.cantidad
      ELSE 0
    END
  ), 0)::bigint AS saldo_en_cliente,
  MAX(m.created_at) AS ultimo_movimiento
FROM public.embarques_retornables_movs m
GROUP BY m.cliente_id, m.empaque_id, m.codigo_retornable;

-- 5. RLS y Permisos
ALTER TABLE public.embarques_ordenes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.embarques_det ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.embarques_retornables_movs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS embarques_ordenes_auth_select ON public.embarques_ordenes;
DROP POLICY IF EXISTS embarques_ordenes_auth_insert ON public.embarques_ordenes;
DROP POLICY IF EXISTS embarques_ordenes_auth_update ON public.embarques_ordenes;
DROP POLICY IF EXISTS embarques_ordenes_auth_delete ON public.embarques_ordenes;

CREATE POLICY embarques_ordenes_auth_select ON public.embarques_ordenes
  FOR SELECT TO authenticated USING ((select auth.uid()) IS NOT NULL);
CREATE POLICY embarques_ordenes_auth_insert ON public.embarques_ordenes
  FOR INSERT TO authenticated WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY embarques_ordenes_auth_update ON public.embarques_ordenes
  FOR UPDATE TO authenticated USING ((select auth.uid()) IS NOT NULL) WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY embarques_ordenes_auth_delete ON public.embarques_ordenes
  FOR DELETE TO authenticated USING ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS embarques_det_auth_select ON public.embarques_det;
DROP POLICY IF EXISTS embarques_det_auth_insert ON public.embarques_det;
DROP POLICY IF EXISTS embarques_det_auth_update ON public.embarques_det;
DROP POLICY IF EXISTS embarques_det_auth_delete ON public.embarques_det;

CREATE POLICY embarques_det_auth_select ON public.embarques_det
  FOR SELECT TO authenticated USING ((select auth.uid()) IS NOT NULL);
CREATE POLICY embarques_det_auth_insert ON public.embarques_det
  FOR INSERT TO authenticated WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY embarques_det_auth_update ON public.embarques_det
  FOR UPDATE TO authenticated USING ((select auth.uid()) IS NOT NULL) WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY embarques_det_auth_delete ON public.embarques_det
  FOR DELETE TO authenticated USING ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS embarques_retornables_auth_select ON public.embarques_retornables_movs;
DROP POLICY IF EXISTS embarques_retornables_auth_insert ON public.embarques_retornables_movs;
DROP POLICY IF EXISTS embarques_retornables_auth_update ON public.embarques_retornables_movs;
DROP POLICY IF EXISTS embarques_retornables_auth_delete ON public.embarques_retornables_movs;

CREATE POLICY embarques_retornables_auth_select ON public.embarques_retornables_movs
  FOR SELECT TO authenticated USING ((select auth.uid()) IS NOT NULL);
CREATE POLICY embarques_retornables_auth_insert ON public.embarques_retornables_movs
  FOR INSERT TO authenticated WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY embarques_retornables_auth_update ON public.embarques_retornables_movs
  FOR UPDATE TO authenticated USING ((select auth.uid()) IS NOT NULL) WITH CHECK ((select auth.uid()) IS NOT NULL);
CREATE POLICY embarques_retornables_auth_delete ON public.embarques_retornables_movs
  FOR DELETE TO authenticated USING ((select auth.uid()) IS NOT NULL);

GRANT SELECT, INSERT, UPDATE, DELETE ON public.embarques_ordenes, public.embarques_det, public.embarques_retornables_movs TO authenticated;
GRANT SELECT ON public.v_retornables_saldo_cliente TO authenticated;

-- 6. Registro oficial de formatos SGC ISO 9001 / IATF 16949
INSERT INTO public.sgc_documentos_revisiones
  (doc_codigo, doc_nombre, revision, fecha_revision, descripcion_cambio, elaboro, reviso, aprobo, estatus, autorizado_por, autorizado_at)
SELECT
  'KR-SYS-EMB-0001',
  'Packing List y Remisión Oficial de Embarque FIFO',
  '01',
  CURRENT_DATE,
  'Emisión inicial del formato oficial controlado de Packing List / Remisión con trazabilidad de lotes FIFO, sellos, transporte y retornables.',
  'Sistemas / Logística',
  'Coordinación WMS & Embarques',
  'Calidad / SGC',
  'VIGENTE',
  'SISTEMA SGC',
  now()
WHERE NOT EXISTS (
  SELECT 1 FROM public.sgc_documentos_revisiones WHERE doc_codigo = 'KR-SYS-EMB-0001'
);

INSERT INTO public.sgc_documentos_revisiones
  (doc_codigo, doc_nombre, revision, fecha_revision, descripcion_cambio, elaboro, reviso, aprobo, estatus, autorizado_por, autorizado_at)
SELECT
  'KR-SYS-EMB-0002',
  'Estado de Cuenta y Control de Empaques Retornables por Cliente',
  '01',
  CURRENT_DATE,
  'Emisión inicial del reporte controlado de balance de contenedores, carros y empaques retornables en planta cliente.',
  'Sistemas / Logística',
  'Coordinación WMS & Embarques',
  'Calidad / SGC',
  'VIGENTE',
  'SISTEMA SGC',
  now()
WHERE NOT EXISTS (
  SELECT 1 FROM public.sgc_documentos_revisiones WHERE doc_codigo = 'KR-SYS-EMB-0002'
);
