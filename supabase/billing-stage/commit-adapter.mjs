// Sandbox-only database adapter. Keep the service-role JWT in server-side secrets.
// Production billing data is never touched by this endpoint.
export function buildSandboxCommitEvent({supabaseUrl,serviceRoleKey,fetchImpl=fetch}){
  const url=new URL(supabaseUrl);
  if(url.protocol!=='https:'||url.username||url.password||url.search||url.hash||
     (url.pathname!=='/'&&url.pathname!=='')||!serviceRoleKey||typeof fetchImpl!=='function'){
    throw new Error('Invalid sandbox database configuration');
  }
  const endpoint=new URL('/rest/v1/rpc/record_billing_stage_event',url);
  return async function commitEvent(row){
    if(row?.livemode!==false)throw new Error('Live event refused by sandbox adapter');
    const response=await fetchImpl(endpoint.href,{method:'POST',redirect:'error',
      signal:AbortSignal.timeout(10000),headers:{apikey:serviceRoleKey,
        authorization:'Bearer '+serviceRoleKey,'content-type':'application/json'},
      body:JSON.stringify({p_row:row})});
    if(!response.ok)throw new Error('Sandbox database unavailable');
    const result=await response.json();
    if(!['stored','duplicate','conflict'].includes(result?.outcome))throw new Error('Ambiguous database response');
    return {outcome:result.outcome};
  };
}
