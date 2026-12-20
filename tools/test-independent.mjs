import {PGlite} from '@electric-sql/pglite'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const db=new PGlite()
const run=s=>db.exec(s)
const value=async s=>(await db.query('select '+s+' as result')).rows[0].result
try{
await run(`create schema private; create schema auth;
create role anon;create role authenticated;create role service_role;
create function auth.uid() returns uuid language sql as $$ select '00000000-0000-0000-0000-000000000001'::uuid $$;
create function private.founding_town(text) returns text language sql as $$select lower($1)$$;
create table public.admin_memberships(user_id uuid);
create table public.businesses(id uuid primary key,business_name text,website text,email text,category text,location text,business_type text,public_phone text,service_24_hours boolean,description text,founding_requested boolean,guest_months int,photo_jpeg text,approved boolean default false,guest_until timestamptz,payment_status text default 'unpaid',owner_business boolean default false,founding_slot int,founding_area text,founding_business boolean,free_until timestamptz);
create table public.business_review_history(business_id uuid,reviewer_id uuid,decision text,reason text,identity_checked boolean,contact_checked boolean,listing_checked boolean);
create table public.founding_allocations(area_key text,slot int);
create table private.trade_queue(bid uuid,blocked text);
create table private.guest_invites(digest bytea,used_by uuid,used_at timestamptz,expires_at timestamptz,months int);
create function public.review_business(uuid,text,text,boolean,boolean,boolean) returns void language sql as $$select null::void$$;`)
const sql=readFileSync('tools/independent-eligibility.sql','utf8')
await run("CREATE FUNCTION private.apply_listing(p_data jsonb,p_plan text) RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$"+sql.split('$apply$')[1]+"$fn$;")
await run("CREATE FUNCTION private.review_business(p_id uuid,p_decision text,p_reason text,p_identity boolean,p_contact boolean,p_listing boolean) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$"+sql.split('$review$')[1]+"$fn$;")
await run(sql)
const data={business_name:'Fixture',email:'test@example.org',website:'https://example.org',description:'Test listing',category:'Gifts',business_type:'online'}
const apply=(plan,independent,id,invite)=>db.query('select private.apply_listing($1::jsonb,$2) as state',[JSON.stringify({...data,independent,id,invite}),plan])
const review=async(id,flag,choice='approved',matches={})=>db.query("select public.review_business($1,$2,'Test',true,true,true,$3,$4)",[id,choice,flag,JSON.stringify(matches)])
for(const plan of ['founding','guest3','guest6'])for(const flag of [false,null,undefined,'true'])await assert.rejects(apply(plan,flag),/Confirm small/)
const id=()=>value('gen_random_uuid()')
const one=await id()
await apply('founding',true,one)
await assert.rejects(review(one,true),/Administrator access required/)
await assert.rejects(value('public.application_matches()'),/Administrator access required/)
await run('insert into admin_memberships values(auth.uid())')
for(const flag of [false,null])await assert.rejects(review(one,flag),/Independent business verification/)
await review(one,true)
assert.equal(await value('(select founding_slot from businesses)'),1)
assert.equal(await value('(select independent_checked from business_review_history)'),true)
for(const months of [3,6]){
 const key=await id()
 await run(`insert into private.guest_invites(digest,expires_at,months) values(sha256(convert_to('code${months}','UTF8')),now()+interval '1 hour',${months})`)
 await apply('guest'+months,true,key,'code'+months)
 await assert.rejects(review(key,false),/Independent business verification/)
 const signals=(await value('public.application_matches()'))[key]
 assert.deepEqual(signals,{email:months/3,name:months/3,website:months/3})
 await assert.rejects(review(key,true),/Refresh related/)
 await review(key,true,'approved',signals)
 assert.equal(await value(`(select guest_until>now() from businesses where id='${key}')`),true)
}
const two=await id()
await apply('founding',true,two)
await run("insert into founding_allocations select 'uk online',generate_series(1,50)")
await assert.rejects(review(two,true,'approved',(await value('public.application_matches()'))[two]),/All 50/)
await review(two,false,'rejected')
await assert.rejects(apply('monthly',true,await id()),/temporarily paused/)
assert.equal(await value("has_function_privilege('anon','public.review_business(uuid,text,text,boolean,boolean,boolean,boolean,jsonb)','execute')"),false)
assert.equal(await value("has_function_privilege('anon','public.application_matches()','execute')"),false)
const three=await id()
await apply('founding',true,three)
await run("update businesses set public_phone=case when approved then '+44 7700 900123' else '07700 900123' end, website=case when approved then 'https://WWW.example.org/page' else website end")
assert.deepEqual((await value('public.application_matches()'))[three],{name:3,email:3,website:3,phone:3})
console.log('PASS database eligibility, roles, audit, guest, founding cap, rejection, payment pause')
}catch(e){console.error(e.message,e.where);process.exitCode=1}finally{await db.close()}
