// Synthetic-only tests; no customer data or network access.
const assert = (condition, message) => { if (!condition) throw Error(message); };
function assess(reports) {
 const seen = new Set(), sources = new Set(), flags = new Set();
 for (const r of reports) {
  const key = r.source + ':' + r.business + ':' + r.details.trim().toLowerCase().replace(/\s+/g,' ');
  if (seen.has(key)) flags.add('duplicate');
  seen.add(key); sources.add(r.source);
 }
 if (reports.length >= 5) flags.add('volume_review');
 return {flags:[...flags],distinctSources:sources.size,automaticSuspension:false};
}
const base={source:'fictional-rival',business:'fictional-shop',details:'Synthetic allegation'};
assert(assess([base,base]).flags.includes('duplicate'),'Duplicate not flagged');
assert(assess([base,base]).distinctSources===1,'Duplicate counted as independent source');
const coordinated=Array.from({length:6},(_,i)=>({...base,source:'fictional-'+i}));
assert(assess(coordinated).flags.includes('volume_review'),'Burst not flagged');
assert(!assess(coordinated).automaticSuspension,'Unfair suspension');
assert(!assess([base]).automaticSuspension,'Single allegation suspension');
console.log('PASS: five synthetic prototype assertions');
