// Souffle's API, where the three forms post. `SOUFFLE_SITE_API` at build time points it at another one (a local API on
// this Mac); without it, the real one. Also in deploy/Caddyfile (`form-action`): both change together.
export const API = (process.env.SOUFFLE_SITE_API ?? "https://api.trysouffle.com").replace(/\/$/, "");

export const WINDOWS_FORM = `${API}/v1/windows`;
export const LEAVING_FORM = `${API}/v1/leaving`;
export const INVITATION_FORM = `${API}/v1/invitations`;
