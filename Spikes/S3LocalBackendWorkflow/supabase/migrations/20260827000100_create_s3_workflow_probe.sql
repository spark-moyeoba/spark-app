create schema if not exists private;
create schema if not exists api;

revoke all on schema private from public, anon, authenticated;
revoke all on schema api from public, anon;
grant usage on schema api to authenticated;

create table private.s3_workflow_probe (
  singleton boolean primary key default true check (singleton),
  migration_version text not null,
  seeded boolean not null default false
);

alter table private.s3_workflow_probe enable row level security;
revoke all on table private.s3_workflow_probe from public, anon, authenticated;

insert into private.s3_workflow_probe (singleton, migration_version)
values (true, '20260827000100');
