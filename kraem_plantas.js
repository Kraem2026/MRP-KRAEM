/**
 * KRAEM by APEX SYSTEM - Multi-Plant Architecture & Scope Controller (kraem_plantas.js)
 * Catálogo de Plantas sincronizado 100% con Supabase (`public.plantas`) y control estricto
 * de creación/edición/eliminación reservado exclusivamente para el rol SUPERADMIN.
 */

(function (window) {
  'use strict';

  var FALLBACK_PLANT = { id: 1, code: 'PL-MTY', nombre: 'Planta Monterrey (Matriz)', ciudad: 'Monterrey, N.L.', direccion: 'Parque Industrial Apodaca', active: true };
  var _plantsCache = [FALLBACK_PLANT];
  var _loadedFromDb = false;
  var _loadingPromise = null;

  function broadcastPlantsUpdated(plantsList) {
    var evt = new CustomEvent('kraem:plantsupdated', { detail: plantsList });
    document.dispatchEvent(evt);

    if (window.self !== window.top) {
      try {
        window.parent.postMessage({ type: 'KRAEM_PLANTS_UPDATED', plants: plantsList }, '*');
      } catch (e) {}
    } else {
      var frame = document.getElementById('appWorkspaceFrame');
      if (frame && frame.contentWindow) {
        try {
          frame.contentWindow.postMessage({ type: 'KRAEM_PLANTS_UPDATED', plants: plantsList }, '*');
        } catch (e) {}
      }
    }
  }

  var KraemPlant = {
    STORAGE_ACTIVE_ID: 'kraem_active_plant_id',

    isSuperAdmin: function () {
      return !!(window.KraemAuth && typeof window.KraemAuth.isSuperAdmin === 'function' && window.KraemAuth.isSuperAdmin());
    },

    isLoaded: function () {
      return _loadedFromDb;
    },

    /**
     * Cargar catálogo de plantas desde Supabase (`public.plantas`)
     */
    loadFromSupabase: async function (force) {
      if (_loadingPromise && !force) return _loadingPromise;
      var self = this;

      _loadingPromise = (async function () {
        if (!window.client || typeof window.client.from !== 'function') {
          return _plantsCache;
        }
        try {
          var res = await window.client
            .from('plantas')
            .select('*')
            .order('id', { ascending: true });

          if (!res.error && Array.isArray(res.data) && res.data.length > 0) {
            _plantsCache = res.data;
            _loadedFromDb = true;

            // Validar que la planta activa exista y esté activa
            var activeId = parseInt(localStorage.getItem(self.STORAGE_ACTIVE_ID), 10);
            var activeStillValid = _plantsCache.find(function (p) { return p.id === activeId && p.active !== false; });
            if (!activeStillValid) {
              var firstActive = _plantsCache.find(function (p) { return p.active !== false; }) || _plantsCache[0];
              if (firstActive) {
                localStorage.setItem(self.STORAGE_ACTIVE_ID, String(firstActive.id));
              }
            }

            // Limpiar claves obsoletas de localStorage si existían
            try {
              localStorage.removeItem('kraem_plantas_db_v1');
              localStorage.removeItem('kraem_area_general_plant_map_v1');
            } catch (_) {}

            self.updateUI();
            broadcastPlantsUpdated(_plantsCache);
          } else if (res.error) {
            console.warn('[KraemPlant] No se pudo consultar public.plantas:', res.error.message);
          }
        } catch (err) {
          console.warn('[KraemPlant] Error al cargar plantas desde Supabase:', err);
        } finally {
          _loadingPromise = null;
        }
        return _plantsCache;
      })();

      return _loadingPromise;
    },

    /**
     * Obtener listado en caché (sincronizado con Supabase)
     */
    getPlants: function () {
      return _plantsCache.slice();
    },

    /**
     * Crear nueva planta (SOLO SUPERADMIN, persistido en Supabase)
     */
    createPlant: async function (payload) {
      if (!this.isSuperAdmin()) {
        return { ok: false, error: 'Acceso denegado: únicamente SUPERADMIN puede dar de alta nuevas plantas.' };
      }
      var res = await window.client
        .from('plantas')
        .insert([{
          code: String(payload.code || '').trim().toUpperCase(),
          nombre: String(payload.nombre || '').trim(),
          ciudad: String(payload.ciudad || '').trim(),
          direccion: String(payload.direccion || '').trim(),
          active: payload.active !== false
        }])
        .select()
        .single();

      if (res.error) {
        return { ok: false, error: res.error.message };
      }
      await this.loadFromSupabase(true);
      return { ok: true, data: res.data };
    },

    /**
     * Actualizar datos de una planta (SOLO SUPERADMIN, persistido en Supabase)
     */
    updatePlant: async function (plantId, payload) {
      if (!this.isSuperAdmin()) {
        return { ok: false, error: 'Acceso denegado: únicamente SUPERADMIN puede editar plantas.' };
      }
      plantId = parseInt(plantId, 10);
      var res = await window.client
        .from('plantas')
        .update({
          code: String(payload.code || '').trim().toUpperCase(),
          nombre: String(payload.nombre || '').trim(),
          ciudad: String(payload.ciudad || '').trim(),
          direccion: String(payload.direccion || '').trim(),
          active: payload.active !== false,
          updated_at: new Date().toISOString()
        })
        .eq('id', plantId)
        .select()
        .single();

      if (res.error) {
        return { ok: false, error: res.error.message };
      }
      await this.loadFromSupabase(true);
      return { ok: true, data: res.data };
    },

    /**
     * Activar / desactivar una planta (SOLO SUPERADMIN)
     */
    togglePlantActive: async function (plantId, nextActive) {
      if (!this.isSuperAdmin()) {
        return { ok: false, error: 'Acceso denegado: únicamente SUPERADMIN puede activar o desactivar plantas.' };
      }
      plantId = parseInt(plantId, 10);
      if (plantId === this.getActivePlant().id && !nextActive) {
        return { ok: false, error: 'No puedes desactivar la planta actualmente en uso. Cambia de planta primero.' };
      }
      var res = await window.client
        .from('plantas')
        .update({ active: !!nextActive, updated_at: new Date().toISOString() })
        .eq('id', plantId);

      if (res.error) {
        return { ok: false, error: res.error.message };
      }
      await this.loadFromSupabase(true);
      return { ok: true };
    },

    /**
     * Eliminar permanentemente una planta (SOLO SUPERADMIN)
     */
    deletePlant: async function (plantId) {
      if (!this.isSuperAdmin()) {
        return { ok: false, error: 'Acceso denegado: únicamente SUPERADMIN puede eliminar plantas.' };
      }
      plantId = parseInt(plantId, 10);
      var plants = this.getPlants();
      if (plants.length <= 1) {
        return { ok: false, error: 'No se puede eliminar la única planta del sistema. Debe existir al menos una sede.' };
      }
      if (plantId === this.getActivePlant().id) {
        return { ok: false, error: 'Cambia de planta activa antes de eliminar la sede en uso.' };
      }
      var res = await window.client
        .from('plantas')
        .delete()
        .eq('id', plantId);

      if (res.error) {
        return { ok: false, error: res.error.message };
      }
      await this.loadFromSupabase(true);
      return { ok: true };
    },

    /**
     * Obtener la planta activa actual
     */
    getActivePlant: function () {
      var plants = this.getPlants();
      var activeId = parseInt(localStorage.getItem(this.STORAGE_ACTIVE_ID), 10);
      if (!activeId) {
        activeId = plants[0] ? plants[0].id : 1;
        localStorage.setItem(this.STORAGE_ACTIVE_ID, String(activeId));
      }
      var found = plants.find(function (p) { return p.id === activeId; });
      return found || plants[0] || FALLBACK_PLANT;
    },

    /**
     * Verificar si el usuario actual tiene permiso para alternar plantas
     */
    canSwitchPlant: function () {
      if (window.KraemAuth) {
        if (typeof window.KraemAuth.isHighRank === 'function' && window.KraemAuth.isHighRank()) return true;
        var role = (window.KraemAuth.role || '').toUpperCase();
        if (role === 'ADMIN' || role === 'SUPERADMIN' || role === 'GERENCIA') return true;
      }
      return false;
    },

    /**
     * Cambiar la planta de trabajo activa (preferencia de sesión en UI)
     */
    setActivePlant: function (plantId) {
      plantId = parseInt(plantId, 10);
      var plants = this.getPlants();
      var target = plants.find(function (p) { return p.id === plantId; });
      if (!target) return false;

      if (!this.canSwitchPlant()) {
        var userAssigned = this.getUserAssignedPlantId();
        if (userAssigned && userAssigned !== plantId) {
          alert('Acceso restringido: Tu perfil está asignado exclusivamente a ' + (this.getPlantById(userAssigned)?.nombre || 'otra planta') + '.');
          return false;
        }
      }

      localStorage.setItem(this.STORAGE_ACTIVE_ID, String(plantId));

      var evt = new CustomEvent('kraem:plantchange', { detail: target });
      document.dispatchEvent(evt);

      if (window.self !== window.top) {
        try {
          window.parent.postMessage({ type: 'KRAEM_PLANT_CHANGED', plant: target }, '*');
        } catch (e) {}
      } else {
        var frame = document.getElementById('appWorkspaceFrame');
        if (frame && frame.contentWindow) {
          try {
            frame.contentWindow.postMessage({ type: 'KRAEM_PLANT_CHANGED', plant: target }, '*');
          } catch (e) {}
        }
      }

      this.updateUI();
      return true;
    },

    /**
     * Obtener planta por ID
     */
    getPlantById: function (id) {
      return this.getPlants().find(function (p) { return p.id === parseInt(id, 10); }) || null;
    },

    /**
     * Planta asignada al usuario (desde user_profiles o user_metadata)
     */
    getUserAssignedPlantId: function () {
      if (window.KraemAuth) {
        if (window.KraemAuth.profile && window.KraemAuth.profile.plant_id) {
          return parseInt(window.KraemAuth.profile.plant_id, 10);
        }
        if (window.KraemAuth.user && window.KraemAuth.user.user_metadata && window.KraemAuth.user.user_metadata.plant_id) {
          return parseInt(window.KraemAuth.user.user_metadata.plant_id, 10);
        }
      }
      return null;
    },

    /**
     * Filtrar Áreas Generales según la Planta Activa (usando planta_id real de Supabase)
     */
    filterAreasGenerales: function (areasList) {
      if (!Array.isArray(areasList)) return [];
      var activePlant = this.getActivePlant();

      return areasList.filter(function (area) {
        var pid = (area.planta_id !== undefined && area.planta_id !== null) ? parseInt(area.planta_id, 10) : 1;
        return pid === activePlant.id;
      });
    },

    /**
     * Re-generar dinámicamente las opciones de un select con las plantas actuales
     */
    populateSelect: function (sel, includeInactive) {
      if (!sel) return;
      var plants = this.getPlants();
      var active = this.getActivePlant();
      var previousVal = sel.value || String(active.id);

      sel.innerHTML = '';
      plants.forEach(function (p) {
        if (!includeInactive && p.active === false) return;
        var opt = document.createElement('option');
        opt.value = String(p.id);
        var label = p.nombre;
        if (sel.id === 'selActivePlant' || sel.id === 'selFilterPlanta' || sel.classList.contains('plant-select-compact')) {
          if (label.length > 18) label = label.substring(0, 16) + '…';
        } else {
          label = p.nombre + (p.code ? ' (' + p.code + ')' : '');
        }
        opt.textContent = label;
        opt.title = p.nombre + (p.code ? ' (' + p.code + ')' : '');
        if (String(p.id) === String(previousVal)) {
          opt.selected = true;
        }
        sel.appendChild(opt);
      });

      if (!sel.value && sel.options.length > 0) {
        sel.value = String(active.id);
      }
    },

    /**
     * Actualizar elementos visuales del selector de planta en la página
     */
    updateUI: function () {
      var self = this;
      var active = this.getActivePlant();

      document.querySelectorAll('.active-plant-name, #sidebarPlantName, #topbarPlantTxt, #kpiPlantaActivaTxt').forEach(function (el) {
        el.textContent = active.nombre;
      });

      document.querySelectorAll('select.plant-select, #selActivePlant, #selFilterPlanta, #filterPlantSelect').forEach(function (sel) {
        self.populateSelect(sel);
        sel.value = String(active.id);
      });
    },

    /**
     * Inicializar automáticamente y sincronizar con Supabase
     */
    init: function () {
      var self = this;
      document.addEventListener('DOMContentLoaded', function () {
        self.updateUI();
        self.loadFromSupabase();

        window.addEventListener('message', function (e) {
          if (!e.data || !e.data.type) return;

          if (e.data.type === 'KRAEM_PLANT_CHANGED' && e.data.plant) {
            localStorage.setItem(self.STORAGE_ACTIVE_ID, String(e.data.plant.id));
            self.updateUI();
            document.dispatchEvent(new CustomEvent('kraem:plantchange', { detail: e.data.plant }));
          } else if (e.data.type === 'KRAEM_PLANTS_UPDATED') {
            if (Array.isArray(e.data.plants) && e.data.plants.length > 0) {
              _plantsCache = e.data.plants;
              _loadedFromDb = true;
            }
            self.updateUI();
            document.dispatchEvent(new CustomEvent('kraem:plantsupdated', { detail: _plantsCache }));
          }
        });
      });

      document.addEventListener('kraem:authready', function () {
        self.loadFromSupabase();
      });
    }
  };

  KraemPlant.init();
  window.KraemPlant = KraemPlant;

})(window);
