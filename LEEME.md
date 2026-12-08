# Cuentas claras · Puesta en marcha

Esta carpeta contiene todo lo necesario para tener Cuentas claras en internet, con tus datos guardados de forma segura:

| Archivo | Qué es |
|---|---|
| `index.html` | La app (la misma que usabas, ahora conectada a una base de datos) |
| `config.js` | Donde pegas la dirección y la clave pública de tu base de datos |
| `supabase/schema.sql` | La base de datos: tablas, reglas de acceso y funciones |
| `privacidad.html` | Borrador de política de privacidad (revísalo antes de publicar) |

Tiempo aproximado: 30–45 minutos. No hace falta instalar nada en el Mac.

---

## 1. Crear la base de datos en Supabase

1. Entra en <https://supabase.com> y pulsa **Start your project**. Puedes registrarte con tu cuenta de **GitHub**.
2. Pulsa **New project** y rellena:
   - **Name:** `cuentas-claras`
   - **Database password:** pulsa *Generate a password* y guárdala en un sitio seguro (gestor de contraseñas). No la vas a necesitar en la app.
   - **Region:** elige una de la UE, por ejemplo **Central EU (Frankfurt)** o **West EU (Ireland)**. Así los datos se quedan en Europa (RGPD).
   - **Plan:** Free para empezar.
3. Espera un par de minutos a que se cree el proyecto.

## 2. Crear las tablas y las reglas de acceso

1. En el menú de la izquierda, abre **SQL Editor** → **New query**.
2. Abre el archivo `supabase/schema.sql` con TextEdit (o VS Code), copia **todo** el contenido y pégalo en el editor.
3. Pulsa **Run**. Debe terminar con *Success. No rows returned*.

Se puede volver a ejecutar más adelante sin perder datos (por ejemplo, si te paso una versión nueva).

## 3. Configurar el inicio de sesión

En **Authentication**:

1. **Sign In / Providers → Email:** déjalo activado, con **Confirm email** activado (cada persona confirma su correo antes de entrar).
2. En las opciones de contraseña, pon **longitud mínima 8** (la app ya lo pide).
3. **URL Configuration:** lo completarás en el paso 6, cuando tengas la dirección de la web.

## 4. Conectar la app con la base de datos

1. En Supabase, pulsa el botón **Connect** de arriba (o ve a **Project Settings → API Keys**).
2. Copia la **Project URL** (algo como `https://abcdefghijk.supabase.co`).
3. Copia la **Publishable key** (empieza por `sb_publishable_...`). En proyectos antiguos puede aparecer como clave **anon** (empieza por `eyJ...`); vale igual.
4. Abre `config.js` y sustituye `TU_URL_DE_SUPABASE` y `TU_CLAVE_PUBLICA` por esos dos valores, dejando las comillas. Guarda.

> La clave publishable es pública: está pensada para ir dentro de la página. La seguridad la ponen las reglas del paso 2.
> **Nunca** pongas en la página la clave **secret** (`sb_secret_...`) ni la **service_role**: esas dan acceso total.

## 5. Publicarla gratis con GitHub Pages

1. En <https://github.com>, pulsa **New repository**:
   - **Name:** `cuentas-claras`
   - **Public** (GitHub Pages gratis necesita repositorio público; el código no contiene ningún secreto).
2. En el repositorio nuevo, pulsa **Add file → Upload files** y arrastra el contenido de esta carpeta (`index.html`, `config.js`, `privacidad.html`, `LEEME.md` y la carpeta `supabase`). Pulsa **Commit changes**.
3. Ve a **Settings → Pages**. En **Source** elige *Deploy from a branch*, rama **main** y carpeta **/(root)**. Pulsa **Save**.
4. En un minuto aparecerá la dirección, por ejemplo `https://TU-USUARIO.github.io/cuentas-claras/`.

## 6. Decirle a Supabase cuál es tu web

En Supabase → **Authentication → URL Configuration**:

- **Site URL:** `https://TU-USUARIO.github.io/cuentas-claras/`
- **Redirect URLs:** añade la misma dirección.

Así los correos de confirmación llevan a tu app.

## 7. Probar

1. Abre tu dirección y pulsa **Crear usuario**. Confirma el correo que te llega y entra.
2. Crea un grupo, añade a alguien y apunta un gasto.
3. En el grupo, pulsa **Crear enlace de invitación** y ábrelo desde otro navegador (o en modo incógnito) para comprobar que otra persona puede unirse.
4. Para comprobar las reglas: marca un gasto como «Ocultar a» esa persona y entra con su cuenta. No debe verlo.

---

## Quién puede ver qué

Las reglas están en la base de datos (no en la página), así que no se pueden saltar desde el navegador:

| Dato | Quién lo ve |
|---|---|
| Tus gastos personales, ingresos, presupuestos y cómo llamas a los demás | Solo tú |
| Tu correo | Solo tú |
| Gastos, conceptos y saldos de un grupo | Los miembros de ese grupo, **excepto** los gastos que les ocultan (el servidor ni se los envía) |
| Tu nombre, apellidos, usuario y móvil | Tú y quienes comparten algún grupo contigo (el móvil hace falta para el Bizum) |
| Grupos a los que no perteneces | Nadie de fuera |
| Visitantes sin cuenta | Nada |

**Tú como administradora** puedes ver la base de datos desde el panel de Supabase. Protégelo (ver abajo) y entra solo para resolver problemas.

## Lista de seguridad

- [ ] Activa la **verificación en dos pasos** en Supabase (Account → Security) y en GitHub.
- [ ] Nunca compartas la contraseña de la base de datos ni la clave `service_role`.
- [ ] **Correos:** el servicio de correo incluido en Supabase envía pocos correos por hora. Para uso real, configura uno propio en *Authentication → Emails → SMTP* (por ejemplo Brevo o Resend, que tienen plan gratuito).
- [ ] **Copias de seguridad:** en el plan gratuito son limitadas. Si la usáis de verdad varias personas, valora el plan Pro, que incluye copias diarias.
- [ ] En el plan gratuito, Supabase **pausa** el proyecto si nadie lo usa durante una semana; se reactiva desde el panel.
- [ ] Revisa y completa `privacidad.html` (tus datos de contacto como responsable) antes de invitar a otras personas.
- [ ] Opcional: traduce los correos de confirmación al español en *Authentication → Emails → Templates*.

## Límites conocidos

- **Entrar con usuario o móvil:** para permitirlo, la app pregunta a la base de datos el correo asociado a ese usuario o móvil. Alguien que conozca tu usuario o móvil podría averiguar tu correo (no tu contraseña). Si prefieres evitarlo, se puede dejar solo el acceso por correo.
- **«Soy yo» al unirse con un enlace:** quien entra con un enlace de invitación puede declarar que es un miembro sin cuenta del grupo. Compartid los enlaces solo con quien corresponda y anuladlos cuando ya no hagan falta.
- **Contactos del móvil:** Chrome en Android permite elegir contactos desde la web. En iPhone no es posible desde una web; se puede importar un archivo `.vcf`.
- **Dictado por voz:** funciona en Chrome y Safari.
- **Datos de la versión anterior:** lo que tenías en la página de Claude era de prueba y no se migra solo; crea de nuevo tus grupos.

## Si algo falla

- **«Falta conectar la base de datos»:** revisa `config.js` (sin espacios ni comillas de más).
- **No llega el correo de confirmación:** mira en spam y revisa el paso 6; para uso real configura un SMTP propio.
- **«No se ha podido guardar el último cambio»:** suele ser falta de conexión o un móvil repetido. La app vuelve a cargar los datos del servidor.
- **Cambios de otra persona:** aparecen solos en unos segundos (si estás escribiendo, espera a que termines).
