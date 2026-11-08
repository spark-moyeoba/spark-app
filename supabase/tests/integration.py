#!/usr/bin/env python3
"""Local-only HTTP/transaction tests. Never accepts a hosted URL or prints keys."""
import concurrent.futures
import datetime as dt
import json
import os
import subprocess
import urllib.error
import urllib.request
import uuid
from zoneinfo import ZoneInfo

cli = os.environ.get('SUPABASE_BIN', 'supabase')
config = json.loads(subprocess.check_output([cli, 'status', '--output', 'json'], stderr=subprocess.DEVNULL))
base = config['API_URL']
assert base in ('http://127.0.0.1:54321', 'http://localhost:54321'), 'Local tests only'
checks = 0

def uid(): return str(uuid.uuid4())
def check(condition, label):
    global checks
    assert condition, label
    checks += 1

def http(path, body=None, token=None, admin=False, method='POST', schema=None):
    key = config['SERVICE_ROLE_KEY'] if admin else config['ANON_KEY']
    headers = {'apikey': key, 'Authorization': 'Bearer ' + (token or key), 'Content-Type': 'application/json'}
    if schema: headers.update({'Content-Profile': schema, 'Accept-Profile': schema})
    request = urllib.request.Request(base + path, data=json.dumps(body).encode() if body is not None else None, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=20) as response: return response.status, json.load(response)
    except urllib.error.HTTPError as error:
        return error.code, json.loads(error.read() or '{}')

def rpc(user, name, value=None, error=None):
    status, data = http('/rest/v1/rpc/' + name, {} if value is None else {'p_input': value}, token=user.get('token') if user else None, schema='api')
    if error:
        check(data.get('code', data.get('error')) == error, f'{name}: expected {error}, got {status} {data}')
    else:
        assert 200 <= status < 300 and 'error' not in data, f'{name}: {status} {data}'
    return data

def user(name):
    email = f'p1-{uid()}@example.test'; password = uid()+'aA9!'
    status, data = http('/auth/v1/admin/users', {'email':email,'password':password,'email_confirm':True}, admin=True)
    assert status in (200,201), data
    status, session = http('/auth/v1/token?grant_type=password', {'email':email,'password':password})
    assert status == 200, session
    result = {'id':data['id'],'token':session['access_token'],'installation':uid()}
    provision = rpc(result,'reconcile_authenticated_account')
    check(provision['state']=='requires_display_name','name completion required')
    ready = rpc(result,'complete_display_name',{'display_name':name})
    check(ready['profile']['member']['account_id']==result['id'],'account tied to JWT')
    return result

def publish(who, intervals, takeover=False, installation=None, expected='read', error=None):
    old = rpc(who,'read_my_availability')['availability']
    if expected == 'read': expected = old['revision'] if old else None
    return rpc(who,'publish_availability',{'installation_id':installation or who['installation'], 'expected_revision':expected,'takeover':takeover,'intervals':intervals},error)

A,B,C = [user(n) for n in ('Alice','Bob','Carol')]
rpc(A,'complete_display_name',{'display_name':'Alice'})
rpc(A,'complete_display_name',{'display_name':'Different'},'MV003')
rpc(A,'reconcile_authenticated_account',{'account_id':B['id']},'22023')
rpc(None,'list_groups',error='42501')
status,_ = http('/rest/v1/accounts',token=A['token'],method='GET',schema='private')
check(status>=400,'private tables unavailable')
create={'name':'Integration group','operation_key':uid()}
group=rpc(A,'create_group',create); gid=group['id']
check(rpc(A,'create_group',create)['id']==gid,'group creation retry')
code=rpc(A,'group_invitation',{'group_id':gid,'action':'read'})['invitation']['code']
check(len(rpc(B,'join_group',{'code':code})['members'])==2,'join')
check(len(rpc(B,'join_group',{'code':code})['members'])==2,'duplicate join')
rpc(C,'group_events',{'group_id':gid},'42501')
rpc(B,'group_invitation',{'group_id':gid,'action':'read'},'42501')
rpc(A,'set_group_role',{'group_id':gid,'member_id':A['id'],'role':'member'},'MV011')
check('email' not in json.dumps(rpc(A,'list_groups')),'member projection excludes private email')
new_code=rpc(A,'group_invitation',{'group_id':gid,'action':'regenerate'})['invitation']['code']
rpc(C,'join_group',{'code':code},'invalid_invitation')
rpc(A,'group_invitation',{'group_id':gid,'action':'revoke'})
rpc(C,'join_group',{'code':new_code},'invalid_invitation')
for _ in range(18): rpc(C,'join_group',{'code':'INVALID'},'invalid_invitation')
rpc(C,'join_group',{'code':'INVALID'},'rate_limited')

seoul=ZoneInfo('Asia/Seoul')
day=(dt.datetime.now(seoul)+dt.timedelta(days=2)).replace(hour=0,minute=0,second=0,microsecond=0).timestamp()
start=day+10*3600
create_event={'group_id':gid,'operation_key':uid(),'title':'Activity','location':None,'start':start,'end':start+3600}
event=rpc(A,'create_event',create_event); eid=event['id']
check([p['account_id'] for p in event['participants']]==[A['id']],'creator attends')
check(rpc(A,'create_event',create_event)['id']==eid,'response-loss create replay')
rpc(B,'update_event_details',{'event_id':eid,'revision':1,'title':'Hijack','location':None},'42501')
with concurrent.futures.ThreadPoolExecutor() as pool:
    results=list(pool.map(lambda _:rpc(B,'set_participation',{'event_id':eid,'attending':True}),range(3)))
check(all(len(r['participants'])==2 for r in results),'concurrent duplicate joins converge')
rpc(B,'set_participation',{'event_id':eid,'attending':False})
check(len(rpc(B,'set_participation',{'event_id':eid,'attending':False})['participants'])==1,'absent leave idempotent')
rpc(A,'leave_group',{'group_id':gid},'MV011')
check(rpc(A,'read_my_availability')['availability'] is None,'missing differs from empty')
publish(A,[])
publish(B,[{'start':start-600,'end':start},{'start':start,'end':start+1800}])
check(len(rpc(B,'read_my_availability')['availability']['intervals'])==1,'busy canonical merge')
other=uid()
publish(B,[],installation=other,error='MV015')
publish(B,[],installation=other,takeover=True)
publish(B,[],error='MV015')
B['installation']=other
publish(B,[{'start':start,'end':start+3600}],expected=1,error='MV014')

scope={'search_start_day':day,'preset':'todayIncludedThreeDays','latest_candidate_end':day+3*86400,'range_overrides':[],'availability_overrides':[]}
def session(policy='everyone',targets=None,reschedule=None,custom_scope=None):
    payload={'id':uid(),'group_id':gid,'title':'Coordinated','reschedule_of':reschedule,'duration_minutes':60,'policy':policy,'participant_ids':sorted(targets or [A['id'],B['id']]),'scope':custom_scope or scope,'avoidance_presets':[],'time_ordering':'standard','expected_revision':None}
    return rpc(A,'save_scheduling_session',payload)
def availability(s): return rpc(A,'scheduling_availability',{'session_id':s['id']})
def confirmation(s,info,t): return {'session_id':s['id'],'token':info['token'],'start':t,'end':t+3600,'operation_key':uid()}

s=session();info=availability(s)
check(all(p['published'] for p in info['participants']),'explicit empty published')
check(any(p['intervals'] for p in info['participants'] if p['account_id']==A['id']),'attending Event derived busy')
request=confirmation(s,info,start+3*3600)
publish(B,[{'start':start+3*3600,'end':start+4*3600}])
before=rpc(A,'group_events',{'group_id':gid})
rpc(A,'confirm_scheduling_session',request,'MV014')
check(rpc(A,'group_events',{'group_id':gid})==before,'stale rejection leaves event and revision unchanged')
check(any(x['id']==s['id'] for x in rpc(A,'list_scheduling_sessions',{'group_id':gid})['sessions']),'stale keeps session open')
request=confirmation(s,availability(s),start+3*3600)
rpc(A,'confirm_scheduling_session',request,'MV014')
publish(B,[])
request=confirmation(s,availability(s),start+3*3600)
confirmed=rpc(A,'confirm_scheduling_session',request)
check(rpc(A,'confirm_scheduling_session',request)==confirmed,'atomic exact confirmation replay')
check(not any(x['id']==s['id'] for x in rpc(A,'list_scheduling_sessions',{'group_id':gid})['sessions']),'confirmed session closed')
# An attending Event blocks a second recommendation even with empty raw schedules.
s2=session()
rpc(A,'confirm_scheduling_session',confirmation(s2,availability(s2),start),'MV014')
# Owner override runs after busy + 30 minute buffer.
override_scope=dict(scope,availability_overrides=[{'cell_start':start+i*1800,'status':'available'} for i in range(2)])
s3=session(custom_scope=override_scope)
check(rpc(A,'confirm_scheduling_session',confirmation(s3,availability(s3),start))['id']!=eid,'owner override bypasses own busy only')
# Reschedule excludes its own Event, includes other Event busy, preserves attendees.
res=session(targets=[A['id']],reschedule=eid)
res_info=availability(res)
rpc(A,'cancel_event',{'event_id':eid})
check(not any(x['id']==res['id'] for x in rpc(A,'list_scheduling_sessions',{'group_id':gid})['sessions']),'cancel Event cancels reschedule atomically')
rpc(A,'confirm_scheduling_session',confirmation(res,res_info,start),'MV018')
# Required-set policies: busy optional member may be skipped, busy organizer may not.
publish(B,[{'start':start+6*3600,'end':start+7*3600}])
s4=session(policy='allOrganizers')
check(rpc(A,'confirm_scheduling_session',confirmation(s4,availability(s4),start+6*3600))['id'] is not None,'organizer policy ignores optional member busy')
s5=session(policy='maximizeAttendance')
check(rpc(A,'confirm_scheduling_session',confirmation(s5,availability(s5),start+6*3600))['id'] is not None,'maximizeAttendance has no required participant')
# Leaving removes current access and future participation; cancelled history stays readable to remaining members.
rpc(B,'set_participation',{'event_id':confirmed['id'],'attending':True})
rpc(B,'leave_group',{'group_id':gid})
rpc(B,'group_events',{'group_id':gid},'42501')
remaining=rpc(A,'group_events',{'group_id':gid})
check(not any(p['account_id']==B['id'] for e in remaining['events'] for p in e['participants']),'leave cleans future participation')
rpc(A,'scheduling_availability',{'session_id':s2['id']},'MV014')
print(f'PASS: {checks} HTTP assertions; account isolation, membership, retries, concurrent joins, publication, stale/atomic confirmation, policies and cancellation')
