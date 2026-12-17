# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.9.0](https://github.com/ueberauth/ueberauth/compare/ueberauth_apple-v0.8.0...ueberauth_apple-v0.9.0) (2026-12-17)


### ⚠ BREAKING CHANGES

* **ueberauth_apple:** the ?scope= request parameter is ignored by default and default_scope is always requested. Set allowed_scopes: ["name", "email"] to let requests pick from those scopes, or allowed_scopes: :any to accept any scope param as before.
* **ueberauth_apple:** `info.email` is `nil` for Apple accounts whose email address Apple has not verified. Set `allow_unverified_email: true` in the provider options to report the address regardless, as before.
* **ueberauth_apple:** credentials.scopes no longer reflects a `scope` param on the callback, and an empty default_scope now gives `[]` instead of `[""]`. A failure from an Apple `error` callback now has Apple's error code (for example "user_cancelled_authorize") as message_key instead of "auth_failed", and a fixed message instead of the error text. There is no option to restore the old behaviour; read the code from message_key.
* **ueberauth_apple:** with `uid_field: :email`, sign-in fails with the `missing_email` error when Apple has not verified the address or sends none. Set `allow_unverified_email: true` to accept unverified addresses; use the default `uid_field` (`sub`) to sign in users without an address.

### Bug Fixes

* **ueberauth_apple:** cache Apple's public keys ([7b1e395](https://github.com/ueberauth/ueberauth/commit/7b1e39502fdba963a15005d174f4bd259082bcda))
* **ueberauth_apple:** check the id_token nonce against the verified state ([7b1e395](https://github.com/ueberauth/ueberauth/commit/7b1e39502fdba963a15005d174f4bd259082bcda))
* **ueberauth_apple:** do not report request params as granted scopes or error text ([7b1e395](https://github.com/ueberauth/ueberauth/commit/7b1e39502fdba963a15005d174f4bd259082bcda))
* **ueberauth_apple:** fail sign-in when uid_field :email has no verified email ([7b1e395](https://github.com/ueberauth/ueberauth/commit/7b1e39502fdba963a15005d174f4bd259082bcda))
* **ueberauth_apple:** fail the callback instead of raising on malformed tokens and token errors ([7b1e395](https://github.com/ueberauth/ueberauth/commit/7b1e39502fdba963a15005d174f4bd259082bcda))
* **ueberauth_apple:** ignore the scope request parameter unless allowed ([7b1e395](https://github.com/ueberauth/ueberauth/commit/7b1e39502fdba963a15005d174f4bd259082bcda))
* **ueberauth_apple:** only report verified email addresses ([7b1e395](https://github.com/ueberauth/ueberauth/commit/7b1e39502fdba963a15005d174f4bd259082bcda))
* **ueberauth_apple:** require the token endpoint id_token to match the callback id_token ([7b1e395](https://github.com/ueberauth/ueberauth/commit/7b1e39502fdba963a15005d174f4bd259082bcda))

## [0.8.0](https://github.com/ueberauth/ueberauth/compare/ueberauth_apple-v0.7.0...ueberauth_apple-v0.8.0) (2026-12-11)


### ⚠ BREAKING CHANGES

* forwarded headers are ignored unless `trust_forwarded_headers: true` is set; use Plug.RewriteOn behind a proxy. The state cookie is renamed, so in-flight logins must restart. `init/1` no longer returns the route list; tests that edit it should use `Ueberauth.routes/1`.

### Features

* ignore forwarded headers, per-provider state cookies, runtime config ([#248](https://github.com/ueberauth/ueberauth/issues/248)) ([89e9017](https://github.com/ueberauth/ueberauth/commit/89e9017a0d56721cac34b5c868acf9f4eb583ea4))


### Bug Fixes

* **ueberauth_apple:** only extract name from unsigned user callback param ([#258](https://github.com/ueberauth/ueberauth/issues/258)) ([d228fae](https://github.com/ueberauth/ueberauth/commit/d228fae317d4fb433ff7185c3d284cdcbae55207))

## v0.7.0 (2026-07-14)

- **Breaking**: Require Elixir 1.17 and OTP 27.
  This change occurs due to requiring non-vulnerable versions of HTTPoison and its sub-dependency, Hackney.
- **Breaking**: Require `httpoison ~> 3.0`
- **Chore**: Exchange `mock` for `mimic` in tests.

### v0.6.2 (2026-07-13)

This release provides a minimal update path to address [an advisory](https://github.com/ueberauth/ueberauth_apple/security/advisories/GHSA-pxx8-68pc-p9mr).
Please see `v0.7.0` for additional updates related to vulnerable dependencies.

- **Security**: Validate `iss`, `aud`, `iat`, and `exp` claims on callback `id_token` after signature verification.
  Callback authentication now fails closed if the expected `client_id` audience cannot be determined.
  Client ID configuration was already required, so this should not break existing implementations.

### v0.6.1 (2023-06-21)

- **Fix**: Avoid errors when email key is not present in token payload.

## v0.6.0 (2023-02-28)

**Note**: This project has new maintainers.
`v0.6.0` is a significant release.
Please test thoroughly before deploying this upgrade.

- **Breaking**: Require Ueberauth `v0.10`.
- **Breaking**: Use Ueberauth for handling state parameters.
  This requires Ueberauth `v0.7`, even if overridden.
- **Breaking**: Enforce `SameSite=None` and `Secure` attributes on the state cookie.
  This is required for Apple's distinct `form_post` responses.
- **Add**: Allow setting the `response_mode` in the provider configuration.
  This may automatically be overridden depending on the `scopes` requested.
- **Add**: Add tests and GitHub Actions for CI.
- **Fix**: Extract the email address from non-initial callbacks.
  Before this change, it was only possible to view the email address during the very first callback from Apple.
  Now, it can be extracted on every login.
- **Fix**: Resolve warnings related to configuration and startup applications.
- **Fix**: Allow `httpoison ~> 2.0`.

---

The following releases were created by the project's [previous maintainers](https://github.com/loopsocial/ueberauth_apple).

## v0.5.0

Note: this version was not released to Hex.pm.

- **Add**: JSON serializer for compatibility with OAuth 2.0.
- **Add**: `response_mode` param, which is required to be `form_post` when requesting scopes.

## v0.4.0

- **Add**: Get user object from callback response.

## v0.3.0

- Allows using a function to generate the client secret

## v0.2.0

- Apple changed its public keys endpoint. It now returns multiple public keys

## v0.1.0

- Initial release
