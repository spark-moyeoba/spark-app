#!/usr/bin/env python3
"""Deterministic local-only race: group commits while deletion waits on owner."""
import os, subprocess, time, uuid, sys
container='supabase_db_moyeoba-p1'
cmd=['docker','exec','-i',container,'psql','-U','postgres','-d','postgres','-X','-q','-A','-t','-v','ON_ERROR_STOP=1']
def sql(query):
    result=subprocess.run(cmd,input=query,text=True,capture_output=True,timeout=20)
    assert result.returncode==0,result.stderr
    return result.stdout.strip()
a,g=str(uuid.uuid4()),str(uuid.uuid4())
creator=deletion=None
try:
    sql(f"insert into auth.users(id) values('{a}'); insert into private.accounts(id,display_name) values('{a}','Race fixture');")
    creator=subprocess.Popen(cmd,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
    creator.stdin.write(f"begin; do $$ begin perform 1 from private.accounts where id='{a}' for update; end $$; insert into private.groups(id,name,creator_id,operation_key) values('{g}','Concurrent group','{a}',gen_random_uuid()); insert into private.memberships values('{g}','{a}','organizer'); select 'ready';\n")
    creator.stdin.flush()
    assert creator.stdout.readline().strip()=='ready'
    deletion=subprocess.Popen(cmd,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
    deletion.stdin.write(f"set application_name='moyeoba-deletion-race'; delete from auth.users where id='{a}';\n")
    deletion.stdin.flush()
    deadline=time.monotonic()+10
    while sql("select count(*) from pg_stat_activity where application_name='moyeoba-deletion-race' and wait_event_type='Lock';")!='1':
        assert time.monotonic()<deadline,'deletion did not reach account lock'
        time.sleep(0.05)
    _,err=creator.communicate('commit;\n\\q\n',timeout=20)
    assert creator.returncode==0,err
    _,err=deletion.communicate('\\q\n',timeout=20)
    assert deletion.returncode==0,err
    count=sql(f"select count(*) from private.groups where id='{g}';")
    if '--expect-old-bug' in sys.argv:
        assert count=='1','old race did not reproduce'
        print('REPRODUCED: concurrent group was left behind by migration 008.')
    else:
        assert count=='0','concurrent empty group remained after owner deletion'
        assert sql(f"select count(*) from auth.users where id='{a}';")=='0'
        print('PASS: concurrent group creation and account deletion leave no orphan.')
finally:
    for p in [creator,deletion]:
        if p and p.poll() is None:
            p.kill();p.wait()
    sql(f"delete from private.memberships where group_id='{g}'; delete from private.groups where id='{g}'; delete from private.accounts where id='{a}'; delete from auth.users where id='{a}';")
