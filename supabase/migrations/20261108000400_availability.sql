create table private.availability (
  account_id uuid primary key references private.accounts(id),
  installation_id uuid not null,
  revision bigint not null default 1,
  intervals jsonb not null check(jsonb_typeof(intervals)='array')
);
alter table private.availability enable row level security;
revoke all on private.availability from public, anon, authenticated;

create function private.canonical_busy(value jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare item jsonb; starts timestamptz; ends timestamptz;
begin
  if jsonb_typeof(value) is distinct from 'array' or jsonb_array_length(value)>20000 then
    raise exception using errcode='22023', message='invalid_busy';
  end if;
  for item in select * from jsonb_array_elements(value) loop
    perform private.check_keys(item, array['start', 'end']);
    starts := private.input_time(item->'start'); ends := private.input_time(item->'end');
    if starts>=ends then raise exception using errcode='22023', message='invalid_busy'; end if;
  end loop;
  return coalesce((select jsonb_agg(jsonb_build_object('start', extract(epoch from lower(r)), 'end', extract(epoch from upper(r))) order by lower(r), upper(r))
    from unnest((select range_agg(tstzrange(private.input_time(x->'start'), private.input_time(x->'end'), '[)')) from jsonb_array_elements(value) x)) r), '[]'::jsonb);
end;
$$;

create function private.self_availability(actor uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('availability', (select jsonb_build_object('installation_id', a.installation_id,
    'revision', a.revision, 'intervals', a.intervals, 'fingerprint', md5(a.intervals::text))
    from private.availability a where a.account_id=actor));
$$;

create function api.read_my_availability() returns jsonb
language sql stable security definer set search_path = '' as $$
  select private.self_availability(private.actor());
$$;

create function api.publish_availability(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := private.actor(); installation uuid := (p_input->>'installation_id')::uuid;
  expected bigint := (p_input->>'expected_revision')::bigint; takeover boolean;
  normalized jsonb; a private.availability;
begin
  perform private.check_keys(p_input, array['installation_id', 'expected_revision', 'takeover', 'intervals']);
  if installation is null or jsonb_typeof(p_input->'takeover') is distinct from 'boolean' then
    raise exception using errcode='22023', message='invalid_publisher';
  end if;
  takeover := (p_input->>'takeover')::boolean;
  normalized := private.canonical_busy(p_input->'intervals');
  perform private.lock_accounts(array[actor]);
  select * into a from private.availability where account_id=actor for update;
  if found then
    if a.installation_id=installation and a.intervals=normalized then return private.self_availability(actor); end if;
    if a.installation_id<>installation and not takeover then raise exception using errcode='MV015', message='other_authoring_device'; end if;
    if a.revision is distinct from expected then raise exception using errcode='MV014', message='stale'; end if;
    update private.availability set installation_id=installation, intervals=normalized, revision=revision+1 where account_id=actor;
  else
    if expected is not null then raise exception using errcode='MV014', message='stale'; end if;
    insert into private.availability(account_id, installation_id, intervals) values(actor, installation, normalized);
  end if;
  update private.accounts set busy_revision=busy_revision+1 where id=actor;
  return private.self_availability(actor);
end;
$$;

create function private.busy_for(actor uuid, excluded_event uuid default null)
returns table(starts timestamptz, ends timestamptz)
language sql stable set search_path = '' as $$
  select private.input_time(x->'start'), private.input_time(x->'end')
  from private.availability a cross join lateral jsonb_array_elements(a.intervals) x where a.account_id=actor
  union all
  select e.starts_at, e.ends_at from private.events e join private.event_participants p on p.event_id=e.id
  where p.account_id=actor and not e.cancelled and e.id is distinct from excluded_event;
$$;
revoke all on all functions in schema private from public, anon, authenticated;
revoke all on all functions in schema api from public, anon;
grant execute on function api.read_my_availability(), api.publish_availability(jsonb) to authenticated;
