create schema if not exists private;
create schema if not exists api;
revoke all on schema private from public, anon, authenticated;
revoke all on schema api from public, anon;
grant usage on schema api to authenticated;
alter default privileges in schema private revoke execute on functions from public;
alter default privileges in schema api revoke execute on functions from public;

create table private.accounts (
  id uuid primary key references auth.users(id),
  display_name text check (length(display_name) between 1 and 80),
  busy_revision bigint not null default 0
);
create table private.account_profiles (
  account_id uuid primary key references private.accounts(id),
  email_address text check (length(email_address) between 1 and 320)
);
alter table private.accounts enable row level security;
alter table private.account_profiles enable row level security;
revoke all on all tables in schema private from public, anon, authenticated;

create function private.actor() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare actor uuid := auth.uid();
begin
  if actor is null or not exists (select 1 from auth.users where id = actor and not is_anonymous) then
    raise exception using errcode = '42501', message = 'authentication_required';
  end if;
  return actor;
end;
$$;

create function private.check_keys(value jsonb, allowed text[]) returns void
language plpgsql immutable set search_path = '' as $$
begin
  if jsonb_typeof(value) is distinct from 'object' or exists (
    select 1 from jsonb_object_keys(value) k where not k = any(allowed)
  ) then raise exception using errcode = '22023', message = 'invalid_fields'; end if;
end;
$$;

create function private.clean_text(value jsonb, max_length integer, optional boolean default false)
returns text language plpgsql immutable set search_path = '' as $$
declare result text;
begin
  if optional and (value is null or value = 'null'::jsonb) then return null; end if;
  if jsonb_typeof(value) is distinct from 'string' then
    raise exception using errcode = '22023', message = 'invalid_text';
  end if;
  result := regexp_replace(value #>> '{}', '^[[:space:]]+|[[:space:]]+$', '', 'g');
  if length(result) not between 1 and max_length then
    raise exception using errcode = '22023', message = 'invalid_text';
  end if;
  return result;
end;
$$;

create function private.account_result(actor uuid) returns jsonb
language sql stable set search_path = '' as $$
  select case when a.display_name is null then
    jsonb_build_object('contract_version', 1, 'state', 'requires_display_name', 'account_id', a.id)
  else jsonb_build_object('contract_version', 1, 'state', 'ready', 'profile',
    jsonb_build_object('member', jsonb_build_object('account_id', a.id, 'display_name', a.display_name),
      'email_address', p.email_address)) end
  from private.accounts a join private.account_profiles p on p.account_id = a.id where a.id = actor;
$$;

create function api.reconcile_authenticated_account(p_input jsonb default '{}') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := private.actor(); initial_name text; initial_email text;
begin
  perform private.check_keys(p_input, array['initial_display_name', 'initial_email_address']);
  begin
    initial_name := private.clean_text(p_input->'initial_display_name', 80, true);
  exception when sqlstate '22023' then raise exception using errcode='MV001', message='invalid_display_name'; end;
  begin
    initial_email := private.clean_text(p_input->'initial_email_address', 320, true);
  exception when sqlstate '22023' then raise exception using errcode='MV002', message='invalid_email'; end;
  select coalesce(nullif(btrim(email), ''), initial_email) into initial_email from auth.users where id = actor;
  insert into private.accounts(id, display_name) values (actor, initial_name)
    on conflict (id) do update set display_name = coalesce(private.accounts.display_name, excluded.display_name);
  insert into private.account_profiles(account_id, email_address) values (actor, initial_email)
    on conflict (account_id) do update set email_address = coalesce(excluded.email_address, private.account_profiles.email_address);
  return private.account_result(actor);
end;
$$;

create function api.complete_display_name(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := private.actor(); requested_name text; existing_name text;
begin
  perform private.check_keys(p_input, array['display_name']);
  begin
    requested_name := private.clean_text(p_input->'display_name', 80);
  exception when sqlstate '22023' then raise exception using errcode='MV001', message='invalid_display_name'; end;
  select display_name into existing_name from private.accounts where id = actor for update;
  if not found then raise exception using errcode='MV005', message='reconcile_required'; end if;
  if existing_name is not null and existing_name <> requested_name then
    raise exception using errcode='MV003', message='name_conflict';
  end if;
  update private.accounts set display_name = requested_name where id = actor;
  return private.account_result(actor);
end;
$$;
revoke all on all functions in schema private from public, anon, authenticated;
revoke all on all functions in schema api from public, anon;
grant execute on function api.reconcile_authenticated_account(jsonb), api.complete_display_name(jsonb) to authenticated;
