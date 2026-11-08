-- User-requested beta features. Additive schema; older clients keep their existing RPCs.
alter table private.groups add column requires_approval boolean not null default false;
create table private.group_join_requests (
 group_id uuid not null references private.groups(id) on delete cascade,
 account_id uuid not null references private.accounts(id) on delete cascade,
 status text not null default 'pending' check(status in ('pending','rejected')),
 requested_at timestamptz not null default now(),
 primary key(group_id,account_id)
);
alter table private.group_join_requests enable row level security;
create table private.event_series (
 id uuid primary key default gen_random_uuid(),
 group_id uuid not null references private.groups(id) on delete cascade,
 creator_id uuid not null references private.accounts(id) on delete cascade,
 operation_key uuid not null, creation_request jsonb not null,
 unique(creator_id,operation_key)
);
alter table private.event_series enable row level security;
alter table private.events add column series_id uuid references private.event_series(id) on delete set null;
create index events_series on private.events(series_id);
revoke all on private.group_join_requests, private.event_series from public, anon, authenticated;

create or replace function private.group_result(group_id uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', g.id, 'name', g.name, 'revision', g.revision, 'requires_approval', g.requires_approval,
    'members', coalesce((select jsonb_agg(jsonb_build_object('account_id', a.id,
      'display_name', a.display_name, 'role', m.role) order by a.id)
      from private.memberships m join private.accounts a on a.id = m.account_id
      where m.group_id = g.id), '[]'::jsonb)) from private.groups g where g.id = group_id;
$$;

create or replace function api.create_group(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := private.actor(); requested_name text; op uuid; gid uuid; old_name text;
begin
  perform private.check_keys(p_input, array['name', 'operation_key', 'requires_approval']);
  requested_name := private.clean_text(p_input->'name', 120); op := (p_input->>'operation_key')::uuid;
  if op is null then raise exception using errcode='22023', message='operation_key_required'; end if;
  if not exists(select 1 from private.accounts where id=actor and display_name is not null) then
    raise exception using errcode='MV005', message='profile_required';
  end if;
  -- Serialize only this actor's creation retries, not unrelated groups.
  perform 1 from private.accounts where id=actor for update;
  select id, name into gid, old_name from private.groups where creator_id=actor and operation_key=op;
  if found then
    if old_name <> requested_name then raise exception using errcode='MV010', message='operation_conflict'; end if;
    perform private.require_member(gid);
    return private.group_result(gid);
  end if;
  if p_input ? 'requires_approval' and jsonb_typeof(p_input->'requires_approval')<>'boolean' then raise exception using errcode='22023', message='invalid_approval'; end if;
  insert into private.groups(name, creator_id, operation_key, requires_approval) values(requested_name, actor, op, coalesce((p_input->>'requires_approval')::boolean,false)) returning id into gid;
  insert into private.memberships values(gid, actor, 'organizer');
  insert into private.invite_codes values(gid, upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12)), now()+interval '7 days');
  return private.group_result(gid);
end;
$$;

create or replace function api.join_group(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := private.actor(); requested_code text; gid uuid; count_attempts integer; changed integer;
begin
  perform private.check_keys(p_input, array['code']);
  requested_code := upper(private.clean_text(p_input->'code', 64));
  insert into private.join_attempts values(actor, now(), 1)
  on conflict(account_id) do update set
    attempts=case when private.join_attempts.window_start < now()-interval '15 minutes' then 1 else private.join_attempts.attempts+1 end,
    window_start=case when private.join_attempts.window_start < now()-interval '15 minutes' then now() else private.join_attempts.window_start end
  returning attempts into count_attempts;
  -- Return normal errors here so failed attempts survive transaction commit.
  if count_attempts>20 then return jsonb_build_object('error', 'rate_limited'); end if;
  select group_id into gid from private.invite_codes where code=requested_code and expires_at>now();
  if gid is null then return jsonb_build_object('error', 'invalid_invitation'); end if;
  perform 1 from private.groups where id=gid for update;
  if not exists(select 1 from private.invite_codes where group_id=gid and code=requested_code and expires_at>now()) then
    return jsonb_build_object('error', 'invalid_invitation');
  end if;
  if not exists(select 1 from private.accounts where id=actor and display_name is not null) then
    raise exception using errcode='MV005', message='profile_required';
  end if;
  if exists(select 1 from private.groups where id=gid and requires_approval)
    and not exists(select 1 from private.memberships where group_id=gid and account_id=actor) then
    insert into private.group_join_requests(group_id,account_id) values(gid,actor)
      on conflict(group_id,account_id) do update set status='pending', requested_at=now();
    update private.groups set revision=revision+1 where id=gid;
    return jsonb_build_object('state','pending','group_id',gid);
  end if;
  delete from private.group_join_requests where group_id=gid and account_id=actor;
  insert into private.memberships values(gid, actor, 'member') on conflict do nothing;
  get diagnostics changed = row_count;
  if changed>0 then update private.groups set revision=revision+1 where id=gid; end if;
  return private.group_result(gid);
end;
$$;

create or replace function private.event_result(eid uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', e.id, 'group_id', e.group_id, 'creator_id', e.creator_id,
    'title', e.title, 'location', e.location, 'start', extract(epoch from e.starts_at),
    'end', extract(epoch from e.ends_at), 'cancelled', e.cancelled, 'revision', e.revision, 'series_id', e.series_id,
    'participants', coalesce((select jsonb_agg(jsonb_build_object('account_id', a.id, 'display_name', a.display_name) order by a.id)
      from private.event_participants p join private.accounts a on a.id=p.account_id where p.event_id=e.id), '[]'::jsonb),
    'creator', (select jsonb_build_object('account_id', a.id, 'display_name', a.display_name) from private.accounts a where a.id=e.creator_id))
  from private.events e where e.id=eid;
$$;

create function api.update_display_name(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := private.actor(); value text;
begin
  perform private.check_keys(p_input,array['display_name']);
  begin value:=private.clean_text(p_input->'display_name',80);
  exception when sqlstate '22023' then raise exception using errcode='MV001',message='invalid_display_name'; end;
  perform 1 from private.groups g where exists(select 1 from private.memberships m where m.group_id=g.id and m.account_id=actor) order by g.id for update;
  update private.accounts set display_name=value where id=actor;
  if not found then raise exception using errcode='MV005',message='profile_required'; end if;
  update private.groups set revision=revision+1 where id in(select group_id from private.memberships where account_id=actor);
  return private.account_result(actor);
end;
$$;

create function api.set_group_approval(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare gid uuid := (p_input->>'group_id')::uuid;
begin
  perform private.check_keys(p_input,array['group_id','requires_approval']);
  perform 1 from private.groups where id=gid for update;
  perform private.require_member(gid,true);
  if jsonb_typeof(p_input->'requires_approval') is distinct from 'boolean' then raise exception using errcode='22023',message='invalid_approval'; end if;
  update private.groups set requires_approval=(p_input->>'requires_approval')::boolean, revision=revision+1 where id=gid;
  return private.group_result(gid);
end;
$$;

create function api.my_join_requests() returns jsonb
language sql stable security definer set search_path = '' as $$
 select jsonb_build_object('requests',coalesce(jsonb_agg(jsonb_build_object('group_id',g.id,'group_name',g.name,'status',r.status) order by r.requested_at),'[]'::jsonb))
 from private.group_join_requests r join private.groups g on g.id=r.group_id where r.account_id=private.actor();
$$;
create function api.cancel_join_request(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid:=private.actor(); gid uuid:=(p_input->>'group_id')::uuid;
begin
 perform private.check_keys(p_input,array['group_id']);
 perform 1 from private.groups where id=gid for update;
 delete from private.group_join_requests where group_id=gid and account_id=actor;
 if found then update private.groups set revision=revision+1 where id=gid; end if;
 return '{}'::jsonb;
end;
$$;
create function api.group_join_requests(p_input jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare gid uuid:=(p_input->>'group_id')::uuid;
begin
 perform private.check_keys(p_input,array['group_id']); perform private.require_member(gid,true);
 return jsonb_build_object('requests',coalesce((select jsonb_agg(jsonb_build_object('account_id',a.id,'display_name',a.display_name) order by r.requested_at)
 from private.group_join_requests r join private.accounts a on a.id=r.account_id where r.group_id=gid and r.status='pending'),'[]'::jsonb));
end;
$$;
create function api.review_group_join(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare gid uuid:=(p_input->>'group_id')::uuid; target uuid:=(p_input->>'account_id')::uuid;
begin
 perform private.check_keys(p_input,array['group_id','account_id','approve']);
 perform 1 from private.groups where id=gid for update;
 perform private.require_member(gid,true);
 if jsonb_typeof(p_input->'approve') is distinct from 'boolean' then raise exception using errcode='22023',message='invalid_approval'; end if;
 perform private.lock_accounts(array[target]);
 if exists(select 1 from private.group_join_requests where group_id=gid and account_id=target and status='pending') then
  if (p_input->>'approve')::boolean then
   insert into private.memberships values(gid,target,'member') on conflict do nothing;
   delete from private.group_join_requests where group_id=gid and account_id=target;
  else update private.group_join_requests set status='rejected' where group_id=gid and account_id=target;
  end if;
  update private.groups set revision=revision+1 where id=gid;
 end if;
 return private.group_result(gid);
end;
$$;

create function api.create_event_series(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid:=private.actor(); gid uuid:=(p_input->>'group_id')::uuid; op uuid:=(p_input->>'operation_key')::uuid;
 sid uuid; eid uuid; previous jsonb; occurrence jsonb; starts timestamptz; ends timestamptz; title text; location text;
begin
 perform private.check_keys(p_input,array['group_id','operation_key','title','location','occurrences']);
 perform 1 from private.groups where id=gid for update;
 perform private.require_member(gid); perform private.lock_accounts(array[actor]);
 if op is null then raise exception using errcode='22023',message='operation_key_required'; end if;
 select id,creation_request into sid,previous from private.event_series where creator_id=actor and operation_key=op;
 if found then
  if previous<>p_input then raise exception using errcode='MV010',message='operation_conflict'; end if;
 else
  title:=private.clean_text(p_input->'title',200); location:=private.clean_text(p_input->'location',300,true);
  if jsonb_typeof(p_input->'occurrences') is distinct from 'array' then raise exception using errcode='22023',message='occurrences_required'; end if;
  if jsonb_array_length(p_input->'occurrences') not between 1 and 366 then raise exception using errcode='22023',message='invalid_count'; end if;
  if (select count(distinct x->>'start') from jsonb_array_elements(p_input->'occurrences') x)<>jsonb_array_length(p_input->'occurrences') then
   raise exception using errcode='22023',message='duplicate_occurrence'; end if;
  insert into private.event_series(group_id,creator_id,operation_key,creation_request) values(gid,actor,op,p_input) returning id into sid;
  for occurrence in select value from jsonb_array_elements(p_input->'occurrences') loop
   perform private.check_keys(occurrence,array['start','end']);
   starts:=private.input_time(occurrence->'start'); ends:=private.input_time(occurrence->'end'); perform private.check_event_time(starts,ends);
   insert into private.events(group_id,creator_id,title,location,starts_at,ends_at,operation_key,creation_request,series_id)
    values(gid,actor,title,location,starts,ends,gen_random_uuid(),occurrence,sid) returning id into eid;
   insert into private.event_participants values(eid,actor);
  end loop;
  if (select max(starts_at)-min(starts_at) from private.events where series_id=sid)>interval '366 days' then raise exception using errcode='22023',message='invalid_repeat_range'; end if;
  update private.accounts set busy_revision=busy_revision+1 where id=actor;
  update private.groups set revision=revision+1 where id=gid;
 end if;
 return jsonb_build_object('events',(select jsonb_agg(private.event_result(id) order by starts_at,id) from private.events where series_id=sid));
end;
$$;

create function api.cancel_event_series(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid:=private.actor(); e private.events; target uuid; mode text:=p_input->>'scope'; week_start timestamptz;
begin
 perform private.check_keys(p_input,array['event_id','scope']);
 select * into e from private.events where id=(p_input->>'event_id')::uuid;
 perform 1 from private.groups where id=e.group_id for update; perform private.require_member(e.group_id);
 if e.creator_id<>actor or e.series_id is null then raise exception using errcode='42501',message='series_owner_required'; end if;
 if mode is null or mode not in('week','all') then raise exception using errcode='22023',message='invalid_scope'; end if;
 week_start:=date_trunc('week',e.starts_at at time zone 'Asia/Seoul') at time zone 'Asia/Seoul';
 perform private.lock_accounts(array(select p.account_id from private.event_participants p join private.events a on a.id=p.event_id where a.series_id=e.series_id));
 for target in select id from private.events where series_id=e.series_id and not cancelled and starts_at>now()
  and (mode='all' or (starts_at>=week_start and starts_at<week_start+interval '7 days')) order by id loop
  perform api.cancel_event(jsonb_build_object('event_id',target));
 end loop;
 return '{}'::jsonb;
end;
$$;

-- Session input/cancellation changes should also illuminate the group's unread dot.
create function private.touch_session_group() returns trigger
language plpgsql security definer set search_path = '' as $$
begin update private.groups set revision=revision+1 where id=coalesce(new.group_id,old.group_id); return null; end;
$$;
create trigger session_group_changed after insert or update or delete on private.scheduling_sessions for each row execute function private.touch_session_group();
revoke all on function private.touch_session_group() from public,anon,authenticated;
revoke all on function api.update_display_name(jsonb), api.set_group_approval(jsonb), api.my_join_requests(), api.cancel_join_request(jsonb), api.group_join_requests(jsonb), api.review_group_join(jsonb), api.create_event_series(jsonb), api.cancel_event_series(jsonb) from public, anon;
grant execute on function api.update_display_name(jsonb), api.set_group_approval(jsonb), api.my_join_requests(), api.cancel_join_request(jsonb), api.group_join_requests(jsonb), api.review_group_join(jsonb), api.create_event_series(jsonb), api.cancel_event_series(jsonb) to authenticated;
