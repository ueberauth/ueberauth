# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.9.0](https://github.com/ueberauth/ueberauth/compare/ueberauth_github-v0.8.3...ueberauth_github-v0.9.0) (2026-12-17)


### ⚠ BREAKING CHANGES

* **ueberauth_github:** info.email is nil unless GitHub reports the address as verified in /user/emails, which needs the user:email (or user) scope. With the default empty scope, info.email is now always nil (or the noreply address with allow_private_emails: true), even when the user has a public profile email. When the verified primary differs from a verified public profile email, the primary is now returned. Request the user:email scope to get a verified address.
* **ueberauth_github:** the default scope changes from "" to "user:email", so GitHub's consent screen now asks the user for read access to their email addresses. To keep requesting only public information, set default_scope: "" in the provider options, for example github: {Ueberauth.Strategy.Github, [default_scope: ""]}. info.email is then nil (or the noreply address with allow_private_emails: true).
* **ueberauth_github:** the ?scope= request parameter is ignored by default and default_scope is always requested. Set allowed_scopes: ["user:email", "gist"] to let requests pick from those scopes, or allowed_scopes: :any to accept any scope param as before.

### Bug Fixes

* **ueberauth_github:** accept space-separated scopes in allowed_scopes ([6530740](https://github.com/ueberauth/ueberauth/commit/6530740ed3531ce59085628bd55ae7c80942065e))
* **ueberauth_github:** fail the callback instead of raising on token and API errors ([6530740](https://github.com/ueberauth/ueberauth/commit/6530740ed3531ce59085628bd55ae7c80942065e))
* **ueberauth_github:** fail the callback when uid_field :email has no verified email ([6530740](https://github.com/ueberauth/ueberauth/commit/6530740ed3531ce59085628bd55ae7c80942065e))
* **ueberauth_github:** ignore the scope request parameter unless allowed ([6530740](https://github.com/ueberauth/ueberauth/commit/6530740ed3531ce59085628bd55ae7c80942065e))
* **ueberauth_github:** make uid_field :email work ([6530740](https://github.com/ueberauth/ueberauth/commit/6530740ed3531ce59085628bd55ae7c80942065e))
* **ueberauth_github:** only report verified email addresses ([6530740](https://github.com/ueberauth/ueberauth/commit/6530740ed3531ce59085628bd55ae7c80942065e))
* **ueberauth_github:** request the user:email scope by default ([6530740](https://github.com/ueberauth/ueberauth/commit/6530740ed3531ce59085628bd55ae7c80942065e))
* **ueberauth_github:** stop attaching client_secret to API requests ([6530740](https://github.com/ueberauth/ueberauth/commit/6530740ed3531ce59085628bd55ae7c80942065e))

## v0.8.3

* Fix empty scope not allowing to proceed with an expected missing email [#77](https://github.com/ueberauth/ueberauth_github/issues/77)

## v0.8.2

* Add user agent header [#76](https://github.com/ueberauth/ueberauth_github/pull/76)
* Update version in README [#70](https://github.com/ueberauth/ueberauth_github/pull/70)
* Fix typos [#72](https://github.com/ueberauth/ueberauth_github/pull/72)
* Relax version constraint on ueberauth [#71](https://github.com/ueberauth/ueberauth_github/pull/71)

## v0.8.1

* Adds the ability to read GitHub client credentials at runtime, rather than only at compile time.

## v0.8.0

* Allow private emails [#42](https://github.com/ueberauth/ueberauth_github/pull/42)
* Use `Ueberauth` JSON library configuration [#51](https://github.com/ueberauth/ueberauth_github/pull/51)
* Add `description` field [#38](https://github.com/ueberauth/ueberauth_github/pull/38)

## v0.4.1

* Use OAuth 0.8
* Fix Elixir warnings
* Replace Map usage with Keyword

## v0.2.0

* Bump to version 0.2.0 of Ueberauth
