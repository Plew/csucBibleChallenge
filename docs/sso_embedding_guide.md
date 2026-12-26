# SSO integration

## Trust and configuration

Campus pairing requires a signed-in **site administrator**. An ordinary challenge owner cannot register or replace a trusted provider. Pairing records an HTTPS campus origin, a shared secret, an exact callback URL on that origin (no query or fragment), an optional challenge, and `approved_at`.

Existing `CampusConnection` records are deliberately unapproved after migration. An administrator must verify each campus and configure its callback and approval before enabling it. Do not bulk-approve legacy records without reviewing who created them.

For a single operator-trusted external provider, configure `EXTERNAL_SSO_SECRET` or Rails credentials `sso.secret` / `external_sso_secret`. There is **no default secret**. This provider can identify existing accounts by email, so its secret grants account authentication authority. Campus providers instead use scoped identities and cannot claim an existing local account merely by presenting its email.

`SSO_AUDIENCE` defaults to `andgodsaid.org`. `SSO_FRAME_ANCESTORS` defaults to `'self'`; explicitly list trusted HTTPS parent origins when embedding is required. Browser third-party cookie restrictions still apply; test real browsers or use top-level SSO navigation.

## Inbound tokens

Send a JWT to `GET` or `POST /auth/sso/login` using `token`, `jwt`, or the `Authorization: Bearer` header. Prefer POST to reduce URL exposure. Sign with the established JWT library using HS256 and the provider's configured secret.

Required claims:

- `email`: the user's email address.
- `aud`: the configured `SSO_AUDIENCE`.
- `exp`: a numeric future Unix timestamp, no more than approximately one hour ahead. Prefer a five-minute lifetime.
- For campus providers, `sub`: a stable provider-specific user identifier, and `campus_url` (or `hub_url` / `iss`): the approved campus HTTPS origin.

Optional claims include `name`, `username`, `return_to` (local application path only), and `embed`. Campus enrollment uses the challenge registered on the connection. The single operator-trusted provider may supply a signed `challenge_id` or `invitation_token`; unsigned request parameters do not select enrollment.

A campus's `(connection, sub)` pair identifies the account. On first use, if its email already belongs to a local account, the user must first sign in to that account and launch the campus flow again to link it. Unknown and unapproved campus hints fail closed; they never fall back to the global secret.

Example campus claims (timestamps must be generated at runtime):

```ruby
payload = {
  sub: campus_user.id.to_s,
  email: campus_user.email,
  campus_url: "https://campus.example.org",
  aud: "andgodsaid.org",
  iat: Time.now.to_i,
  exp: Time.now.to_i + 300
}
token = JWT.encode(payload, configured_campus_secret, "HS256")
```

## Outbound tokens

Navigate to `/auth/sso/authorize?return_to=...` with the URL-encoded **exact registered callback**. Arbitrary destinations, unapproved providers, and callback variations are rejected. A signed-out user is asked to log in first.

The callback receives a five-minute HS256 token signed by that campus's secret. Claims include `sub`, `email`, `name`, `role`, `iat`, `exp`, `aud` (campus origin), and `iss` (the configured application audience). The receiving app must validate the signature, algorithm, expiration, issuer and audience before creating a session. Avoid recording callback token query strings in proxy/application logs.

## Deployment checks

1. Apply migrations before starting the new code and workers.
2. Review and approve campus connections and callbacks with a trusted administrator.
3. Confirm both providers emit the new audience/expiration claims and campus subjects.
4. Configure secrets and explicit frame ancestors as needed.
5. Test linking an existing account, creating a new account, rejected foreign callbacks, and sign-out on a shared device.
