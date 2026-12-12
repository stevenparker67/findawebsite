-- Development only. Do not deploy before actual Auth and investigation workflow verification.
-- Run inside the isolated integrated draft transaction.
create function public.owner_suspension_decision(p_business uuid,p_investigation uuid,p_suspend boolean,p_reason text)
returns void language plpgsql security definer set search_path='' as $rpc$
begin
 perform private.decide_suspension(p_business,p_investigation,p_suspend,p_reason);
end;
$rpc$;
revoke all on function public.owner_suspension_decision(uuid,uuid,boolean,text) from public,anon,authenticated,service_role;
grant execute on function public.owner_suspension_decision(uuid,uuid,boolean,text) to authenticated;
-- Authenticated callers still require server-derived owner identity, recent MFA,
-- matching session and an unused investigation. No client-supplied owner identity.
