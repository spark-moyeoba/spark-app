-- The beta's public username endpoint uses Auth admin creation so only its
-- reserved identities are confirmed. Keep normal email verification enabled.
-- A small global hourly budget bounds account creation without collecting IPs.
create table private.username_signup_budget (
  bucket timestamptz primary key,
  attempts integer not null check (attempts between 1 and 30)
);

create function api.claim_username_signup() returns boolean
language plpgsql security definer set search_path = '' as $$
declare accepted boolean := false;
begin
  delete from private.username_signup_budget where bucket < now() - interval '1 day';
  insert into private.username_signup_budget as budget(bucket, attempts)
    values (date_trunc('hour', now()), 1)
    on conflict (bucket) do update set attempts = budget.attempts + 1
      where budget.attempts < 30
    returning true into accepted;
  return coalesce(accepted, false);
end;
$$;
revoke all on function api.claim_username_signup() from public, anon, authenticated;
grant usage on schema api to service_role;
grant execute on function api.claim_username_signup() to service_role;
