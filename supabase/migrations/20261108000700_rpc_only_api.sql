-- The production app uses only explicit API functions. Keep other schemas
-- outside the Data API, including any old development tables in public.
alter role authenticator set pgrst.db_schemas = 'api';
notify pgrst, 'reload config';
notify pgrst, 'reload schema';
