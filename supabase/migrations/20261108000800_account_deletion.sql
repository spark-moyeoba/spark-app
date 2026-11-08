-- Deletion is invoked by Supabase Auth admin only. No client can select another
-- account or invoke the cleanup directly. App rows disappear with auth.users in
-- the same transaction; failed cleanup leaves the complete account intact.
alter table private.groups alter column creator_id drop not null;

create function private.erase_deleted_account() returns trigger
language plpgsql security definer set search_path = '' as $$
declare target uuid := old.id; gid uuid; affected uuid[]; owned_events uuid[];
begin
  if not exists(select 1 from private.accounts where id=target) then return old; end if;
  -- Use the same group -> account lock order as activity commands. A concurrent
  -- new membership outside this set is protected by its account FK: deletion
  -- then either includes it or rolls back, never leaves an orphan.
  select coalesce(array_agg(g.id order by g.id),array[]::uuid[]) into affected
  from private.groups g where g.creator_id=target
    or exists(select 1 from private.memberships m where m.group_id=g.id and m.account_id=target)
    or exists(select 1 from private.events e where e.group_id=g.id and (e.creator_id=target
      or exists(select 1 from private.event_participants p where p.event_id=e.id and p.account_id=target)))
    or exists(select 1 from private.scheduling_sessions s where s.group_id=g.id and
      (s.creator_id=target or target=any(private.session_targets(s.input->'participant_ids'))));
  perform 1 from private.groups where id=any(affected) order by id for update;
  perform private.lock_accounts(array(select id from private.accounts where id=target
    or id in (select p.account_id from private.event_participants p join private.events e on e.id=p.event_id where e.creator_id=target)));
  select coalesce(array_agg(id),array[]::uuid[]) into owned_events from private.events where creator_id=target;

  -- Remove owned content, including cached idempotent responses. Other owners'
  -- sessions keep their input with the deleted target removed, and require a
  -- new coordination instead of silently accepting a changed attendance set.
  delete from private.scheduling_sessions where creator_id=target
    or reschedule_of=any(owned_events) or confirmed_event_id=any(owned_events);
  update private.scheduling_sessions set
    input=jsonb_set(input,'{participant_ids}',(select jsonb_agg(x) from jsonb_array_elements(input->'participant_ids') x where (x#>>'{}')::uuid<>target)),
    status=case when status='coordinating' then 'cancelled' else status end,
    revision=revision+1, confirmation_request=null, confirmation_result=null
    where target=any(private.session_targets(input->'participant_ids'));
  -- Cached event projections may also mention a participant who joined after
  -- the session target was saved. Clear those responses rather than retain PII.
  update private.scheduling_sessions set confirmation_request=null, confirmation_result=null
    where confirmation_result is not null and confirmation_result::text like '%'||target::text||'%';
  update private.accounts set busy_revision=busy_revision+1 where id in
    (select account_id from private.event_participants where event_id=any(owned_events));
  update private.events set revision=revision+1 where id in
    (select event_id from private.event_participants where account_id=target);
  delete from private.event_participants where account_id=target or event_id=any(owned_events);
  delete from private.events where id=any(owned_events);
  delete from private.memberships where account_id=target;
  -- A group is shared space. Remove the creator link and its original title,
  -- retaining other members and their independently authored activities.
  update private.groups set creator_id=null, name='모임' where creator_id=target;
  foreach gid in array affected loop
    if exists(select 1 from private.memberships where group_id=gid) then
      if not exists(select 1 from private.memberships where group_id=gid and role='organizer') then
        update private.memberships set role='organizer' where group_id=gid and account_id=(
          select account_id from private.memberships where group_id=gid order by account_id limit 1);
      end if;
      update private.groups set revision=revision+1 where id=gid;
      delete from private.invite_codes where group_id=gid;
    else
      delete from private.scheduling_sessions where group_id=gid;
      delete from private.event_participants where event_id in (select id from private.events where group_id=gid);
      delete from private.events where group_id=gid;
      delete from private.invite_codes where group_id=gid;
      delete from private.groups where id=gid;
    end if;
  end loop;
  delete from private.availability where account_id=target;
  delete from private.join_attempts where account_id=target;
  delete from private.account_profiles where account_id=target;
  delete from private.accounts where id=target;
  return old;
end;
$$;
revoke all on function private.erase_deleted_account() from public, anon, authenticated;
create trigger moyeoba_erase_account before delete on auth.users
  for each row execute function private.erase_deleted_account();
