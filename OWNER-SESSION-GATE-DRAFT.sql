-- Draft only, not deployed. Requires private.suspension_owners.
-- Based on Supabase Auth MFA and sessions documentation.
begin;
create function private.require_recent_owner()
returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid := auth.uid(); claims jsonb := auth.jwt(); sid uuid; entry jsonb; ts numeric; current_epoch numeric := extract(epoch from clock_timestamp()); fresh boolean := false;
begin
 if actor is null or not exists(select 1 from private.suspension_owners where user_id=actor) then raise exception 'Not authorized'; end if;
 if claims->>'aal' is distinct from 'aal2' then raise exception 'Additional authentication required'; end if;
 sid := (claims->>'session_id')::uuid;
 if sid is null or not exists(select 1 from auth.sessions where id=sid and user_id=actor) then raise exception 'Session unavailable'; end if;
 if jsonb_typeof(claims->'amr') is distinct from 'array' then raise exception 'Additional authentication required'; end if;
 for entry in select value from jsonb_array_elements(claims->'amr') loop
  if entry->>'method'='totp' and jsonb_typeof(entry->'timestamp')='number' then
   ts := (entry->>'timestamp')::numeric;
   if ts between current_epoch-300 and current_epoch then fresh:=true; end if;
  end if;
 end loop;
 if not fresh then raise exception 'Recent authenticator verification required'; end if;
 if not exists(select 1 from auth.mfa_factors where user_id=actor and status='verified' and factor_type='totp') then raise exception 'Authenticator unavailable'; end if;
 return actor;
end; $$;
revoke all on function private.require_recent_owner() from public,anon,authenticated,service_role;
rollback;
-- Integrate into private.decide_suspension before exposing any wrapper.
-- Session existence alone is not proof of all revocation/expiry states; verify actual project session semantics and factor removal behavior before enabling.
-- No production changes. Test malformed claims, revoked sessions, MFA refresh and concurrent owner removal.
