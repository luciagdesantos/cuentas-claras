-- =====================================================================
--  Cuentas claras · Esquema de base de datos para Supabase
--  Ejecútalo entero en: Supabase > SQL Editor > New query > Run
--  Se puede volver a ejecutar sin perder datos (usa "if not exists").
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- 1. Tablas
-- ---------------------------------------------------------------------

-- Personas: usuarios con cuenta (auth_id) y miembros añadidos sin cuenta.
create table if not exists public.people (
  id         uuid primary key default gen_random_uuid(),
  auth_id    uuid unique references auth.users(id) on delete set null,
  name       text not null check (char_length(name) between 1 and 40),
  surname    text check (char_length(surname) <= 60),
  phone      text unique check (phone ~ '^\+[0-9]{7,15}$'),
  username   text unique check (username ~ '^[a-z0-9.]{2,40}$'),
  created_by uuid references public.people(id) on delete set null,
  created_at timestamptz not null default now()
);

-- Datos privados de cada usuario: solo los ve su dueño.
create table if not exists public.person_private (
  person_id  uuid primary key references public.people(id) on delete cascade,
  email      text,
  name_mode  text not null default 'contact' check (name_mode in ('contact','real'))
);

-- (añadido) categorías propias de cada usuario
alter table public.person_private add column if not exists categories jsonb not null default '[]'::jsonb;

create table if not exists public.groups (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (char_length(name) between 1 and 60),
  created_by uuid references public.people(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.group_members (
  group_id   uuid not null references public.groups(id) on delete cascade,
  person_id  uuid not null references public.people(id) on delete cascade,
  added_at   timestamptz not null default now(),
  primary key (group_id, person_id)
);

create table if not exists public.concepts (
  id         uuid primary key default gen_random_uuid(),
  group_id   uuid not null references public.groups(id) on delete cascade,
  name       text not null check (char_length(name) between 1 and 60)
);

create table if not exists public.expenses (
  id         uuid primary key default gen_random_uuid(),
  group_id   uuid not null references public.groups(id) on delete cascade,
  concept_id uuid references public.concepts(id) on delete set null,
  kind       text not null default 'gasto' check (kind in ('gasto','pago')),
  descr      text not null default '' check (char_length(descr) <= 120),
  amount     numeric(12,2) not null check (amount > 0),
  payer      uuid not null references public.people(id),
  to_person  uuid references public.people(id),
  date       date not null default current_date,
  mode       text not null default 'equal' check (mode in ('equal','pct','amount')),
  shares     jsonb not null default '{}'::jsonb,   -- { person_id: valor }
  hidden     uuid[] not null default '{}',          -- personas que NO lo ven
  cat        text not null default 'otros',
  src        text,
  created_by uuid references public.people(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.personal (
  id         uuid primary key default gen_random_uuid(),
  owner      uuid not null references public.people(id) on delete cascade,
  kind       text not null default 'exp' check (kind in ('exp','inc')),
  descr      text not null default '' check (char_length(descr) <= 120),
  amount     numeric(12,2) not null check (amount > 0),
  date       date not null default current_date,
  cat        text not null default 'otros',
  src        text,
  created_at timestamptz not null default now()
);

create table if not exists public.budgets (
  id         uuid primary key default gen_random_uuid(),
  owner      uuid not null references public.people(id) on delete cascade,
  name       text not null check (char_length(name) between 1 and 60),
  type       text not null check (type in ('month','year','custom')),
  from_date  date,
  to_date    date,
  cats       text[] not null default '{}',
  total      numeric(12,2) not null default 0,
  lim        jsonb not null default '{}'::jsonb
);

-- Cómo llama cada usuario a los demás (nombre de su contacto).
create table if not exists public.aliases (
  owner      uuid not null references public.people(id) on delete cascade,
  target     uuid not null references public.people(id) on delete cascade,
  alias      text not null check (char_length(alias) between 1 and 60),
  primary key (owner, target)
);

-- Enlaces de invitación a un grupo.
create table if not exists public.invites (
  token      text primary key default encode(gen_random_bytes(18), 'hex'),
  group_id   uuid not null references public.groups(id) on delete cascade,
  created_by uuid references public.people(id) on delete set null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '30 days',
  revoked    boolean not null default false
);

-- (añadido) marca de "categoría cambiada a mano" para no reclasificar esos gastos
alter table public.expenses add column if not exists cat_manual boolean not null default false;
alter table public.personal add column if not exists cat_manual boolean not null default false;

create index if not exists expenses_group_idx on public.expenses(group_id);
create index if not exists personal_owner_idx on public.personal(owner);
create index if not exists members_person_idx on public.group_members(person_id);

-- ---------------------------------------------------------------------
-- 2. Funciones de apoyo (security definer: se saltan RLS de forma controlada)
-- ---------------------------------------------------------------------

-- Persona del usuario que hace la petición.
create or replace function public.me() returns uuid
language sql stable security definer set search_path = public as $$
  select id from people where auth_id = auth.uid()
$$;

create or replace function public.is_member(g uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from group_members where group_id = g and person_id = public.me())
$$;

-- ¿Comparto algún grupo con esta persona?
create or replace function public.shares_group(p uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from group_members a join group_members b on a.group_id = b.group_id
    where a.person_id = public.me() and b.person_id = p)
$$;

create or replace function public.group_has_expenses(g uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from expenses where group_id = g)
$$;

-- ¿Aparece esta persona en algún gasto del grupo (incluidos los ocultos)?
create or replace function public.person_used_in_group(g uuid, p uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from expenses
    where group_id = g and (payer = p or to_person = p or shares ? p::text))
$$;

-- ---------------------------------------------------------------------
-- 3. Reglas de acceso (Row Level Security)
-- ---------------------------------------------------------------------
alter table public.people         enable row level security;
alter table public.person_private enable row level security;
alter table public.groups         enable row level security;
alter table public.group_members  enable row level security;
alter table public.concepts       enable row level security;
alter table public.expenses       enable row level security;
alter table public.personal       enable row level security;
alter table public.budgets        enable row level security;
alter table public.aliases        enable row level security;
alter table public.invites        enable row level security;

-- Personas: me veo a mí y a quien comparte grupo conmigo.
drop policy if exists people_select on public.people;
create policy people_select on public.people for select to authenticated
  using (id = public.me() or public.shares_group(id));
-- Puedo editar mis datos, y los de miembros sin cuenta de mis grupos.
drop policy if exists people_update on public.people;
create policy people_update on public.people for update to authenticated
  using (id = public.me() or (auth_id is null and public.shares_group(id)))
  with check (auth_id is null or auth_id = auth.uid());
-- (Las altas de personas se hacen solo con las funciones add_member y el registro.)

drop policy if exists private_all on public.person_private;
create policy private_all on public.person_private for all to authenticated
  using (person_id = public.me()) with check (person_id = public.me());

-- Grupos: solo los míos.
drop policy if exists groups_select on public.groups;
create policy groups_select on public.groups for select to authenticated
  using (public.is_member(id));
drop policy if exists groups_insert on public.groups;
create policy groups_insert on public.groups for insert to authenticated
  with check (created_by = public.me());
drop policy if exists groups_update on public.groups;
create policy groups_update on public.groups for update to authenticated
  using (public.is_member(id)) with check (public.is_member(id));
drop policy if exists groups_delete on public.groups;
create policy groups_delete on public.groups for delete to authenticated
  using (public.is_member(id) and not public.group_has_expenses(id));

-- Miembros: veo los de mis grupos; puedo quitar a quien no tenga gastos.
drop policy if exists members_select on public.group_members;
create policy members_select on public.group_members for select to authenticated
  using (public.is_member(group_id));
drop policy if exists members_delete on public.group_members;
create policy members_delete on public.group_members for delete to authenticated
  using (public.is_member(group_id) and not public.person_used_in_group(group_id, person_id));

-- Conceptos: los de mis grupos.
drop policy if exists concepts_all on public.concepts;
create policy concepts_all on public.concepts for all to authenticated
  using (public.is_member(group_id)) with check (public.is_member(group_id));

-- Gastos: los de mis grupos, MENOS los que me ocultan (el servidor no los envía).
drop policy if exists expenses_select on public.expenses;
create policy expenses_select on public.expenses for select to authenticated
  using (public.is_member(group_id) and not (public.me() = any(hidden)));
drop policy if exists expenses_insert on public.expenses;
create policy expenses_insert on public.expenses for insert to authenticated
  with check (public.is_member(group_id) and not (public.me() = any(hidden)));
drop policy if exists expenses_update on public.expenses;
create policy expenses_update on public.expenses for update to authenticated
  using (public.is_member(group_id) and not (public.me() = any(hidden)))
  with check (public.is_member(group_id) and not (public.me() = any(hidden)));
drop policy if exists expenses_delete on public.expenses;
create policy expenses_delete on public.expenses for delete to authenticated
  using (public.is_member(group_id) and not (public.me() = any(hidden)));

-- Lo personal: solo su dueño.
drop policy if exists personal_all on public.personal;
create policy personal_all on public.personal for all to authenticated
  using (owner = public.me()) with check (owner = public.me());
drop policy if exists budgets_all on public.budgets;
create policy budgets_all on public.budgets for all to authenticated
  using (owner = public.me()) with check (owner = public.me());
drop policy if exists aliases_all on public.aliases;
create policy aliases_all on public.aliases for all to authenticated
  using (owner = public.me()) with check (owner = public.me() and public.shares_group(target));

-- Invitaciones: las gestionan los miembros del grupo.
drop policy if exists invites_select on public.invites;
create policy invites_select on public.invites for select to authenticated
  using (public.is_member(group_id));
drop policy if exists invites_insert on public.invites;
create policy invites_insert on public.invites for insert to authenticated
  with check (public.is_member(group_id) and created_by = public.me());
drop policy if exists invites_update on public.invites;
create policy invites_update on public.invites for update to authenticated
  using (public.is_member(group_id)) with check (public.is_member(group_id));

-- Permisos de las tablas (las reglas de arriba deciden QUÉ filas ve cada uno).
grant usage on schema public to authenticated, anon;
grant select, insert, update, delete on all tables in schema public to authenticated;
-- Nadie anónimo ve nada.
revoke all on all tables in schema public from anon;

-- ---------------------------------------------------------------------
-- 4. Disparadores
-- ---------------------------------------------------------------------

-- Al crear un grupo, quien lo crea queda como miembro.
create or replace function public.on_group_created() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into group_members(group_id, person_id) values (new.id, new.created_by)
  on conflict do nothing;
  return new;
end $$;
drop trigger if exists group_created on public.groups;
create trigger group_created after insert on public.groups
  for each row execute function public.on_group_created();

-- Al registrarse: crea su persona o enlaza la que ya existía con su móvil.
create or replace function public.on_auth_user_created() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  ph   text := nullif(meta->>'phone','');
  nm   text := coalesce(nullif(trim(meta->>'name'),''), split_part(new.email,'@',1));
  sn   text := nullif(trim(meta->>'surname'),'');
  base text; un text; i int := 1; pid uuid;
begin
  base := regexp_replace(lower(translate(nm || coalesce('.' || split_part(sn,' ',1),''),
          'áéíóúüñÁÉÍÓÚÜÑàèìòùç','aeiouunaeiouunaeiouc')), '[^a-z0-9.]', '', 'g');
  if char_length(base) < 2 then base := 'usuario'; end if;
  un := base;
  while exists (select 1 from people where username = un) loop
    i := i + 1; un := base || i;
  end loop;

  select id into pid from people where ph is not null and phone = ph;
  if pid is not null then
    if exists (select 1 from people where id = pid and auth_id is not null) then
      raise exception 'phone_taken';
    end if;
    update people set auth_id = new.id, name = nm, surname = sn, username = un where id = pid;
  else
    insert into people(auth_id, name, surname, phone, username)
    values (new.id, nm, sn, ph, un) returning id into pid;
  end if;
  insert into person_private(person_id, email) values (pid, new.email)
  on conflict (person_id) do update set email = excluded.email;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.on_auth_user_created();

-- Si el usuario cambia su correo en Auth, lo copiamos a sus datos privados.
create or replace function public.on_auth_user_updated() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update person_private set email = new.email
  where person_id = (select id from people where auth_id = new.id);
  return new;
end $$;
drop trigger if exists on_auth_user_updated on auth.users;
create trigger on_auth_user_updated after update of email on auth.users
  for each row execute function public.on_auth_user_updated();

-- ---------------------------------------------------------------------
-- 5. Funciones que llama la página (RPC)
-- ---------------------------------------------------------------------

-- Entrar con usuario o móvil: devuelve el correo para iniciar sesión.
create or replace function public.login_email(identifier text) returns text
language sql stable security definer set search_path = public as $$
  select pp.email from people p join person_private pp on pp.person_id = p.id
  where p.auth_id is not null
    and (p.username = lower(trim(identifier)) or p.phone = identifier)
  limit 1
$$;
grant execute on function public.login_email(text) to anon, authenticated;

-- Añadir a alguien a un grupo. Si su móvil ya existe, se enlaza esa persona.
create or replace function public.add_member(g uuid, p_name text, p_phone text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare pid uuid;
begin
  if not public.is_member(g) then raise exception 'not_member'; end if;
  if p_phone is not null and p_phone <> '' then
    select id into pid from people where phone = p_phone;
  end if;
  if pid is null then
    if coalesce(trim(p_name),'') = '' then raise exception 'name_required'; end if;
    insert into people(name, phone, created_by)
    values (trim(p_name), nullif(p_phone,''), public.me()) returning id into pid;
  end if;
  insert into group_members(group_id, person_id) values (g, pid) on conflict do nothing;
  return pid;
end $$;

-- Crear un enlace de invitación (devuelve el código).
create or replace function public.create_invite(g uuid) returns text
language plpgsql security definer set search_path = public as $$
declare t text;
begin
  if not public.is_member(g) then raise exception 'not_member'; end if;
  insert into invites(group_id, created_by) values (g, public.me()) returning token into t;
  return t;
end $$;

-- Unirse con un enlace. Devuelve el grupo y los miembros sin cuenta (para "¿eres tú?").
create or replace function public.join_group(t text)
returns table(group_id uuid, group_name text, placeholder_id uuid, placeholder_name text)
language plpgsql security definer set search_path = public as $$
declare g uuid; myid uuid := public.me();
begin
  if myid is null then raise exception 'not_logged'; end if;
  select i.group_id into g from invites i
  where i.token = t and not i.revoked and i.expires_at > now();
  if g is null then raise exception 'invalid_invite'; end if;
  insert into group_members(group_id, person_id) values (g, myid) on conflict do nothing;
  return query
    select gr.id, gr.name, p.id, p.name from groups gr
    left join group_members m on m.group_id = gr.id
    left join people p on p.id = m.person_id and p.auth_id is null
    where gr.id = g and (p.id is not null or m.person_id = myid);
end $$;

-- "Soy yo": une un miembro sin cuenta de mi grupo con mi usuario.
create or replace function public.claim_person(placeholder uuid) returns void
language plpgsql security definer set search_path = public as $$
declare myid uuid := public.me();
begin
  if not exists (select 1 from people where id = placeholder and auth_id is null) then
    raise exception 'not_claimable'; end if;
  if not public.shares_group(placeholder) then raise exception 'not_in_my_groups'; end if;

  insert into group_members(group_id, person_id)
    select group_id, myid from group_members where person_id = placeholder
  on conflict do nothing;
  delete from group_members where person_id = placeholder;
  update expenses set payer = myid where payer = placeholder;
  update expenses set to_person = myid where to_person = placeholder;
  update expenses set shares = (shares - placeholder::text)
      || jsonb_build_object(myid::text, shares->placeholder::text)
    where shares ? placeholder::text;
  update expenses set hidden = array_replace(hidden, placeholder, myid)
    where placeholder = any(hidden);
  update aliases set target = myid where target = placeholder
    and not exists (select 1 from aliases a2 where a2.owner = aliases.owner and a2.target = myid);
  delete from aliases where target = placeholder;
  delete from people where id = placeholder;
end $$;

-- Borrar mi cuenta. Si aparezco en gastos de grupo, quedo como "miembro sin cuenta"
-- (sin móvil ni correo) para no romper las cuentas de los demás.
create or replace function public.delete_me() returns void
language plpgsql security definer set search_path = public, auth as $$
declare myid uuid := public.me(); uid uuid := auth.uid();
begin
  if myid is null then raise exception 'not_logged'; end if;
  delete from personal where owner = myid;
  delete from budgets where owner = myid;
  delete from aliases where owner = myid or target = myid;
  delete from person_private where person_id = myid;
  if exists (select 1 from expenses where payer = myid or to_person = myid or shares ? myid::text) then
    update people set auth_id = null, phone = null, username = null, surname = null where id = myid;
  else
    delete from group_members where person_id = myid;
    delete from people where id = myid;
  end if;
  delete from auth.users where id = uid;
end $$;

revoke execute on function public.add_member(uuid,text,text)   from anon;
revoke execute on function public.create_invite(uuid)          from anon;
revoke execute on function public.join_group(text)             from anon;
revoke execute on function public.claim_person(uuid)           from anon;
revoke execute on function public.delete_me()                  from anon;
grant execute on function public.me(), public.is_member(uuid), public.shares_group(uuid),
  public.group_has_expenses(uuid), public.person_used_in_group(uuid,uuid),
  public.add_member(uuid,text,text), public.create_invite(uuid), public.join_group(text),
  public.claim_person(uuid), public.delete_me() to authenticated;

-- ---------------------------------------------------------------------
-- 6. Tiempo real: avisar a la página cuando otro miembro cambia algo
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['groups','group_members','concepts','expenses','people','personal'] loop
      if not exists (select 1 from pg_publication_tables
                     where pubname = 'supabase_realtime' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 7. Apple Pay / Wallet: un atajo del iPhone apunta cada pago
-- ---------------------------------------------------------------------
alter table public.person_private add column if not exists wallet_token_hash text;

-- Genera (o renueva) tu código personal para el atajo. Devuelve el código una sola vez.
create or replace function public.set_wallet_token() returns text
language plpgsql security definer set search_path = public, extensions as $$
declare t text := encode(gen_random_bytes(24), 'hex'); myid uuid := public.me();
begin
  if myid is null then raise exception 'not_logged'; end if;
  insert into person_private(person_id) values (myid) on conflict (person_id) do nothing;
  update person_private set wallet_token_hash = encode(digest(t, 'sha256'), 'hex') where person_id = myid;
  return t;
end $$;

create or replace function public.revoke_wallet_token() returns void
language sql security definer set search_path = public as $$
  update person_private set wallet_token_hash = null where person_id = public.me()
$$;

-- La llama el atajo del iPhone (sin iniciar sesión, solo con tu código).
create or replace function public.add_wallet_tx(token text, amount text, merchant text default null, card text default null)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare pid uuid; a numeric; s text; d text;
begin
  if token is null or char_length(token) < 32 then raise exception 'bad_token'; end if;
  select person_id into pid from person_private where wallet_token_hash = encode(digest(token, 'sha256'), 'hex');
  if pid is null then raise exception 'bad_token'; end if;
  -- "12,50 €", "-12.50", "1.234,56 EUR" -> 12.50 / 1234.56
  s := regexp_replace(coalesce(amount,''), '[^0-9,.-]', '', 'g');
  if s ~ ',\d{1,2}$' then s := replace(replace(s, '.', ''), ',', '.'); else s := replace(s, ',', ''); end if;
  a := abs(nullif(s,'')::numeric);
  if a is null or a <= 0 or a > 100000 then raise exception 'bad_amount'; end if;
  d := left(coalesce(nullif(trim(merchant),''), 'Pago con Apple Pay'), 120);
  insert into personal(owner, kind, descr, amount, date, cat, src)
  values (pid, 'exp', d, round(a,2), (now() at time zone 'Europe/Madrid')::date, 'otros', 'applepay');
  return 'ok';
end $$;
revoke execute on function public.set_wallet_token() from anon;
revoke execute on function public.revoke_wallet_token() from anon;
grant execute on function public.set_wallet_token(), public.revoke_wallet_token() to authenticated;
grant execute on function public.add_wallet_tx(text,text,text,text) to anon, authenticated;
