create table private.groups (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(name) between 1 and 120),
  revision bigint not null default 1,
  creator_id uuid not null references private.accounts(id),
  operation_key uuid not null,
  unique (creator_id, operation_key)
);
create table private.memberships (
  group_id uuid not null references private.groups(id),
  account_id uuid not null references private.accounts(id),
  role text not null check (role in ('organizer', 'member')),
  primary key (group_id, account_id)
);
create index memberships_account on private.memberships(account_id, group_id);
create table private.invite_codes (
  group_id uuid primary key references private.groups(id),
  code text not null unique,
  expires_at timestamptz not null
);
create table private.join_attempts (
  account_id uuid primary key references private.accounts(id),
  window_start timestamptz not null,
  attempts integer not null
);
alter table private.groups enable row level security;
alter table private.memberships enable row level security;
alter table private.invite_codes enable row level security;
alter table private.join_attempts enable row level security;
revoke all on all tables in schema private from public, anon, authenticated;

create function private.require_member(group_id uuid, organizer boolean default false) returns uuid
language plpgsql stable set search_path = '' as $$
declare actor uuid := private.actor();
begin
  if not exists (select 1 from private.memberships m where m.group_id = require_member.group_id
    and m.account_id = actor and (not organizer or m.role = 'organizer')) then
    raise exception using errcode='42501', message='group_access_denied';
  end if;
  return actor;
end;
$$;

create function private.group_result(group_id uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', g.id, 'name', g.name, 'revision', g.revision,
    'members', coalesce((select jsonb_agg(jsonb_build_object('account_id', a.id,
      'display_name', a.display_name, 'role', m.role) order by a.id)
      from private.memberships m join private.accounts a on a.id = m.account_id
      where m.group_id = g.id), '[]'::jsonb)) from private.groups g where g.id = group_id;
$$;

create function api.list_groups() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('groups', coalesce(jsonb_agg(private.group_result(m.group_id) order by m.group_id), '[]'::jsonb))
  from private.memberships m where m.account_id = private.actor();
$$;

create function api.create_group(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := private.actor(); requested_name text; op uuid; gid uuid; old_name text;
begin
  perform private.check_keys(p_input, array['name', 'operation_key']);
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
  insert into private.groups(name, creator_id, operation_key) values(requested_name, actor, op) returning id into gid;
  insert into private.memberships values(gid, actor, 'organizer');
  insert into private.invite_codes values(gid, upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12)), now()+interval '7 days');
  return private.group_result(gid);
end;
$$;

create function api.group_invitation(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare gid uuid := (p_input->>'group_id')::uuid; action text := p_input->>'action'; result jsonb;
begin
  perform private.check_keys(p_input, array['group_id', 'action']);
  perform 1 from private.groups where id=gid for update;
  perform private.require_member(gid, true);
  if action = 'regenerate' then
    insert into private.invite_codes values(gid, upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12)), now()+interval '7 days')
      on conflict(group_id) do update set code=excluded.code, expires_at=excluded.expires_at;
  elsif action = 'revoke' then delete from private.invite_codes where group_id=gid;
  elsif action is distinct from 'read' then raise exception using errcode='22023', message='invalid_action'; end if;
  select jsonb_build_object('code', code, 'expires_at', extract(epoch from expires_at)) into result from private.invite_codes where group_id=gid and expires_at>now();
  return jsonb_build_object('invitation', result);
end;
$$;

create function api.join_group(p_input jsonb) returns jsonb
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
  insert into private.memberships values(gid, actor, 'member') on conflict do nothing;
  get diagnostics changed = row_count;
  if changed>0 then update private.groups set revision=revision+1 where id=gid; end if;
  return private.group_result(gid);
end;
$$;

create function api.set_group_role(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare gid uuid := (p_input->>'group_id')::uuid; target uuid := (p_input->>'member_id')::uuid; new_role text := p_input->>'role'; old_role text;
begin
  perform private.check_keys(p_input, array['group_id', 'member_id', 'role']);
  perform 1 from private.groups where id=gid for update;
  perform private.require_member(gid, true);
  if new_role is null or new_role not in ('organizer', 'member') then raise exception using errcode='22023', message='invalid_role'; end if;
  select role into old_role from private.memberships where group_id=gid and account_id=target;
  if not found then raise exception using errcode='42501', message='member_not_found'; end if;
  if old_role='organizer' and new_role='member' and (select count(*) from private.memberships where group_id=gid and role='organizer')=1 then
    raise exception using errcode='MV011', message='last_organizer';
  end if;
  if old_role<>new_role then
    update private.memberships set role=new_role where group_id=gid and account_id=target;
    update private.groups set revision=revision+1 where id=gid;
  end if;
  return private.group_result(gid);
end;
$$;
revoke all on all functions in schema private from public, anon, authenticated;
revoke all on all functions in schema api from public, anon;
grant execute on function api.list_groups(), api.create_group(jsonb), api.group_invitation(jsonb), api.join_group(jsonb), api.set_group_role(jsonb) to authenticated;
