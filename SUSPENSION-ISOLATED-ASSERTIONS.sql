-- Disposable fixture only. Insert before final rollback of integrated draft.
-- Run as fixture database owner; mock JWT claims do not test real authentication.
do $test$
declare u uuid := gen_random_uuid(); sid uuid := gen_random_uuid(); b uuid := gen_random_uuid(); i uuid := gen_random_uuid(); denied boolean := false;
begin
 insert into auth.users values(u);
 insert into auth.sessions values(sid,u);
 insert into auth.mfa_factors values(u,'verified','totp');
 insert into private.suspension_owners values(u);
 insert into public.businesses(id,approved,payment_status,paid_until) values(b,true,'paid',now()+interval '1 day');
 insert into private.suspension_investigations(id,business_id,proposed_state,evidence_assessment,response_assessment,response_opportunity) values(i,b,true,'Fictional evidence','Fictional response',true);
 perform set_config('request.jwt.claims','{}',true);
 begin perform private.decide_suspension(b,i,true,'Test'); exception when others then if sqlerrm <> 'Not authorized' then raise; end if; denied:=true; end;
 if not denied then raise exception 'Signed-out decision accepted'; end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'session_id',sid,'aal','aal2','amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from clock_timestamp())))))::text,true);
 -- Check revoked session, stale MFA and removed owner before valid decision.
 delete from auth.sessions where id=sid;
 denied:=false;
 begin perform private.decide_suspension(b,i,true,'Test'); exception when others then if sqlerrm <> 'Session unavailable' then raise; end if; denied:=true; end;
 if not denied then raise exception 'Revoked session accepted'; end if;
 insert into auth.sessions values(sid,u);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'session_id',sid,'aal','aal2','amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from clock_timestamp()))-301)))::text,true);
 denied:=false;
 begin perform private.decide_suspension(b,i,true,'Test'); exception when others then if sqlerrm <> 'Recent authenticator verification required' then raise; end if; denied:=true; end;
 if not denied then raise exception 'Stale MFA accepted'; end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'session_id',sid,'aal','aal2','amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from clock_timestamp())))))::text,true);
 delete from private.suspension_owners where user_id=u;
 denied:=false;
 begin perform private.decide_suspension(b,i,true,'Test'); exception when others then if sqlerrm <> 'Not authorized' then raise; end if; denied:=true; end;
 if not denied then raise exception 'Removed owner accepted'; end if;
 insert into private.suspension_owners values(u);
 perform private.decide_suspension(b,i,true,'Fictional decision');
 if not exists(select 1 from public.businesses where id=b and suspended) then raise exception 'Suspension missing'; end if;
 if (select count(*) from private.suspension_history where business_id=b)<>1 then raise exception 'History missing'; end if;
 if not exists(select 1 from private.suspension_investigations where id=i and consumed_at is not null) then raise exception 'Investigation not consumed'; end if;
 denied:=false;
 begin perform private.decide_suspension(b,i,true,'Replay'); exception when others then if sqlerrm <> 'Invalid investigation' then raise; end if; denied:=true; end;
 if not denied then raise exception 'Replay accepted'; end if;
end;
$test$;
-- Not executed. Additional real auth, RLS and concurrency tests required.
