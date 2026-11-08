create table private.scheduling_sessions (
  id uuid primary key,
  group_id uuid not null references private.groups(id),
  creator_id uuid not null references private.accounts(id),
  reschedule_of uuid references private.events(id),
  input jsonb not null,
  revision bigint not null default 1,
  status text not null default 'coordinating' check(status in ('coordinating','confirmed','cancelled')),
  confirmed_event_id uuid references private.events(id),
  confirmation_request jsonb,
  confirmation_result jsonb,
  check((status='confirmed') = (confirmed_event_id is not null))
);
create unique index one_active_reschedule on private.scheduling_sessions(reschedule_of) where status='coordinating';
create index sessions_group on private.scheduling_sessions(group_id);
alter table private.scheduling_sessions enable row level security;
revoke all on private.scheduling_sessions from public, anon, authenticated;

create function private.session_targets(value jsonb) returns uuid[]
language plpgsql immutable set search_path = '' as $$
declare result uuid[];
begin
  if jsonb_typeof(value) is distinct from 'array' or jsonb_array_length(value) not between 1 and 200 then
    raise exception using errcode='22023', message='invalid_targets';
  end if;
  select array_agg(x::uuid order by x::uuid) into result from jsonb_array_elements_text(value) x;
  if array_position(result,null) is not null or cardinality(result)<>(select count(distinct x) from unnest(result) x) then
    raise exception using errcode='22023', message='invalid_targets';
  end if;
  return result;
end;
$$;

create function private.validate_scope(scope jsonb) returns void
language plpgsql set search_path = '' as $$
declare first_day timestamptz; deadline timestamptz; day_override jsonb; r jsonb; cell jsonb;
  day_start timestamptz; starts timestamptz; ends timestamptz;
begin
  perform private.check_keys(scope, array['search_start_day','preset','latest_candidate_end','range_overrides','availability_overrides']);
  first_day := private.input_time(scope->'search_start_day'); deadline := private.input_time(scope->'latest_candidate_end');
  if first_day<>(date_trunc('day', first_day at time zone 'Asia/Seoul') at time zone 'Asia/Seoul')
    or deadline<=first_day or deadline>first_day+interval '14 days'
    or scope->>'preset' is null or scope->>'preset' not in ('todayIncludedThreeDays','todayIncludedOneWeek','todayIncludedTwoWeeks','custom')
    or jsonb_typeof(scope->'range_overrides') is distinct from 'array'
    or jsonb_typeof(scope->'availability_overrides') is distinct from 'array'
    or jsonb_array_length(scope->'range_overrides')>14 or jsonb_array_length(scope->'availability_overrides')>672 then
    raise exception using errcode='22023', message='invalid_scope';
  end if;
  if deadline<=now() then raise exception using errcode='MV016', message='deadline_expired'; end if;
  if (select count(*) from jsonb_array_elements(scope->'range_overrides')) <>
    (select count(distinct x->'day') from jsonb_array_elements(scope->'range_overrides') x) then
    raise exception using errcode='22023', message='duplicate_day';
  end if;
  for day_override in select * from jsonb_array_elements(scope->'range_overrides') loop
    perform private.check_keys(day_override, array['day','ranges']);
    day_start := private.input_time(day_override->'day');
    if day_start<first_day or day_start>=deadline or
      day_start<>(date_trunc('day',day_start at time zone 'Asia/Seoul') at time zone 'Asia/Seoul') or
      jsonb_typeof(day_override->'ranges') is distinct from 'array' or jsonb_array_length(day_override->'ranges')>48 then
      raise exception using errcode='22023', message='invalid_ranges';
    end if;
    for r in select * from jsonb_array_elements(day_override->'ranges') loop
      perform private.check_keys(r, array['id','start','end']);
      perform (r->>'id')::uuid;
      starts:=private.input_time(r->'start'); ends:=private.input_time(r->'end');
      if starts<day_start or ends>=day_start+interval '1 day' or starts>=ends or
        mod(extract(epoch from starts),1800)<>0 or mod(extract(epoch from ends),1800)<>0 then
        raise exception using errcode='22023', message='invalid_ranges';
      end if;
    end loop;
  end loop;
  if (select count(*) from jsonb_array_elements(scope->'availability_overrides')) <>
    (select count(distinct x->'cell_start') from jsonb_array_elements(scope->'availability_overrides') x) then
    raise exception using errcode='22023', message='duplicate_cell';
  end if;
  for cell in select * from jsonb_array_elements(scope->'availability_overrides') loop
    perform private.check_keys(cell, array['cell_start','status']);
    starts:=private.input_time(cell->'cell_start');
    if starts<first_day or starts+interval '30 minutes'>deadline or mod(extract(epoch from starts),1800)<>0
      or cell->>'status' is null or cell->>'status' not in ('automatic','available','unavailable') then
      raise exception using errcode='22023', message='invalid_cell';
    end if;
  end loop;
end;
$$;

create function private.validate_session_targets(s private.scheduling_sessions) returns uuid[]
language plpgsql stable set search_path = '' as $$
declare targets uuid[] := private.session_targets(s.input->'participant_ids'); attendees uuid[];
begin
  if exists(select 1 from unnest(targets) t where not exists(
    select 1 from private.memberships where group_id=s.group_id and account_id=t)) then
    raise exception using errcode='MV014', message='membership_changed';
  end if;
  if s.input->>'policy'='allOrganizers' and not exists(select 1 from private.memberships
    where group_id=s.group_id and account_id=any(targets) and role='organizer') then
    raise exception using errcode='MV017', message='organizer_required';
  end if;
  if s.reschedule_of is null then
    if not s.creator_id=any(targets) then raise exception using errcode='22023', message='owner_not_selected'; end if;
  else
    if not exists(select 1 from private.events where id=s.reschedule_of and group_id=s.group_id
      and creator_id=s.creator_id and not cancelled and starts_at>now()) then
      raise exception using errcode='MV013', message='reschedule_closed';
    end if;
    select array_agg(account_id order by account_id) into attendees from private.event_participants where event_id=s.reschedule_of;
    if targets is distinct from attendees then raise exception using errcode='MV014', message='attendance_changed'; end if;
  end if;
  return targets;
end;
$$;

create function private.session_result(sid uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id',id,'group_id',group_id,'creator_id',creator_id,'revision',revision,
    'status',status,'confirmed_event_id',confirmed_event_id,'input',input)
  from private.scheduling_sessions where id=sid;
$$;

create function api.save_scheduling_session(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := private.actor(); sid uuid := (p_input->>'id')::uuid;
  gid uuid := (p_input->>'group_id')::uuid; expected bigint := (p_input->>'expected_revision')::bigint;
  value jsonb := p_input-'expected_revision'; old private.scheduling_sessions; proposed private.scheduling_sessions;
  duration integer;
begin
  perform private.check_keys(p_input, array['id','group_id','title','reschedule_of','duration_minutes','policy','participant_ids','scope','avoidance_presets','time_ordering','expected_revision']);
  perform 1 from private.groups where id=gid for update;
  perform private.require_member(gid);
  value:=jsonb_set(value,'{title}',to_jsonb(private.clean_text(p_input->'title',200)));
  duration:=(p_input->>'duration_minutes')::integer;
  if sid is null or duration is null or duration not between 30 and 1410 or duration%30<>0 or
    p_input->>'policy' is null or p_input->>'policy' not in ('everyone','allOrganizers','maximizeAttendance') or
    p_input->>'time_ordering' is null or p_input->>'time_ordering' not in ('standard','earlier','later') or
    jsonb_typeof(p_input->'avoidance_presets') is distinct from 'array' then
    raise exception using errcode='22023', message='invalid_session';
  end if;
  if exists(select 1 from jsonb_array_elements_text(p_input->'avoidance_presets') x
    where x not in ('lunch','dinner','weekdayMorningCommute','weekdayEveningCommute')) then
    raise exception using errcode='22023', message='invalid_preference';
  end if;
  perform private.validate_scope(p_input->'scope');
  proposed.id:=sid; proposed.group_id:=gid; proposed.creator_id:=actor;
  proposed.reschedule_of:=(p_input->>'reschedule_of')::uuid; proposed.input:=value;
  perform private.validate_session_targets(proposed);
  select * into old from private.scheduling_sessions where id=sid for update;
  if found then
    if old.creator_id<>actor or old.group_id<>gid or old.reschedule_of is distinct from proposed.reschedule_of then
      raise exception using errcode='42501', message='session_owner_required';
    end if;
    if old.status<>'coordinating' then raise exception using errcode='MV018', message='session_closed'; end if;
    if old.input=value then return private.session_result(sid); end if;
    if old.revision is distinct from expected then raise exception using errcode='MV014', message='stale'; end if;
    update private.scheduling_sessions set input=value,revision=revision+1 where id=sid;
  else
    if expected is not null then raise exception using errcode='MV014', message='stale'; end if;
    insert into private.scheduling_sessions(id,group_id,creator_id,reschedule_of,input)
      values(sid,gid,actor,proposed.reschedule_of,value);
  end if;
  return private.session_result(sid);
end;
$$;

create function api.list_scheduling_sessions(p_input jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare gid uuid := (p_input->>'group_id')::uuid;
begin
  perform private.check_keys(p_input,array['group_id']); perform private.require_member(gid);
  return jsonb_build_object('sessions',coalesce((select jsonb_agg(private.session_result(id) order by id)
    from private.scheduling_sessions where group_id=gid and status='coordinating'),'[]'::jsonb));
end;
$$;

create function private.availability_token(s private.scheduling_sessions) returns text
language sql stable set search_path = '' as $$
  select md5(jsonb_build_array(s.id,s.revision,g.revision,
    (select jsonb_agg(jsonb_build_array(a.id,a.busy_revision) order by a.id) from private.accounts a
      where a.id=any(private.session_targets(s.input->'participant_ids'))))::text)
  from private.groups g where g.id=s.group_id;
$$;

create function api.scheduling_availability(p_input jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare s private.scheduling_sessions; targets uuid[]; query_start timestamptz; query_end timestamptz;
begin
  perform private.check_keys(p_input,array['session_id']);
  select * into s from private.scheduling_sessions where id=(p_input->>'session_id')::uuid;
  perform private.require_member(s.group_id);
  if s.creator_id<>private.actor() then raise exception using errcode='42501', message='session_owner_required'; end if;
  if s.status<>'coordinating' then raise exception using errcode='MV018', message='session_closed'; end if;
  targets:=private.validate_session_targets(s);
  query_start:=private.input_time(s.input->'scope'->'search_start_day')-interval '30 minutes';
  query_end:=private.input_time(s.input->'scope'->'latest_candidate_end')+interval '30 minutes';
  return jsonb_build_object('session',private.session_result(s.id),'token',private.availability_token(s),
    'participants',(select jsonb_agg(jsonb_build_object('account_id',t,
      'published',exists(select 1 from private.availability where account_id=t),
      'intervals',coalesce((select jsonb_agg(jsonb_build_object('start',extract(epoch from b.starts),'end',extract(epoch from b.ends)) order by b.starts,b.ends)
        from private.busy_for(t,s.reschedule_of) b where b.starts<query_end and b.ends>query_start),'[]'::jsonb)) order by t)
      from unnest(targets) t));
end;
$$;

create function api.confirm_scheduling_session(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid:=private.actor(); s private.scheduling_sessions; targets uuid[]; required uuid[];
  starts timestamptz; ends timestamptz; deadline timestamptz; day_start timestamptz;
  ranges jsonb; target uuid; cell timestamptz; override_status text; eid uuid; result jsonb; op uuid;
begin
  perform private.check_keys(p_input,array['session_id','token','start','end','operation_key']);
  select * into s from private.scheduling_sessions where id=(p_input->>'session_id')::uuid;
  perform 1 from private.groups where id=s.group_id for update;
  perform private.require_member(s.group_id);
  select * into s from private.scheduling_sessions where id=s.id for update;
  if s.creator_id<>actor then raise exception using errcode='42501', message='session_owner_required'; end if;
  if s.status='confirmed' and s.confirmation_request=p_input then return s.confirmation_result; end if;
  if s.status<>'coordinating' then raise exception using errcode='MV018', message='session_closed'; end if;
  targets:=private.validate_session_targets(s);
  -- Group lock freezes membership/attendance here; account locks also fence
  -- Schedule publication and Event changes in other groups.
  perform private.lock_accounts(targets);
  if private.availability_token(s) is distinct from p_input->>'token' then
    raise exception using errcode='MV014', message='stale';
  end if;
  if exists(select 1 from unnest(targets) t where not exists(select 1 from private.availability where account_id=t)) then
    raise exception using errcode='MV019', message='availability_missing';
  end if;
  starts:=private.input_time(p_input->'start'); ends:=private.input_time(p_input->'end');
  perform private.check_event_time(starts,ends);
  deadline:=private.input_time(s.input->'scope'->'latest_candidate_end');
  if deadline<=now() then raise exception using errcode='MV016', message='deadline_expired'; end if;
  if ends>deadline or ends-starts<>make_interval(mins=>(s.input->>'duration_minutes')::integer)
    or mod(extract(epoch from starts),1800)<>0 or mod(extract(epoch from ends),1800)<>0
    or starts<private.input_time(s.input->'scope'->'search_start_day') then
    raise exception using errcode='MV012', message='invalid_candidate';
  end if;
  day_start:=date_trunc('day',starts at time zone 'Asia/Seoul') at time zone 'Asia/Seoul';
  select x->'ranges' into ranges from jsonb_array_elements(s.input->'scope'->'range_overrides') x
    where private.input_time(x->'day')=day_start;
  if ranges is null then
    if starts<day_start+interval '9 hours' or ends>day_start+interval '18 hours' then
      raise exception using errcode='MV012', message='outside_scope'; end if;
  elsif not exists(select 1 from jsonb_array_elements(ranges) r where
    private.input_time(r->'start')<=starts and private.input_time(r->'end')>=ends) then
    raise exception using errcode='MV012', message='outside_scope';
  end if;
  required:=case s.input->>'policy' when 'everyone' then targets when 'allOrganizers' then
    (select array_agg(account_id) from private.memberships where group_id=s.group_id and account_id=any(targets) and role='organizer')
    else array[]::uuid[] end;
  foreach target in array required loop
    cell:=starts;
    while cell<ends loop
      override_status:=null;
      if target=actor then
        select x->>'status' into override_status from jsonb_array_elements(s.input->'scope'->'availability_overrides') x
          where private.input_time(x->'cell_start')=cell;
      end if;
      -- Buffering each interval and taking their union is equivalent to
      -- merging, buffering, merging; apply owner cell overrides afterwards.
      if override_status='unavailable' or (coalesce(override_status,'automatic')='automatic' and exists(
        select 1 from private.busy_for(target,s.reschedule_of) b
        where b.starts-interval '30 minutes'<cell+interval '30 minutes' and b.ends+interval '30 minutes'>cell)) then
        raise exception using errcode='MV014', message='availability_changed';
      end if;
      cell:=cell+interval '30 minutes';
    end loop;
  end loop;
  op:=(p_input->>'operation_key')::uuid;
  if op is null then raise exception using errcode='22023', message='operation_key_required'; end if;
  if s.reschedule_of is null then
    insert into private.events(group_id,creator_id,title,starts_at,ends_at,operation_key,creation_request)
      values(s.group_id,actor,s.input->>'title',starts,ends,op,p_input) returning id into eid;
    insert into private.event_participants values(eid,actor);
    update private.accounts set busy_revision=busy_revision+1 where id=actor;
  else
    eid:=s.reschedule_of;
    update private.events set starts_at=starts,ends_at=ends,revision=revision+1 where id=eid;
    update private.accounts set busy_revision=busy_revision+1 where id=any(targets);
  end if;
  result:=private.event_result(eid);
  update private.scheduling_sessions set status='confirmed',confirmed_event_id=eid,revision=revision+1,
    confirmation_request=p_input,confirmation_result=result where id=s.id;
  update private.groups set revision=revision+1 where id=s.group_id;
  return result;
end;
$$;

create function api.cancel_scheduling_session(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare s private.scheduling_sessions;
begin
  perform private.check_keys(p_input,array['session_id']);
  select * into s from private.scheduling_sessions where id=(p_input->>'session_id')::uuid;
  perform 1 from private.groups where id=s.group_id for update; perform private.require_member(s.group_id);
  select * into s from private.scheduling_sessions where id=s.id for update;
  if s.creator_id<>private.actor() then raise exception using errcode='42501', message='session_owner_required'; end if;
  if s.status='confirmed' then raise exception using errcode='MV018', message='session_closed'; end if;
  update private.scheduling_sessions set status='cancelled',revision=revision+1 where id=s.id and status='coordinating';
  return private.session_result(s.id);
end;
$$;

create function api.cancel_event(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid:=private.actor(); e private.events; targets uuid[];
begin
  perform private.check_keys(p_input,array['event_id']);
  select * into e from private.events where id=(p_input->>'event_id')::uuid;
  perform 1 from private.groups where id=e.group_id for update; perform private.require_member(e.group_id);
  select * into e from private.events where id=e.id for update;
  if e.creator_id<>actor then raise exception using errcode='42501', message='owner_required'; end if;
  if e.cancelled then return private.event_result(e.id); end if;
  if e.ends_at<=now() then raise exception using errcode='MV013', message='event_closed'; end if;
  select array_agg(account_id order by account_id) into targets from private.event_participants where event_id=e.id;
  perform private.lock_accounts(targets);
  update private.events set cancelled=true,revision=revision+1 where id=e.id;
  update private.accounts set busy_revision=busy_revision+1 where id=any(targets);
  update private.scheduling_sessions set status='cancelled',revision=revision+1 where reschedule_of=e.id and status='coordinating';
  update private.groups set revision=revision+1 where id=e.group_id;
  return private.event_result(e.id);
end;
$$;

create function api.leave_group(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid:=private.actor(); gid uuid:=(p_input->>'group_id')::uuid;
begin
  perform private.check_keys(p_input,array['group_id']);
  perform 1 from private.groups where id=gid for update;
  if not exists(select 1 from private.memberships where group_id=gid and account_id=actor) then
    return jsonb_build_object('left',true);
  end if;
  if exists(select 1 from private.memberships where group_id=gid and account_id=actor and role='organizer')
    and (select count(*) from private.memberships where group_id=gid and role='organizer')=1 then
    raise exception using errcode='MV011', message='last_organizer';
  end if;
  if exists(select 1 from private.events where group_id=gid and creator_id=actor and not cancelled and ends_at>now())
    or exists(select 1 from private.scheduling_sessions where group_id=gid and creator_id=actor and status='coordinating') then
    raise exception using errcode='MV020', message='owned_work_remaining';
  end if;
  perform private.lock_accounts(array[actor]);
  update private.events set revision=revision+1 where group_id=gid and ends_at>now()
    and id in (select event_id from private.event_participants where account_id=actor);
  delete from private.event_participants p using private.events e
    where p.event_id=e.id and e.group_id=gid and e.ends_at>now() and p.account_id=actor;
  delete from private.memberships where group_id=gid and account_id=actor;
  update private.accounts set busy_revision=busy_revision+1 where id=actor;
  update private.groups set revision=revision+1 where id=gid;
  return jsonb_build_object('left',true);
end;
$$;
revoke all on all functions in schema private from public, anon, authenticated;
revoke all on all functions in schema api from public, anon;
grant execute on function api.save_scheduling_session(jsonb), api.list_scheduling_sessions(jsonb),
  api.scheduling_availability(jsonb), api.confirm_scheduling_session(jsonb), api.cancel_scheduling_session(jsonb),
  api.cancel_event(jsonb), api.leave_group(jsonb) to authenticated;
