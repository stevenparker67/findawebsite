// Synthetic-only tests; no customer data or network access.
const assert = (condition, message) => { if (!condition) throw Error(message); };
function assess(reports, business, now) {
 reports = reports.filter(r => r.business === business && Number.isFinite(r.time) && r.time <= now && r.time > now - 86400000);
 const seen = new Set(), sources = new Set(), flags = new Set();
 for (const r of reports) {
  const key = r.source + ':' + r.business + ':' + r.details.trim().toLowerCase().replace(/\s+/g,' ');
  if (seen.has(key)) flags.add('duplicate');
  seen.add(key); sources.add(r.source);
 }
 if (reports.length >= 5) flags.add('volume_review');
 return {flags:[...flags],distinctSources:sources.size,automaticSuspension:false};
}
const now=Date.UTC(2026,11,12);
const base={time:now,source:'fictional-rival',business:'fictional-shop',details:'Synthetic allegation'};
assert(assess([base,base],base.business,now).flags.includes('duplicate'),'Duplicate not flagged');
assert(assess([base,base],base.business,now).distinctSources===1,'Duplicate counted as independent source');
const coordinated=Array.from({length:6},(_,i)=>({...base,source:'fictional-'+i}));
assert(assess(coordinated,base.business,now).flags.includes('volume_review'),'Burst not flagged');
assert(!assess(coordinated,base.business,now).automaticSuspension,'Unfair suspension');
assert(!assess([base],base.business,now).automaticSuspension,'Single allegation suspension');
assert(!assess(coordinated.map(r=>({...r,business:'other-shop'})),base.business,now).flags.includes('volume_review'),'Other business contamination');
assert(!assess(coordinated.map(r=>({...r,time:now-86400001})),base.business,now).flags.includes('volume_review'),'Old reports counted');
assert(assess([base,{...base,details:'Different genuine concern'}],base.business,now).flags.length===0,'Distinct concerns incorrectly flagged');
console.log('PASS: eight synthetic prototype assertions');
