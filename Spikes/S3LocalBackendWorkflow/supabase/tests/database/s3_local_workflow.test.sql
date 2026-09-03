begin;

select plan(6);

select has_schema('private', 'private schema exists');
select has_schema('api', 'api schema exists');
select has_table('private', 's3_workflow_probe', 'migration created the proof table');
select is(
  (select migration_version from private.s3_workflow_probe where singleton),
  '20260827000100',
  'migration version is deterministic'
);
select ok(
  (select seeded from private.s3_workflow_probe where singleton),
  'seed ran after migrations'
);
select is_empty(
  $$
    select table_name
    from information_schema.tables
    where table_schema = 'public'
      and table_name = 's3_workflow_probe'
  $$,
  'the application proof table is not in public'
);

select * from finish();

rollback;
