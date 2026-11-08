-- Keep existing exposed schemas and add only the explicit RPC boundary.
-- Private tables remain inaccessible through schema privileges and RLS.
do $$
declare current_schemas text;
begin
  select split_part(c,'=',2) into current_schemas
    from pg_roles r, unnest(r.rolconfig) c
    where r.rolname='authenticator' and c like 'pgrst.db_schemas=%';
  current_schemas := coalesce(current_schemas, 'public,graphql_public');
  if not 'api'=any(regexp_split_to_array(current_schemas, '\s*,\s*')) then
    execute format('alter role authenticator set pgrst.db_schemas = %L', current_schemas||',api');
  end if;
end;
$$;
notify pgrst, 'reload config';
notify pgrst, 'reload schema';
