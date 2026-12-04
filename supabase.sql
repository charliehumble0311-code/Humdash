-- HumDash online backend (Supabase). Run once in: Supabase dashboard > SQL Editor > New query > Run.
-- Also turn on: Authentication > Sign In / Providers > "Allow anonymous sign-ins".
-- Safe to run again.

-- ---------- players and devices ----------
-- Every device signs in anonymously and gets its own login id. A device is its own player until it is
-- linked to another player with that player's link key (which travels inside the in-game SAVE CODE).
create table if not exists public.devices (
  auth_uid   uuid primary key,
  player_id  uuid not null,
  linked_at  timestamptz not null default now()
);
create table if not exists public.link_keys (
  player_id   uuid primary key,
  key         text not null unique,
  created_at  timestamptz not null default now()
);
alter table public.devices enable row level security;
alter table public.link_keys enable row level security;
-- no policies and no grants on these two: they are only reached through the functions below
revoke all on public.devices, public.link_keys from anon, authenticated;

-- the player this device plays as
create or replace function public.my_player() returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce((select player_id from public.devices where auth_uid = auth.uid()), auth.uid())
$$;

create or replace function public.whoami() returns uuid
language sql stable security definer set search_path = public as $$ select public.my_player() $$;

-- the player's link key (made once, then always the same so old save codes keep working)
create or replace function public.link_key() returns text
language plpgsql volatile security definer set search_path = public as $$
declare p uuid := public.my_player(); k text;
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  select key into k from public.link_keys where player_id = p;
  if k is null then
    k := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
    insert into public.link_keys(player_id, key) values (p, k);
  end if;
  return k;
end $$;

-- link this device to the player who owns the key
create or replace function public.link_device(k text) returns uuid
language plpgsql volatile security definer set search_path = public as $$
declare p uuid;
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  select player_id into p from public.link_keys where key = k;
  if p is null then raise exception 'unknown link key' using errcode = 'P0002'; end if;
  insert into public.devices(auth_uid, player_id) values (auth.uid(), p)
    on conflict (auth_uid) do update set player_id = excluded.player_id, linked_at = now();
  return p;
end $$;

revoke all on function public.my_player(), public.whoami(), public.link_key(), public.link_device(text) from public;
grant execute on function public.my_player(), public.whoami(), public.link_key(), public.link_device(text) to authenticated;
-- the leaderboard read rule calls my_player(), so visitors who aren't signed in need it too (it just returns null for them)
grant execute on function public.my_player() to anon;

-- ---------- game data ----------
-- One row per document. A player can only ever write the three documents named after their own player id:
--   lb/<id>              their leaderboard scores (everyone can read these)
--   data/users/<id>/hd   their cloud save (only they can read it)
--   fb/<id>              their level reports + play stats (only they can read it; you read it in the dashboard)
create table if not exists public.docs (
  path        text primary key,
  owner       uuid not null default public.my_player(),
  data        jsonb not null,
  updated_at  timestamptz not null default now(),
  constraint docs_own_path check (path in ('lb/' || owner::text, 'fb/' || owner::text, 'data/users/' || owner::text || '/hd')),
  constraint docs_size check (pg_column_size(data) < 200000)
);

-- Leaderboard names: chosen once on first sign-in, permanent, unique (ignoring capitals).
create table if not exists public.profiles (
  id    uuid primary key default public.my_player(),
  name  text not null,
  constraint profiles_name_ok check (char_length(name) between 3 and 16 and name = btrim(name) and name ~ '^[[:alnum:] _.-]+$')
);
create unique index if not exists profiles_name_unique on public.profiles (lower(name));

alter table public.docs enable row level security;
alter table public.profiles enable row level security;

drop policy if exists "leaderboards are public, other docs are private" on public.docs;
create policy "leaderboards are public, other docs are private" on public.docs
  for select using (path like 'lb/%' or owner = public.my_player());
drop policy if exists "players add their own docs" on public.docs;
create policy "players add their own docs" on public.docs
  for insert to authenticated with check (owner = public.my_player());
drop policy if exists "players update their own docs" on public.docs;
create policy "players update their own docs" on public.docs
  for update to authenticated using (owner = public.my_player()) with check (owner = public.my_player());

drop policy if exists "names are public" on public.profiles;
create policy "names are public" on public.profiles for select using (true);
drop policy if exists "players add their own name" on public.profiles;
create policy "players add their own name" on public.profiles
  for insert to authenticated with check (id = public.my_player());
-- no update or delete policy on purpose: once chosen, a name can never be changed by the player.
-- To remove an offensive name, delete that row in the dashboard; the player is asked to pick a new one next visit.
drop policy if exists "players change their own name" on public.profiles;

-- keep updated_at fresh
create or replace function public.touch_doc() returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;
drop trigger if exists docs_touch on public.docs;
create trigger docs_touch before update on public.docs for each row execute function public.touch_doc();

grant select on public.docs, public.profiles to anon, authenticated;
grant insert, update on public.docs to authenticated;
grant insert on public.profiles to authenticated;
revoke update, delete on public.profiles from anon, authenticated;

-- Handy queries for you (run in the SQL editor):
--   latest level reports:  select owner, data->'r' as reports, updated_at from docs where path like 'fb/%' order by updated_at desc limit 50;
--   number of players:     select count(*) from profiles;
--   devices per player:    select player_id, count(*) from devices group by 1 order by 2 desc;

-- ---------- account deletion (required by Apple for apps that create accounts) ----------
-- Called from the game's SETTINGS > DELETE ACCOUNT. Removes the player's name, leaderboard entry, online save,
-- feedback doc, save-code link and every device login tied to that player. Progress stored on the device is untouched.
create or replace function public.delete_my_account() returns void
language plpgsql volatile security definer set search_path = public as $$
declare p uuid := public.my_player(); ids uuid[];
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  select coalesce(array_agg(auth_uid), '{}') into ids from public.devices where player_id = p;
  ids := ids || auth.uid() || p;
  delete from public.docs where owner = p;
  delete from public.profiles where id = p;
  delete from public.link_keys where player_id = p;
  delete from public.devices where player_id = p or auth_uid = any(ids);
  delete from auth.users where id = any(ids);
end $$;
revoke all on function public.delete_my_account() from public;
grant execute on function public.delete_my_account() to authenticated;

-- ===== Security update (Dec 2026): run this whole block once in the Supabase SQL Editor =====

-- 1+3. Leaderboard entries: max 40 KB, and anything malformed or impossible is dropped on save
create or replace function public.lb_clean() returns trigger language plpgsql as $$
declare k text; v jsonb; lv jsonb := '{}'; dy jsonb := '{}'; e jsonb;
begin
  if new.path not like 'lb/%' then return new; end if;
  if pg_column_size(new.data) > 40000 then raise exception 'leaderboard entry too big' using errcode = '23514'; end if;
  if jsonb_typeof(new.data->'lv') = 'object' then
    for k, v in select * from jsonb_each(new.data->'lv') loop
      if k ~ '^[0-9]{1,3}$' and k::int between 1 and 500
         and jsonb_typeof(v->'s') = 'number' and jsonb_typeof(v->'t') = 'number'
         and (v->>'s')::numeric between 0 and 200000 and (v->>'t')::numeric between 1 and 3600 then
        lv := lv || jsonb_build_object(k, jsonb_build_object('s', v->'s', 't', v->'t'));
      end if;
    end loop;
  end if;
  if jsonb_typeof(new.data->'days') = 'object' then
    for k, v in select * from jsonb_each(new.data->'days') loop
      if k ~ '^\d{4}-\d{2}-\d{2}$' and jsonb_typeof(v->'s') = 'number' and jsonb_typeof(v->'t') = 'number'
         and (v->>'s')::numeric between 0 and 200000 and (v->>'t')::numeric between 0 and 3600 then
        dy := dy || jsonb_build_object(k, jsonb_build_object('s', v->'s', 't', v->'t', 'w', coalesce(v->'w', '0'::jsonb)));
      end if;
    end loop;
  end if;
  e := new.data->'e';
  if not (jsonb_typeof(e) = 'object' and jsonb_typeof(e->'m') = 'number' and jsonb_typeof(e->'t') = 'number'
          and (e->>'m')::numeric between 0 and 100000 and (e->>'t')::numeric between 0 and 36000) then e := null; end if;
  new.data := jsonb_build_object('lv', lv, 'days', dy) || case when e is null then '{}'::jsonb else jsonb_build_object('e', e) end;
  return new;
end $$;
drop trigger if exists docs_lb_clean on public.docs;
create trigger docs_lb_clean before insert or update on public.docs for each row execute function public.lb_clean();

-- 2. Names: the bad-word check also runs on the server, and names reported by 3 players are hidden
alter table public.profiles add column if not exists hidden boolean not null default false;
create or replace function public.name_check() returns trigger language plpgsql as $$
declare f text := translate(regexp_replace(lower(new.name), '[^a-z0-9]', '', 'g'), '01345', 'oieas');
begin
  if f ~ '(fuck|shit|cunt|nigg|fag|bitch|dick|cock|pussy|whore|slut|rape|hitler|nazi|porn|sex)' or lower(new.name) ~ '^player\M' then
    raise exception 'Please pick a different name' using errcode = '23514';
  end if;
  new.hidden := false;
  return new;
end $$;
drop trigger if exists profiles_name_check on public.profiles;
create trigger profiles_name_check before insert on public.profiles for each row execute function public.name_check();

create table if not exists public.name_reports (
  target    uuid not null,
  reporter  uuid not null,
  at        timestamptz not null default now(),
  primary key (target, reporter)
);
alter table public.name_reports enable row level security;
revoke all on public.name_reports from anon, authenticated;
create or replace function public.report_name(target uuid) returns void
language plpgsql volatile security definer set search_path = public as $$
declare me uuid := public.my_player();
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  if target = me then return; end if;
  insert into public.name_reports(target, reporter) values (target, me) on conflict do nothing;
  if (select count(*) from public.name_reports r where r.target = report_name.target) >= 3 then
    update public.profiles set hidden = true where id = report_name.target;
  end if;
end $$;
revoke all on function public.report_name(uuid) from public;
grant execute on function public.report_name(uuid) to authenticated;
-- to see reports: select p.name, count(*) from name_reports r join profiles p on p.id = r.target group by p.name order by 2 desc;
-- to un-hide a name: update profiles set hidden = false where name = 'Their Name';

-- 4. New save code: the old code stops working; devices already linked stay linked
create or replace function public.new_link_key() returns text
language plpgsql volatile security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  delete from public.link_keys where player_id = public.my_player();
  return public.link_key();
end $$;
revoke all on function public.new_link_key() from public;
grant execute on function public.new_link_key() to authenticated;
-- account deletion also clears reports made about the player
create or replace function public.delete_my_account() returns void
language plpgsql volatile security definer set search_path = public as $$
declare p uuid := public.my_player(); ids uuid[];
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  select coalesce(array_agg(auth_uid), '{}') into ids from public.devices where player_id = p;
  ids := ids || auth.uid() || p;
  delete from public.docs where owner = p;
  delete from public.name_reports where target = p or reporter = p;
  delete from public.profiles where id = p;
  delete from public.link_keys where player_id = p;
  delete from public.devices where player_id = p or auth_uid = any(ids);
  delete from auth.users where id = any(ids);
end $$;
