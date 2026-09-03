create schema if not exists private;
create schema if not exists api;

revoke all on schema private from public, anon, authenticated;
revoke all on schema api from public, anon, authenticated;
grant usage on schema api to anon, authenticated, service_role;
grant usage on schema private to authenticated;

create table private.s4_groups (
  id uuid primary key,
  name text not null check (btrim(name) <> '')
);

create table private.s4_memberships (
  group_id uuid not null references private.s4_groups(id) on delete cascade,
  account_id uuid not null references auth.users(id) on delete cascade,
  primary key (group_id, account_id)
);

create table private.s4_reservation_attempt_effects (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references private.s4_groups(id) on delete cascade,
  actor_id uuid not null references auth.users(id) on delete cascade,
  operation_key uuid not null,
  attempted_at timestamptz not null
);

create table private.s4_reservations (
  group_id uuid primary key references private.s4_groups(id) on delete cascade,
  actor_id uuid not null references auth.users(id) on delete cascade,
  operation_key uuid not null unique,
  reserved_at timestamptz not null,
  expires_at timestamptz not null check (expires_at > reserved_at)
);

create table private.s4_test_clock (
  singleton boolean primary key default true check (singleton),
  fixed_now timestamptz not null
);

insert into private.s4_test_clock (singleton, fixed_now)
values (true, '2026-08-27T00:00:00Z');

alter table private.s4_groups enable row level security;
alter table private.s4_memberships enable row level security;
alter table private.s4_reservation_attempt_effects enable row level security;
alter table private.s4_reservations enable row level security;
alter table private.s4_test_clock enable row level security;

create policy s4_memberships_select_self
on private.s4_memberships
for select
to authenticated
using (account_id = (select auth.uid()));

create policy s4_groups_select_member
on private.s4_groups
for select
to authenticated
using (
  exists (
    select 1
    from private.s4_memberships as membership
    where membership.group_id = s4_groups.id
      and membership.account_id = (select auth.uid())
  )
);

create policy s4_reservations_select_member
on private.s4_reservations
for select
to authenticated
using (
  exists (
    select 1
    from private.s4_memberships as membership
    where membership.group_id = s4_reservations.group_id
      and membership.account_id = (select auth.uid())
  )
);

create policy s4_effects_select_member
on private.s4_reservation_attempt_effects
for select
to authenticated
using (
  exists (
    select 1
    from private.s4_memberships as membership
    where membership.group_id = s4_reservation_attempt_effects.group_id
      and membership.account_id = (select auth.uid())
  )
);

revoke all on all tables in schema private from public, anon, authenticated;
grant select on private.s4_groups to authenticated;
grant select on private.s4_memberships to authenticated;
grant select on private.s4_reservation_attempt_effects to authenticated;
grant select on private.s4_reservations to authenticated;

create or replace function private.s4_effective_now()
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
  select fixed_now
  from private.s4_test_clock
  where singleton;
$$;

create view api.s4_group_projection
with (security_invoker = true)
as
select
  s4_groups.id as group_id,
  s4_groups.name
from private.s4_groups;

create view api.s4_reservation_projection
with (security_invoker = true)
as
select
  reservation.group_id,
  reservation.actor_id,
  reservation.operation_key,
  reservation.reserved_at,
  reservation.expires_at,
  (
    select count(*)
    from private.s4_reservation_attempt_effects as effect
    where effect.group_id = reservation.group_id
  ) as effect_count
from private.s4_reservations as reservation;

revoke all on api.s4_group_projection from public, anon, authenticated;
revoke all on api.s4_reservation_projection from public, anon, authenticated;
grant select on api.s4_group_projection to authenticated;
grant select on api.s4_reservation_projection to authenticated;

create or replace function api.s4_set_test_clock(p_fixed_now timestamptz)
returns void
language sql
security definer
set search_path = ''
as $$
  update private.s4_test_clock
  set fixed_now = p_fixed_now
  where singleton;
$$;

create or replace function api.s4_test_setup(
  p_group_a uuid,
  p_group_b uuid,
  p_user_a uuid,
  p_user_b uuid,
  p_user_c uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from auth.users where id = p_user_a
  ) or not exists (
    select 1 from auth.users where id = p_user_b
  ) or not exists (
    select 1 from auth.users where id = p_user_c
  ) then
    raise exception 'test_user_missing' using errcode = '23503';
  end if;

  delete from private.s4_groups
  where id in (p_group_a, p_group_b);

  insert into private.s4_groups (id, name)
  values
    (p_group_a, 'S4 Group A'),
    (p_group_b, 'S4 Group B');

  insert into private.s4_memberships (group_id, account_id)
  values
    (p_group_a, p_user_a),
    (p_group_a, p_user_b),
    (p_group_b, p_user_c);
end;
$$;

create or replace function api.s4_test_cleanup(p_group_a uuid, p_group_b uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from private.s4_groups
  where id in (p_group_a, p_group_b);
$$;

create or replace function api.s4_reserve_slot(p_group_id uuid, p_operation_key uuid)
returns table (
  group_id uuid,
  actor_id uuid,
  operation_key uuid,
  reserved_at timestamptz,
  expires_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor_id uuid := auth.uid();
  v_now timestamptz;
begin
  if v_actor_id is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;

  if not exists (
    select 1
    from private.s4_memberships as membership
    where membership.group_id = p_group_id
      and membership.account_id = v_actor_id
  ) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;

  v_now := private.s4_effective_now();

  insert into private.s4_reservation_attempt_effects (
    group_id,
    actor_id,
    operation_key,
    attempted_at
  ) values (
    p_group_id,
    v_actor_id,
    p_operation_key,
    v_now
  );

  return query
  insert into private.s4_reservations (
    group_id,
    actor_id,
    operation_key,
    reserved_at,
    expires_at
  ) values (
    p_group_id,
    v_actor_id,
    p_operation_key,
    v_now,
    v_now + interval '1 hour'
  )
  returning
    s4_reservations.group_id,
    s4_reservations.actor_id,
    s4_reservations.operation_key,
    s4_reservations.reserved_at,
    s4_reservations.expires_at;
end;
$$;

revoke all on function private.s4_effective_now() from public, anon, authenticated;
revoke all on function api.s4_set_test_clock(timestamptz) from public, anon, authenticated;
revoke all on function api.s4_test_setup(uuid, uuid, uuid, uuid, uuid) from public, anon, authenticated;
revoke all on function api.s4_test_cleanup(uuid, uuid) from public, anon, authenticated;
revoke all on function api.s4_reserve_slot(uuid, uuid) from public, anon, authenticated;

grant execute on function api.s4_set_test_clock(timestamptz) to service_role;
grant execute on function api.s4_test_setup(uuid, uuid, uuid, uuid, uuid) to service_role;
grant execute on function api.s4_test_cleanup(uuid, uuid) to service_role;
grant execute on function api.s4_reserve_slot(uuid, uuid) to authenticated;
