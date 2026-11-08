#!/usr/bin/env python3
"""Focused deletion checks; creates/deletes disposable accounts on local DB only."""
import datetime as dt
import json, os, subprocess, urllib.request, urllib.error, uuid
from zoneinfo import ZoneInfo
cli = os.environ.get('SUPABASE_BIN', 'supabase')
cfg = json.loads(subprocess.check_output([cli, 'status', '-o', 'json'], stderr=subprocess.DEVNULL))
base = cfg['API_URL']
assert base in ('http://127.0.0.1:54321', 'http://localhost:54321'), 'Local tests only'
checks = 0

def check(value, message):
    global checks
    assert value, message
    checks += 1

def http(path, body=None, token=None, admin=False, method='POST', schema=False):
    key = cfg['SERVICE_ROLE_KEY'] if admin else cfg['ANON_KEY']
    headers = {'apikey': key, 'Authorization': 'Bearer '+(token or key), 'Content-Type': 'application/json'}
    if schema: headers.update({'Content-Profile':'api', 'Accept-Profile':'api'})
    request = urllib.request.Request(base+path, data=None if body is None else json.dumps(body).encode(), headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=20) as r: return r.status, json.loads(r.read() or '{}')
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or '{}')

def rpc(u, name, data=None):
    status, result = http('/rest/v1/rpc/'+name, {} if data is None else {'p_input':data}, token=u['token'], schema=True)
    assert status==200 and 'error' not in result, (name,status,result)
    return result

def user(name):
    email = f'delete-{uuid.uuid4()}@example.test'; password = str(uuid.uuid4())+'aA1!'
    status, u = http('/auth/v1/admin/users', {'email':email,'password':password,'email_confirm':True},admin=True)
    assert status in (200,201)
    status, auth = http('/auth/v1/token?grant_type=password', {'email':email,'password':password})
    assert status==200
    u = {'id':u['id'],'token':auth['access_token']}
    rpc(u,'reconcile_authenticated_account'); rpc(u,'complete_display_name',{'display_name':name})
    return u

def sql(query):
    result=subprocess.run(['docker','exec','-i','supabase_db_moyeoba-p1','psql','-U','postgres','-d','postgres','-X','-A','-t','-v','ON_ERROR_STOP=1'],input=query,text=True,capture_output=True)
    assert result.returncode==0, result.stderr
    return result.stdout.strip()

A,B,C = [user(n) for n in ('Delete Alice','Keep Bob','Isolated Carol')]
G=rpc(A,'create_group',{'name':'Alice private group title','operation_key':str(uuid.uuid4())})
gid=G['id']
code=rpc(A,'group_invitation',{'group_id':gid,'action':'read'})['invitation']['code']
rpc(B,'join_group',{'code':code})
solo=rpc(A,'create_group',{'name':'Solo','operation_key':str(uuid.uuid4())})['id']
isolated=rpc(C,'create_group',{'name':'Untouched','operation_key':str(uuid.uuid4())})
day=(dt.datetime.now(ZoneInfo('Asia/Seoul'))+dt.timedelta(days=2)).replace(hour=10,minute=0,second=0,microsecond=0).timestamp()
def event(u,title):
    return rpc(u,'create_event',{'group_id':gid,'title':title,'location':None,'start':day,'end':day+3600,'operation_key':str(uuid.uuid4())})
ae=event(A,'Alice authored'); be=event(B,'Bob authored')
rpc(B,'set_participation',{'event_id':ae['id'],'attending':True})
rpc(A,'set_participation',{'event_id':be['id'],'attending':True})
rpc(A,'publish_availability',{'installation_id':str(uuid.uuid4()),'expected_revision':None,'takeover':False,'intervals':[]})
sid=str(uuid.uuid4())
session={'id':sid,'group_id':gid,'title':'Bob coordination','reschedule_of':None,'duration_minutes':60,'policy':'everyone','participant_ids':[B['id'],A['id'].upper()],'scope':{'search_start_day':day-36000,'preset':'todayIncludedThreeDays','latest_candidate_end':day+86400,'range_overrides':[],'availability_overrides':[]},'avoidance_presets':[],'time_ordering':'standard','expected_revision':None}
rpc(B,'save_scheduling_session',session)
# Ordinary users have no direct cleanup RPC and cannot call admin deletion.
status,_=http('/rest/v1/rpc/erase_deleted_account',{},token=B['token'],schema=True)
check(status>=400,'private cleanup unavailable to users')
status,_=http('/auth/v1/admin/users/'+A['id'],token=B['token'],method='DELETE')
check(status>=400,'cannot delete another account with a user token')
# Transaction rollback must restore Auth and all app data together.
check(sql(f"begin; delete from auth.users where id='{A['id']}'; rollback; select count(*) from private.accounts where id='{A['id']}';").endswith('1'),'cleanup rollback restores account')
check(len(rpc(B,'group_events',{'group_id':gid})['events'])==2,'rollback restores activities')
status,_=http('/auth/v1/admin/users/'+A['id'],admin=True,method='DELETE')
check(status==200,'Auth admin deletion succeeds with FK cleanup')
g=rpc(B,'list_groups')['groups'][0]
check(g['id']==gid and g['name']=='모임','shared group survives without creator title')
check(g['members']==[{'account_id':B['id'],'display_name':'Keep Bob','role':'organizer'}],'last organizer transfers and identity removed')
events=rpc(B,'group_events',{'group_id':gid})['events']
check(len(events)==1 and events[0]['id']==be['id'],'other authored event preserved')
check([x['account_id'] for x in events[0]['participants']]==[B['id']],'deleted participation removed')
check(rpc(B,'group_invitation',{'group_id':gid,'action':'read'})['invitation'] is None,'shared invitation revoked')
check(rpc(C,'list_groups')['groups']==[isolated],'unrelated group untouched')
check(sql(f"select count(*) from private.groups where id='{solo}';")=='0','empty group removed')
check(sql(f"select status from private.scheduling_sessions where id='{sid}';")=='cancelled','affected coordination cancelled')
check(A['id'].lower() not in sql("select coalesce(jsonb_agg(to_jsonb(s))::text,'') from private.scheduling_sessions s;").lower(),'session no longer contains deleted identity')
for table,col in [('accounts','id'),('account_profiles','account_id'),('availability','account_id'),('memberships','account_id'),('event_participants','account_id'),('join_attempts','account_id')]:
    check(sql(f"select count(*) from private.{table} where {col}='{A['id']}';")=='0',table+' cleared')
status,data=http('/rest/v1/rpc/list_groups',{},token=A['token'],schema=True)
check(status>=400,'old JWT no longer permits app access')
# Edge boundary: unauthenticated, forged identity and non-Apple identities cannot delete.
status,_=http('/functions/v1/delete-account',method='GET')
check(status==405,'edge rejects wrong method')
status,_=http('/functions/v1/delete-account',{'authorization_code':'invalid','nonce':'1234567890123456'},token='forged')
check(status==401,'edge verifies caller token with Auth')
status,_=http('/functions/v1/delete-account',{'authorization_code':'invalid','nonce':'1234567890123456','account_id':B['id']},token=B['token'])
check(status==400,'edge refuses user-selected deletion target')
status,_=http('/functions/v1/delete-account',{'authorization_code':'invalid','nonce':'1234567890123456'},token=B['token'])
check(status==403,'edge requires current Apple identity before revocation or deletion')

# Clean the disposable survivors as well.
for u in [B,C]:
    status,_=http('/auth/v1/admin/users/'+u['id'],admin=True,method='DELETE')
    check(status==200,'test account cleanup')
print(f'PASS: {checks} account deletion checks')
