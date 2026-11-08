create table private.events (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references private.groups(id),
  creator_id uuid not null references private.accounts(id),
  title text not null check(length(title) between 1 and 200),
  location text check(length(location) between 1 and 300),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  cancelled boolean not null default false,
  revision bigint not null default 1,
  operation_key uuid not null,
  creation_request jsonb not null,
  unique(creator_id, operation_key),
  check(isfinite(starts_at) and isfinite(ends_at) and starts_at < ends_at),
  check((starts_at at time zone 'Asia/Seoul')::date = (ends_at at time zone 'Asia/Seoul')::date)
);
create index events_group_time on private.events(group_id, starts_at);
create table private.event_participants (
  event_id uuid not null references private.events(id),
  account_id uuid not null references private.accounts(id),
  primary key(event_id, account_id)
);
create index participants_account on private.event_participants(account_id, event_id);
alter table private.events enable row level security;
alter table private.event_participants enable row level security;
revoke all on all tables in schema private from public, anon, authenticated;

create function private.input_time(value jsonb) returns timestamptz
language plpgsql immutable set search_path = '' as $$
declare result timestamptz;
begin
  if jsonb_typeof(value) is distinct from 'number' then raise exception using errcode='22023', message='invalid_time'; end if;
  result := to_timestamp((value #>> '{}')::double precision);
  if not isfinite(result) then raise exception using errcode='22023', message='invalid_time'; end if;
  return result;
end;
$$;

create function private.check_event_time(starts timestamptz, ends timestamptz) returns void
language plpgsql set search_path = '' as $$
begin
  if starts is null or ends is null or starts>=ends or starts<=now()
    or (starts at time zone 'Asia/Seoul')::date<>(ends at time zone 'Asia/Seoul')::date then
    raise exception using errcode='MV012', message='invalid_event_time';
  end if;
end;
$$;

create function private.lock_accounts(ids uuid[]) returns void
language plpgsql set search_path = '' as $$
begin
  -- Every multi-account command takes these locks in the same order.
  perform 1 from private.accounts where id=any(ids) order by id for update;
end;
$$;

create function private.event_result(eid uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', e.id, 'group_id', e.group_id, 'creator_id', e.creator_id,
    'title', e.title, 'location', e.location, 'start', extract(epoch from e.starts_at),
    'end', extract(epoch from e.ends_at), 'cancelled', e.cancelled, 'revision', e.revision,
    'participants', coalesce((select jsonb_agg(jsonb_build_object('account_id', a.id, 'display_name', a.display_name) order by a.id)
      from private.event_participants p join private.accounts a on a.id=p.account_id where p.event_id=e.id), '[]'::jsonb),
    'creator', (select jsonb_build_object('account_id', a.id, 'display_name', a.display_name) from private.accounts a where a.id=e.creator_id))
  from private.events e where e.id=eid;
$$;

create function api.group_events(p_input jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare gid uuid := (p_input->>'group_id')::uuid;
begin
  perform private.check_keys(p_input, array['group_id']);
  perform private.require_member(gid);
  return jsonb_build_object('group', private.group_result(gid), 'events', coalesce(
    (select jsonb_agg(private.event_result(e.id) order by e.starts_at, e.id) from private.events e where e.group_id=gid), '[]'::jsonb));
end;
$$;

create function api.create_event(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := private.actor(); gid uuid := (p_input->>'group_id')::uuid;
  op uuid := (p_input->>'operation_key')::uuid; eid uuid; old_request jsonb;
  title text; location text; starts timestamptz; ends timestamptz;
begin
  perform private.check_keys(p_input, array['group_id', 'operation_key', 'title', 'location', 'start', 'end']);
  perform 1 from private.groups where id=gid for update;
  perform private.require_member(gid);
  perform private.lock_accounts(array[actor]);
  select id, creation_request into eid, old_request from private.events where creator_id=actor and operation_key=op;
  if found then
    if old_request<>p_input then raise exception using errcode='MV010', message='operation_conflict'; end if;
    return private.event_result(eid);
  end if;
  title := private.clean_text(p_input->'title', 200);
  location := private.clean_text(p_input->'location', 300, true);
  starts := private.input_time(p_input->'start'); ends := private.input_time(p_input->'end');
  perform private.check_event_time(starts, ends);
  if op is null then raise exception using errcode='22023', message='operation_key_required'; end if;
  insert into private.events(group_id, creator_id, title, location, starts_at, ends_at, operation_key, creation_request)
    values(gid, actor, title, location, starts, ends, op, p_input) returning id into eid;
  insert into private.event_participants values(eid, actor);
  update private.accounts set busy_revision=busy_revision+1 where id=actor;
  update private.groups set revision=revision+1 where id=gid;
  return private.event_result(eid);
end;
$$;

create function api.update_event_details(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := private.actor(); eid uuid := (p_input->>'event_id')::uuid; e private.events;
begin
  perform private.check_keys(p_input, array['event_id', 'revision', 'title', 'location']);
  select * into e from private.events where id=eid;
  perform 1 from private.groups where id=e.group_id for update;
  perform private.require_member(e.group_id);
  select * into e from private.events where id=eid for update;
  if e.creator_id<>actor then raise exception using errcode='42501', message='owner_required'; end if;
  if e.cancelled or e.starts_at<=now() then raise exception using errcode='MV013', message='event_closed'; end if;
  if e.revision is distinct from (p_input->>'revision')::bigint then raise exception using errcode='MV014', message='stale'; end if;
  update private.events set title=private.clean_text(p_input->'title', 200),
    location=private.clean_text(p_input->'location', 300, true), revision=revision+1 where id=eid;
  update private.groups set revision=revision+1 where id=e.group_id;
  return private.event_result(eid);
end;
$$;

create function api.set_participation(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := private.actor(); eid uuid := (p_input->>'event_id')::uuid; e private.events; changed integer;
begin
  perform private.check_keys(p_input, array['event_id', 'attending']);
  if jsonb_typeof(p_input->'attending') is distinct from 'boolean' then raise exception using errcode='22023', message='invalid_attending'; end if;
  select * into e from private.events where id=eid;
  perform 1 from private.groups where id=e.group_id for update;
  perform private.require_member(e.group_id);
  perform private.lock_accounts(array[actor]);
  select * into e from private.events where id=eid for update;
  if e.cancelled or e.starts_at<=now() then raise exception using errcode='MV013', message='event_closed'; end if;
  if (p_input->>'attending')::boolean then
    insert into private.event_participants values(eid, actor) on conflict do nothing;
  else delete from private.event_participants where event_id=eid and account_id=actor;
  end if;
  get diagnostics changed = row_count;
  if changed>0 then
    update private.events set revision=revision+1 where id=eid;
    update private.accounts set busy_revision=busy_revision+1 where id=actor;
    update private.groups set revision=revision+1 where id=e.group_id;
  end if;
  return private.event_result(eid);
end;
$$;
revoke all on all functions in schema private from public, anon, authenticated;
revoke all on all functions in schema api from public, anon;
grant execute on function api.group_events(jsonb), api.create_event(jsonb), api.update_event_details(jsonb), api.set_participation(jsonb) to authenticated;
