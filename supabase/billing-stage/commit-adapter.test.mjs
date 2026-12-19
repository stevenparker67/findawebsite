import test from 'node:test';
import assert from 'node:assert/strict';
import {buildSandboxCommitEvent} from './commit-adapter.mjs';
const dummy='not-a-real-secret';
const url='https://example.invalid';
const row={livemode:false,event_id:'evt_stage',kind:'checkout'};
test('sandbox adapter sends normalized input to service-only RPC',async()=>{
  const commit=buildSandboxCommitEvent({supabaseUrl:url,serviceRoleKey:dummy,fetchImpl:async(u,opts)=>{
    assert.equal(u,url+'/rest/v1/rpc/record_billing_stage_event');
    assert.equal(opts.method,'POST');assert.equal(opts.redirect,'error');
    assert.equal(opts.headers.apikey,dummy);assert.equal(opts.headers.authorization,'Bearer '+dummy);
    assert.deepEqual(JSON.parse(opts.body),{p_row:row});
    return Response.json({outcome:'stored'});
  }});
  assert.deepEqual(await commit(row),{outcome:'stored'});
});
test('live events never reach the sandbox database',async()=>{
  let sent=false;
  const commit=buildSandboxCommitEvent({supabaseUrl:url,serviceRoleKey:dummy,fetchImpl:async()=>{sent=true}});
  await assert.rejects(()=>commit({...row,livemode:true}));assert.equal(sent,false);
});
test('RPC rejection and malformed responses do not acknowledge an event',async()=>{
  for(const response of [Response.json({outcome:'stored'},{status:403}),Response.json({outcome:'unexpected'})]){
    const commit=buildSandboxCommitEvent({supabaseUrl:url,serviceRoleKey:dummy,fetchImpl:async()=>response});
    await assert.rejects(()=>commit(row));
  }
});
test('duplicate and durable conflict outcomes preserved',async()=>{
  for(const outcome of ['duplicate','conflict']){
    const commit=buildSandboxCommitEvent({supabaseUrl:url,serviceRoleKey:dummy,
      fetchImpl:async()=>Response.json({outcome})});
    assert.deepEqual(await commit(row),{outcome});
  }
});
test('rejects insecure or malformed configuration',()=>{
  for(const supabaseUrl of ['http://example.invalid','https://example.invalid/path','https://user@example.invalid','https://example.invalid?x=1']){
    assert.throws(()=>buildSandboxCommitEvent({supabaseUrl,serviceRoleKey:dummy}));
  }
  assert.throws(()=>buildSandboxCommitEvent({supabaseUrl:url,serviceRoleKey:''}));
});
