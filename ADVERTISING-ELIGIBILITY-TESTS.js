// Pure development model; no database writes.
function visible(b, now) {
 return b.approved===true && b.suspended===false &&
 ((b.payment_status==="paid" && Number.isFinite(b.paid_until) && b.paid_until>now) ||
 (b.founding_business===true && b.founding_slot!=null && Number.isFinite(b.free_until) && b.free_until>now));
}
function renew(b,end) {
 return {...b,payment_status:"paid",paid_until:Math.max(b.paid_until??0,end)};
}
// Suspension and reinstatement require separate owner-authorized audited operations.
// Never accept suspended/approved fields from public registration.
