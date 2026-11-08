-- Execute after the migration inside BEGIN ... ROLLBACK. Creates only ephemeral
-- test identities; never reads or changes real users' groups or schedules.
do $$
declare a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); c uuid:=gen_random_uuid();
 gid uuid; code text; value jsonb; request jsonb; first_id uuid; sid uuid; starts timestamptz;
 before_count bigint; before_revision bigint;
begin
 insert into auth.users(id,is_anonymous) values(a,false),(b,false),(c,false);
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform api.reconcile_authenticated_account(jsonb_build_object('initial_display_name','Feedback A'));
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform api.reconcile_authenticated_account(jsonb_build_object('initial_display_name','Feedback B'));
 perform set_config('request.jwt.claim.sub',c::text,true);
 perform api.reconcile_authenticated_account(jsonb_build_object('initial_display_name','Feedback C'));
 perform set_config('request.jwt.claim.sub',a::text,true);
 value:=api.create_group(jsonb_build_object('name','Disposable feedback test','operation_key',gen_random_uuid(),'requires_approval',true));
 gid:=(value->>'id')::uuid;
 assert (value->>'requires_approval')::boolean, 'approval option persisted';
 code:=api.group_invitation(jsonb_build_object('group_id',gid,'action','read'))->'invitation'->>'code';
 perform set_config('request.jwt.claim.sub',b::text,true);
 value:=api.join_group(jsonb_build_object('code',code));
 assert value->>'state'='pending','join must wait';
 assert not exists(select 1 from private.memberships where group_id=gid and account_id=b),'pending is not member';
 assert jsonb_array_length(api.my_join_requests()->'requests')=1,'request visible only to applicant';
 begin perform api.group_events(jsonb_build_object('group_id',gid)); raise exception 'pending read allowed'; exception when sqlstate '42501' then null; end;
 begin perform api.review_group_join(jsonb_build_object('group_id',gid,'account_id',b,'approve',true)); raise exception 'self approve allowed'; exception when sqlstate '42501' then null; end;
 perform set_config('request.jwt.claim.sub',c::text,true);
 assert jsonb_array_length(api.my_join_requests()->'requests')=0,'other applicant isolation';
 perform set_config('request.jwt.claim.sub',a::text,true);
 assert jsonb_array_length(api.group_join_requests(jsonb_build_object('group_id',gid))->'requests')=1,'organizer pending list';
 perform api.review_group_join(jsonb_build_object('group_id',gid,'account_id',b,'approve',false));
 assert (select status from private.group_join_requests where group_id=gid and account_id=b)='rejected','rejection recorded';
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform api.join_group(jsonb_build_object('code',code));
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform api.review_group_join(jsonb_build_object('group_id',gid,'account_id',b,'approve',true));
 assert exists(select 1 from private.memberships where group_id=gid and account_id=b),'approved member';
 assert not exists(select 1 from private.group_join_requests where group_id=gid and account_id=b),'approved request cleared';
 perform set_config('request.jwt.claim.sub',b::text,true);
 value:=api.group_events(jsonb_build_object('group_id',gid));
 begin perform api.set_group_approval(jsonb_build_object('group_id',gid,'requires_approval',false)); raise exception 'member approval setting allowed'; exception when sqlstate '42501' then null; end;
 select revision into before_revision from private.groups where id=gid;
 value:=api.update_display_name(jsonb_build_object('display_name','새 이름'));
 assert value->'profile'->'member'->>'display_name'='새 이름','name update';
 assert (select display_name from private.accounts where id=a)='Feedback A','other account name untouched';
 assert (select revision from private.groups where id=gid)>before_revision,'name change marks group';
 perform set_config('request.jwt.claim.sub',a::text,true);
 starts:=(date_trunc('week',now() at time zone 'Asia/Seoul')+interval '8 days 19 hours') at time zone 'Asia/Seoul';
 request:=jsonb_build_object('group_id',gid,'operation_key',gen_random_uuid(),'title','화목 주짓수','location',null,'occurrences',jsonb_build_array(
  jsonb_build_object('start',extract(epoch from starts),'end',extract(epoch from starts+interval '1 hour')),
  jsonb_build_object('start',extract(epoch from starts+interval '2 days'),'end',extract(epoch from starts+interval '2 days 1 hour')),
  jsonb_build_object('start',extract(epoch from starts+interval '7 days'),'end',extract(epoch from starts+interval '7 days 1 hour'))));
 value:=api.create_event_series(request);
 assert jsonb_array_length(value->'events')=3,'series creates three occurrences';
 first_id:=(value->'events'->0->>'id')::uuid; sid:=(value->'events'->0->>'series_id')::uuid;
 assert value=api.create_event_series(request),'retry does not duplicate';
 assert (select count(*) from private.event_participants where event_id in(select id from private.events where series_id=sid))=3,'creator attends all';
 select count(*) into before_count from private.events where group_id=gid;
 begin
  perform api.create_event_series(jsonb_set(jsonb_set(request,'{operation_key}',to_jsonb(gen_random_uuid())),'{occurrences,2,start}',to_jsonb(extract(epoch from now()-interval '1 day'))));
  raise exception 'invalid batch accepted';
 exception when sqlstate 'MV012' then null; end;
 assert (select count(*) from private.events where group_id=gid)=before_count,'bad batch rolls back all occurrences';
 perform set_config('request.jwt.claim.sub',b::text,true);
 begin perform api.cancel_event_series(jsonb_build_object('event_id',first_id,'scope','all')); raise exception 'other owner cancellation allowed'; exception when sqlstate '42501' then null; end;
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform api.cancel_event_series(jsonb_build_object('event_id',first_id,'scope','week'));
 assert (select count(*) from private.events where series_id=sid and cancelled)=2,'week cancellation bounded';
 perform api.cancel_event_series(jsonb_build_object('event_id',first_id,'scope','all'));
 assert (select count(*) from private.events where series_id=sid and cancelled)=3,'all future cancellation';
 perform set_config('request.jwt.claim.sub',c::text,true); perform api.join_group(jsonb_build_object('code',code));
 delete from auth.users where id=c;
 assert not exists(select 1 from private.group_join_requests where account_id=c),'deleted applicant cleaned';
 delete from auth.users where id=a;
 assert not exists(select 1 from private.event_series where creator_id=a),'deleted creator series cleaned';
 assert exists(select 1 from private.memberships where group_id=gid and account_id=b and role='organizer'),'existing ownership succession preserved';
 assert not has_function_privilege('anon','api.create_event_series(jsonb)','EXECUTE'),'anonymous series execution denied';
 assert not has_function_privilege('anon','api.review_group_join(jsonb)','EXECUTE'),'anonymous approval denied';
 assert has_function_privilege('authenticated','api.update_display_name(jsonb)','EXECUTE'),'authenticated name update granted';
end;
$$;
select 'beta feedback DB checks passed; rolling back all changes' as result;
