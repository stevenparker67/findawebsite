// Development model only. Inputs must come from trusted server verification, never client claims.
function canAuthorize(context, owners, now) {
 return !!context && context.verified === true &&
 typeof context.userId === "string" && owners.has(context.userId) &&
 context.sessionActive === true && context.assurance === "aal2" &&
 Number.isFinite(context.mfaVerifiedAt) &&
 context.mfaVerifiedAt <= now && now-context.mfaVerifiedAt <= 300000;
}
// Five-minute freshness is a proposed security default, not an implemented Supabase feature.
