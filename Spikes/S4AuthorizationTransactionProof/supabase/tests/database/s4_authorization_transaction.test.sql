begin;

select plan(27);

select has_schema('private', 'private schema exists');
select has_schema('api', 'api schema exists');
select has_table('private', 's4_groups', 'private group base table exists');
select has_table('private', 's4_memberships', 'private membership base table exists');
select has_table('private', 's4_reservations', 'private reservation base table exists');
select has_table('private', 's4_test_clock', 'private fixed-clock table exists');

select ok(
  (select relrowsecurity from pg_class where oid = 'private.s4_groups'::regclass),
  'group base table has RLS enabled'
);
select ok(
  (select relrowsecurity from pg_class where oid = 'private.s4_memberships'::regclass),
  'membership base table has RLS enabled'
);
select ok(
  (select relrowsecurity from pg_class where oid = 'private.s4_reservations'::regclass),
  'reservation base table has RLS enabled'
);
select ok(
  (select relrowsecurity from pg_class where oid = 'private.s4_reservation_attempt_effects'::regclass),
  'reservation side-effect table has RLS enabled'
);
select ok(
  (select relrowsecurity from pg_class where oid = 'private.s4_test_clock'::regclass),
  'test-clock table has RLS enabled'
);

select ok(
  'security_invoker=true' = any (
    select unnest(reloptions)
    from pg_class
    where oid = 'api.s4_group_projection'::regclass
  ),
  'group projection is a security-invoker view'
);
select ok(
  'security_invoker=true' = any (
    select unnest(reloptions)
    from pg_class
    where oid = 'api.s4_reservation_projection'::regclass
  ),
  'reservation projection is a security-invoker view'
);

select ok(has_table_privilege('authenticated', 'api.s4_group_projection', 'SELECT'), 'authenticated can read the projection surface');
select ok(not has_table_privilege('anon', 'api.s4_group_projection', 'SELECT'), 'anon cannot read the projection surface');
select ok(not has_table_privilege('authenticated', 'private.s4_groups', 'INSERT'), 'authenticated cannot insert a private group');
select ok(not has_table_privilege('authenticated', 'private.s4_groups', 'UPDATE'), 'authenticated cannot update a private group');
select ok(not has_table_privilege('authenticated', 'private.s4_groups', 'DELETE'), 'authenticated cannot delete a private group');
select ok(not has_table_privilege('authenticated', 'private.s4_reservations', 'INSERT'), 'authenticated cannot insert a private reservation');

select ok(has_function_privilege('authenticated', 'api.s4_reserve_slot(uuid,uuid)', 'EXECUTE'), 'authenticated can execute the scoped mutation RPC');
select ok(not has_function_privilege('anon', 'api.s4_reserve_slot(uuid,uuid)', 'EXECUTE'), 'anon cannot execute the mutation RPC');
select ok(not has_function_privilege('authenticated', 'api.s4_set_test_clock(timestamptz)', 'EXECUTE'), 'authenticated cannot control the test clock');
select ok(not has_function_privilege('anon', 'api.s4_set_test_clock(timestamptz)', 'EXECUTE'), 'anon cannot control the test clock');
select ok(has_function_privilege('service_role', 'api.s4_set_test_clock(timestamptz)', 'EXECUTE'), 'service role can control the disposable test clock');
select is(
  (
    select count(*)
    from pg_proc as function
    join pg_namespace as namespace on namespace.oid = function.pronamespace
    where namespace.nspname in ('api', 'private')
      and function.proname in (
        's4_effective_now',
        's4_reserve_slot',
        's4_set_test_clock',
        's4_test_cleanup',
        's4_test_setup'
      )
      and function.prosecdef
      and 'search_path=""' = any (function.proconfig)
  ),
  5::bigint,
  'all privileged proof functions are security-definer with an empty search path'
);

select is(
  private.s4_effective_now(),
  '2026-08-27T00:00:00Z'::timestamptz,
  'the logical clock starts at a deterministic fixed instant'
);
select is_empty(
  $$
    select table_name
    from information_schema.tables
    where table_schema = 'public'
      and table_name like 's4_%'
  $$,
  'the proof creates no application tables in public'
);

select * from finish();

rollback;
