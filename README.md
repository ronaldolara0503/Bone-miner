# Bone Miner — copia preparada para GitHub Pages

Copia independiente del proyecto Bone Miner (React + Vite + TypeScript +
Tailwind, backend en Supabase), preparada el 2026-12-21 para alojarse en
GitHub Pages. El proyecto original no se modificó.

## Qué cambió respecto al original (solo esto)

1. `vite.config.ts`: `base: './'` para que las rutas sean relativas y la web
   funcione desde la subdirección de GitHub Pages
   (`usuario.github.io/repositorio/`).
2. `src/components/ReferralsView.tsx`: el enlace de referidos incluye la ruta
   del proyecto (`origen + ruta + ?ref=CODIGO`).
3. `src/hooks/useAuth.ts`: la URL de recuperación de contraseña incluye la
   ruta del proyecto.
4. `.github/workflows/deploy.yml`: compila y publica en GitHub Pages solo
   cuando se ejecuta a mano desde la pestaña Actions. Subir el código a
   `main` no publica la web; el disparador automático se añadirá cuando se
   autorice publicar.

La conexión con Supabase, las migraciones, las funciones del juego y la
economía quedaron intactas. Esta copia no contiene `.env` ni ninguna clave
secreta; la única clave que usa la web es la publicable de Supabase, que
está diseñada para ser pública.

## Cómo publicarla (cuando se decida)

1. Crear un repositorio en GitHub (para GitHub Pages gratuito debe ser
   público) y subir el contenido de esta carpeta.
2. En el repositorio: **Settings → Pages → Source: GitHub Actions**.
3. En **Settings → Secrets and variables → Actions → Variables**, crear:
   - `VITE_SUPABASE_URL` = URL del proyecto de Supabase.
   - `VITE_SUPABASE_ANON_KEY` = clave publicable de Supabase.
4. Ejecutar el flujo a mano desde la pestaña **Actions** (subir código a
   `main` no publica nada). La web quedará en
   `https://usuario.github.io/repositorio/`.
5. En Supabase (**Authentication → URL Configuration**), poner esa dirección
   como **Site URL** y añadirla a **Redirect URLs**.

Orden de lanzamiento acordado: primero reanudar el proyecto de Supabase,
después aplicar la migración 019 y por último publicar.
