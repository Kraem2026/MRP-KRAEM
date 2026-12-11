-- ============================================================================
-- KRAEM MRP - Configuración Centralizada del Sistema, Multi-Planta, SUPERADMIN y RLS
-- Ejecutar este script en Supabase -> SQL Editor
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 1. Tabla Maestra de Plantas / Sedes Industriales (Creación/Edición SOLO SUPERADMIN)
CREATE TABLE IF NOT EXISTS public.plantas (
    id SERIAL PRIMARY KEY,
    code TEXT UNIQUE NOT NULL,
    nombre TEXT NOT NULL,
    ciudad TEXT DEFAULT '',
    direccion TEXT DEFAULT '',
    active BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO public.plantas (id, code, nombre, ciudad, direccion, active)
VALUES (1, 'PL-MTY', 'Planta Monterrey (Matriz)', 'Monterrey, N.L.', 'Parque Industrial Apodaca', true)
ON CONFLICT (id) DO NOTHING;

SELECT setval(
    pg_get_serial_sequence('public.plantas', 'id'),
    COALESCE((SELECT MAX(id) FROM public.plantas), 1),
    true
);

-- 2. Tabla de Parámetros Globales del Sistema (Editables desde configuracion_sistema.html)
CREATE TABLE IF NOT EXISTS public.system_settings (
    key TEXT PRIMARY KEY,
    category TEXT NOT NULL DEFAULT 'general',
    value JSONB NOT NULL DEFAULT '{}'::jsonb,
    updated_by TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 3. Tabla de Perfiles y Permisos por Usuario (Sincronizada con KraemAuth en config.js)
CREATE TABLE IF NOT EXISTS public.user_profiles (
    user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    email TEXT UNIQUE NOT NULL,
    full_name TEXT,
    username TEXT,
    area_nombre TEXT,
    empleado_id UUID DEFAULT NULL,
    plant_id INTEGER DEFAULT NULL REFERENCES public.plantas(id),
    role TEXT NOT NULL DEFAULT 'OPERADOR',
    permissions JSONB DEFAULT NULL,
    active BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.user_profiles ADD COLUMN IF NOT EXISTS username TEXT;
ALTER TABLE public.user_profiles ADD COLUMN IF NOT EXISTS area_nombre TEXT;
ALTER TABLE public.user_profiles ADD COLUMN IF NOT EXISTS empleado_id UUID DEFAULT NULL;
ALTER TABLE public.user_profiles ADD COLUMN IF NOT EXISTS plant_id INTEGER DEFAULT NULL REFERENCES public.plantas(id);

-- 4. Bóveda de Credenciales SOLO visible/editable por ADMIN / SUPERADMIN
CREATE TABLE IF NOT EXISTS public.admin_user_credentials (
    user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    password_display TEXT NOT NULL,
    updated_by TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 5. Funciones Helper de Autorización
CREATE OR REPLACE FUNCTION public.is_superadmin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.user_profiles
        WHERE user_id = auth.uid()
          AND active = true
          AND upper(role) = 'SUPERADMIN'
    );
$$;

CREATE OR REPLACE FUNCTION public.is_admin_or_superadmin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.user_profiles
        WHERE user_id = auth.uid()
          AND active = true
          AND upper(role) IN ('ADMIN', 'SUPERADMIN')
    );
$$;

CREATE OR REPLACE FUNCTION public.is_high_rank()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.user_profiles
        WHERE user_id = auth.uid()
          AND active = true
          AND upper(role) IN ('ADMIN', 'SUPERADMIN', 'GERENCIA')
    );
$$;

REVOKE ALL ON FUNCTION public.is_superadmin() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_admin_or_superadmin() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_high_rank() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_superadmin() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_admin_or_superadmin() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_high_rank() TO authenticated;

-- 6. Políticas RLS Estrictas de Gobernanza
ALTER TABLE public.plantas ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "plantas_select_auth" ON public.plantas;
CREATE POLICY "plantas_select_auth"
ON public.plantas FOR SELECT
TO authenticated
USING (true);

DROP POLICY IF EXISTS "plantas_insert_superadmin" ON public.plantas;
CREATE POLICY "plantas_insert_superadmin"
ON public.plantas FOR INSERT
TO authenticated
WITH CHECK (public.is_superadmin());

DROP POLICY IF EXISTS "plantas_update_superadmin" ON public.plantas;
CREATE POLICY "plantas_update_superadmin"
ON public.plantas FOR UPDATE
TO authenticated
USING (public.is_superadmin())
WITH CHECK (public.is_superadmin());

DROP POLICY IF EXISTS "plantas_delete_superadmin" ON public.plantas;
CREATE POLICY "plantas_delete_superadmin"
ON public.plantas FOR DELETE
TO authenticated
USING (public.is_superadmin());

ALTER TABLE public.system_settings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "system_settings_read_auth" ON public.system_settings;
CREATE POLICY "system_settings_read_auth"
ON public.system_settings FOR SELECT
TO authenticated
USING (true);

DROP POLICY IF EXISTS "system_settings_write_auth" ON public.system_settings;
DROP POLICY IF EXISTS "system_settings_insert_high_rank" ON public.system_settings;
CREATE POLICY "system_settings_insert_high_rank"
ON public.system_settings FOR INSERT
TO authenticated
WITH CHECK (public.is_high_rank());

DROP POLICY IF EXISTS "system_settings_update_high_rank" ON public.system_settings;
CREATE POLICY "system_settings_update_high_rank"
ON public.system_settings FOR UPDATE
TO authenticated
USING (public.is_high_rank())
WITH CHECK (public.is_high_rank());

DROP POLICY IF EXISTS "system_settings_delete_superadmin" ON public.system_settings;
CREATE POLICY "system_settings_delete_superadmin"
ON public.system_settings FOR DELETE
TO authenticated
USING (public.is_superadmin());

-- Trigger de protección para que nadie pueda remover o alterar privilegios de SUPERADMIN en system_settings
CREATE OR REPLACE FUNCTION public.protect_superadmin_security_settings()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_is_sa BOOLEAN := (auth.uid() IS NULL) OR public.is_superadmin();
    v_high_roles JSONB;
    v_matrix JSONB;
    v_sa_full CONSTANT JSONB := '{
        "dashboard":{"view":true,"edit":true},
        "ingenieria":{"view":true,"edit":true},
        "planeacion":{"view":true,"edit":true},
        "calidad":{"view":true,"edit":true},
        "wms":{"view":true,"edit":true},
        "compras":{"view":true,"edit":true},
        "produccion":{"view":true,"edit":true},
        "rh_5s":{"view":true,"edit":true},
        "rh_asistencia":{"view":true,"edit":true},
        "rh_solicitudes":{"view":true,"edit":true},
        "rh_capacitacion":{"view":true,"edit":true},
        "rh_prenomina":{"view":true,"edit":true},
        "rh_personal":{"view":true,"edit":true},
        "configuracion":{"view":true,"edit":true}
    }'::jsonb;
BEGIN
    IF NEW.key = 'seguridad' THEN
        IF TG_OP = 'UPDATE' AND NOT v_is_sa AND (OLD.value ? 'high_rank_roles') THEN
            v_high_roles := OLD.value->'high_rank_roles';
        ELSE
            v_high_roles := COALESCE(NEW.value->'high_rank_roles', '["SUPERADMIN","ADMIN","GERENCIA"]'::jsonb);
        END IF;

        IF jsonb_typeof(v_high_roles) <> 'array' THEN
            v_high_roles := '["SUPERADMIN","ADMIN","GERENCIA"]'::jsonb;
        END IF;

        IF NOT EXISTS (
            SELECT 1 FROM jsonb_array_elements_text(v_high_roles) AS r(val)
            WHERE upper(r.val) = 'SUPERADMIN'
        ) THEN
            v_high_roles := '["SUPERADMIN"]'::jsonb || v_high_roles;
        END IF;

        v_matrix := COALESCE(NEW.value->'role_matrix', '{}'::jsonb);
        IF TG_OP = 'UPDATE' AND NOT v_is_sa AND ((OLD.value->'role_matrix') ? 'ADMIN') THEN
            v_matrix := v_matrix || jsonb_build_object('ADMIN', OLD.value->'role_matrix'->'ADMIN');
        END IF;
        v_matrix := v_matrix || jsonb_build_object('SUPERADMIN', v_sa_full);
        NEW.value := COALESCE(NEW.value, '{}'::jsonb) || jsonb_build_object('high_rank_roles', v_high_roles, 'role_matrix', v_matrix);
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_superadmin_security_settings ON public.system_settings;
CREATE TRIGGER trg_protect_superadmin_security_settings
BEFORE INSERT OR UPDATE ON public.system_settings
FOR EACH ROW EXECUTE FUNCTION public.protect_superadmin_security_settings();

ALTER TABLE public.user_profiles ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "user_profiles_read_auth" ON public.user_profiles;
CREATE POLICY "user_profiles_read_auth"
ON public.user_profiles FOR SELECT
TO authenticated
USING (true);

DROP POLICY IF EXISTS "user_profiles_write_auth" ON public.user_profiles;
DROP POLICY IF EXISTS "user_profiles_insert_superadmin" ON public.user_profiles;
CREATE POLICY "user_profiles_insert_superadmin"
ON public.user_profiles FOR INSERT
TO authenticated
WITH CHECK (public.is_superadmin());

DROP POLICY IF EXISTS "user_profiles_update_admin" ON public.user_profiles;
CREATE POLICY "user_profiles_update_admin"
ON public.user_profiles FOR UPDATE
TO authenticated
USING (
    public.is_superadmin()
    OR (
        public.is_admin_or_superadmin()
        AND upper(role) NOT IN ('ADMIN', 'SUPERADMIN')
    )
)
WITH CHECK (
    public.is_superadmin()
    OR (
        public.is_admin_or_superadmin()
        AND upper(role) NOT IN ('ADMIN', 'SUPERADMIN')
    )
);

DROP POLICY IF EXISTS "user_profiles_delete_superadmin" ON public.user_profiles;
CREATE POLICY "user_profiles_delete_superadmin"
ON public.user_profiles FOR DELETE
TO authenticated
USING (
    public.is_superadmin()
    AND upper(role) <> 'SUPERADMIN'
);

ALTER TABLE public.admin_user_credentials ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "admin_creds_strict_admin" ON public.admin_user_credentials;
CREATE POLICY "admin_creds_strict_admin"
ON public.admin_user_credentials FOR ALL
TO authenticated
USING (
    public.is_superadmin()
    OR (
        public.is_admin_or_superadmin()
        AND NOT EXISTS (
            SELECT 1 FROM public.user_profiles up
            WHERE up.user_id = admin_user_credentials.user_id
              AND upper(up.role) IN ('ADMIN', 'SUPERADMIN')
        )
    )
)
WITH CHECK (
    public.is_superadmin()
    OR (
        public.is_admin_or_superadmin()
        AND NOT EXISTS (
            SELECT 1 FROM public.user_profiles up
            WHERE up.user_id = admin_user_credentials.user_id
              AND upper(up.role) IN ('ADMIN', 'SUPERADMIN')
        )
    )
);

-- 7. Trigger automático para nuevos usuarios creados directamente en Supabase Auth
CREATE OR REPLACE FUNCTION public.handle_new_kraem_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    INSERT INTO public.user_profiles (user_id, email, full_name, username, area_nombre, role, plant_id, active)
    VALUES (
        NEW.id,
        NEW.email,
        COALESCE(NEW.raw_user_meta_data->>'full_name', split_part(NEW.email, '@', 1)),
        COALESCE(NEW.raw_user_meta_data->>'username', split_part(NEW.email, '@', 1)),
        NEW.raw_user_meta_data->>'area_nombre',
        COALESCE(NULLIF(upper(NEW.raw_user_meta_data->>'role'), ''), 'OPERADOR'),
        NULLIF(NEW.raw_user_meta_data->>'plant_id', '')::INTEGER,
        true
    )
    ON CONFLICT (user_id) DO NOTHING;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created_kraem ON auth.users;
CREATE TRIGGER on_auth_user_created_kraem
AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION public.handle_new_kraem_user();

-- 8. RPC: Crear nuevo usuario en auth.users + perfil + bóveda (SOLO SUPERADMIN)
CREATE OR REPLACE FUNCTION public.admin_create_kraem_user(
    p_email TEXT,
    p_password TEXT,
    p_full_name TEXT,
    p_username TEXT,
    p_area_nombre TEXT,
    p_role TEXT,
    p_empleado_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
    v_uid UUID := gen_random_uuid();
    v_email TEXT := lower(trim(p_email));
    v_caller_email TEXT;
    v_full_name TEXT := p_full_name;
    v_area_nombre TEXT := p_area_nombre;
    v_role TEXT := COALESCE(NULLIF(upper(trim(p_role)), ''), 'OPERADOR');
BEGIN
    IF NOT public.is_superadmin() THEN
        RAISE EXCEPTION 'Acceso denegado: únicamente SUPERADMIN puede crear usuarios.';
    END IF;

    IF v_role = 'SUPERADMIN' AND NOT public.is_superadmin() THEN
        RAISE EXCEPTION 'Acceso denegado: únicamente SUPERADMIN puede crear cuentas SUPERADMIN.';
    END IF;

    IF v_email = '' OR length(coalesce(p_password, '')) < 6 THEN
        RAISE EXCEPTION 'Email válido y contraseña de al menos 6 caracteres son obligatorios.';
    END IF;

    IF EXISTS (SELECT 1 FROM auth.users WHERE lower(email) = v_email) THEN
        RAISE EXCEPTION 'Ya existe un usuario registrado con el correo %', v_email;
    END IF;

    IF p_empleado_id IS NOT NULL AND to_regclass('public.rh_empleados') IS NOT NULL THEN
        SELECT e.nombre_completo, ag.nombre
        INTO v_full_name, v_area_nombre
        FROM public.rh_empleados e
        LEFT JOIN public.areas_generales ag ON ag.id = e.area_general_id
        WHERE e.id = p_empleado_id;

        v_full_name := COALESCE(NULLIF(v_full_name, ''), p_full_name);
        v_area_nombre := COALESCE(NULLIF(v_area_nombre, ''), p_area_nombre);
    END IF;

    SELECT email INTO v_caller_email FROM auth.users WHERE id = auth.uid();

    INSERT INTO auth.users (
        instance_id, id, aud, role, email, encrypted_password,
        email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
        created_at, updated_at, confirmation_token, email_change, email_change_token_new, recovery_token
    ) VALUES (
        '00000000-0000-0000-0000-000000000000',
        v_uid,
        'authenticated',
        'authenticated',
        v_email,
        crypt(p_password, gen_salt('bf')),
        now(),
        '{"provider":"email","providers":["email"]}'::jsonb,
        jsonb_build_object('full_name', v_full_name, 'username', p_username, 'area_nombre', v_area_nombre, 'role', v_role, 'empleado_id', p_empleado_id),
        now(), now(), '', '', '', ''
    );

    INSERT INTO auth.identities (
        id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at
    ) VALUES (
        gen_random_uuid(),
        v_uid,
        jsonb_build_object('sub', v_uid::text, 'email', v_email, 'email_verified', true),
        'email',
        v_uid::text,
        now(), now(), now()
    );

    INSERT INTO public.user_profiles (user_id, email, full_name, username, area_nombre, empleado_id, role, active)
    VALUES (v_uid, v_email, v_full_name, p_username, v_area_nombre, p_empleado_id, v_role, true)
    ON CONFLICT (user_id) DO UPDATE SET
        full_name = EXCLUDED.full_name,
        username = EXCLUDED.username,
        area_nombre = EXCLUDED.area_nombre,
        empleado_id = EXCLUDED.empleado_id,
        role = EXCLUDED.role,
        updated_at = now();

    INSERT INTO public.admin_user_credentials (user_id, password_display, updated_by, updated_at)
    VALUES (v_uid, p_password, v_caller_email, now())
    ON CONFLICT (user_id) DO UPDATE SET
        password_display = EXCLUDED.password_display,
        updated_by = EXCLUDED.updated_by,
        updated_at = now();

    RETURN v_uid;
END;
$$;

-- 9. RPC: Cambiar contraseña de cualquier usuario (ADMIN / SUPERADMIN)
CREATE OR REPLACE FUNCTION public.admin_reset_kraem_password(
    p_user_id UUID,
    p_new_password TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
    v_caller_email TEXT;
    v_target_role TEXT;
BEGIN
    IF NOT public.is_admin_or_superadmin() THEN
        RAISE EXCEPTION 'Acceso denegado: únicamente ADMIN o SUPERADMIN puede cambiar contraseñas.';
    END IF;

    SELECT upper(role) INTO v_target_role FROM public.user_profiles WHERE user_id = p_user_id;
    IF v_target_role IN ('ADMIN', 'SUPERADMIN') AND NOT public.is_superadmin() THEN
        RAISE EXCEPTION 'Acceso denegado: únicamente SUPERADMIN puede cambiar la contraseña de cuentas ADMIN o SUPERADMIN.';
    END IF;

    IF length(coalesce(p_new_password, '')) < 6 THEN
        RAISE EXCEPTION 'La nueva contraseña debe tener al menos 6 caracteres.';
    END IF;

    UPDATE auth.users
    SET encrypted_password = crypt(p_new_password, gen_salt('bf')),
        updated_at = now()
    WHERE id = p_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Usuario no encontrado en auth.users.';
    END IF;

    SELECT email INTO v_caller_email FROM auth.users WHERE id = auth.uid();

    INSERT INTO public.admin_user_credentials (user_id, password_display, updated_by, updated_at)
    VALUES (p_user_id, p_new_password, v_caller_email, now())
    ON CONFLICT (user_id) DO UPDATE SET
        password_display = EXCLUDED.password_display,
        updated_by = EXCLUDED.updated_by,
        updated_at = now();

    RETURN true;
END;
$$;

-- 10. RPC: Eliminar cuenta de usuario por completo (SOLO SUPERADMIN, protege cuentas SUPERADMIN)
CREATE OR REPLACE FUNCTION public.admin_delete_kraem_user(
    p_user_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
    v_target_role TEXT;
BEGIN
    IF NOT public.is_superadmin() THEN
        RAISE EXCEPTION 'Acceso denegado: únicamente SUPERADMIN puede eliminar cuentas.';
    END IF;

    IF p_user_id = auth.uid() THEN
        RAISE EXCEPTION 'No puedes eliminar tu propia cuenta activa.';
    END IF;

    SELECT upper(role) INTO v_target_role FROM public.user_profiles WHERE user_id = p_user_id;
    IF v_target_role = 'SUPERADMIN' THEN
        RAISE EXCEPTION 'No se puede eliminar una cuenta SUPERADMIN.';
    END IF;

    DELETE FROM public.admin_user_credentials WHERE user_id = p_user_id;
    DELETE FROM public.user_profiles WHERE user_id = p_user_id;
    DELETE FROM auth.identities WHERE user_id = p_user_id;
    DELETE FROM auth.users WHERE id = p_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Usuario no encontrado en auth.users.';
    END IF;

    RETURN true;
END;
$$;

-- 11. Trigger automático: si cambia nombre o área en rh_empleados, sincroniza user_profiles
CREATE OR REPLACE FUNCTION public.sync_user_profile_from_empleado()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_area_nombre TEXT;
BEGIN
    SELECT nombre INTO v_area_nombre FROM public.areas_generales WHERE id = NEW.area_general_id;
    UPDATE public.user_profiles
    SET full_name = NEW.nombre_completo,
        area_nombre = COALESCE(v_area_nombre, area_nombre),
        updated_at = now()
    WHERE empleado_id = NEW.id;
    RETURN NEW;
END;
$$;

DO $$
BEGIN
    IF to_regclass('public.rh_empleados') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_sync_user_from_empleado ON public.rh_empleados;
        CREATE TRIGGER trg_sync_user_from_empleado
        AFTER INSERT OR UPDATE OF nombre_completo, area_general_id ON public.rh_empleados
        FOR EACH ROW EXECUTE FUNCTION public.sync_user_profile_from_empleado();
    END IF;
END $$;

REVOKE ALL ON FUNCTION public.handle_new_kraem_user() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.protect_superadmin_security_settings() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.sync_user_profile_from_empleado() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.admin_create_kraem_user(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_reset_kraem_password(UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_delete_kraem_user(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_create_kraem_user(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_reset_kraem_password(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_delete_kraem_user(UUID) TO authenticated;

-- Re-sanear registro de seguridad actual para asegurar SUPERADMIN en role_matrix y high_rank_roles
UPDATE public.system_settings SET updated_at = now() WHERE key = 'seguridad';
