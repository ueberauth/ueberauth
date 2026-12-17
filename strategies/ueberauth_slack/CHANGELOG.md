## Changelog

## [0.8.0](https://github.com/ueberauth/ueberauth/compare/ueberauth_slack-v0.7.0...ueberauth_slack-v0.8.0) (2026-12-17)


### ⚠ BREAKING CHANGES

* **ueberauth_slack:** the default uid changes from the profile email to "<team_id>:<user_id>", and uid_field no longer accepts arbitrary Info fields. Existing accounts keyed by email or nickname will not match; the README explains how to migrate them. `uid_field: :email` keeps the old default but is not recommended.
* **ueberauth_slack:** when the `team` option is set, accounts from other teams can no longer sign in. Apps that used `team` only to preselect a workspace and accept other teams should remove the option.
* **ueberauth_slack:** `/auth/slack?scope=...` no longer changes the requested scope by default. List the scopes a request may ask for in `allowed_scopes`, or set `allowed_scopes: :any` to restore the old behaviour.

### Bug Fixes

* **ueberauth_slack:** clear all private data in cleanup ([244ede8](https://github.com/ueberauth/ueberauth/commit/244ede8f156e8965b854013f839a463eb40550eb))
* **ueberauth_slack:** enforce the team option at the callback ([244ede8](https://github.com/ueberauth/ueberauth/commit/244ede8f156e8965b854013f839a463eb40550eb))
* **ueberauth_slack:** fail sign-in when uid_field :email has no email ([244ede8](https://github.com/ueberauth/ueberauth/commit/244ede8f156e8965b854013f839a463eb40550eb))
* **ueberauth_slack:** fail the callback instead of raising on API errors ([244ede8](https://github.com/ueberauth/ueberauth/commit/244ede8f156e8965b854013f839a463eb40550eb))
* **ueberauth_slack:** ignore the scope request parameter unless allowed ([244ede8](https://github.com/ueberauth/ueberauth/commit/244ede8f156e8965b854013f839a463eb40550eb))
* **ueberauth_slack:** use a team-qualified uid by default ([244ede8](https://github.com/ueberauth/ueberauth/commit/244ede8f156e8965b854013f839a463eb40550eb))

## v0.7.0

* Set oauth2 json library based on ueberauth's json library
* Extract images and team domain from identity only auth
* Fix a markdown problem in the docs
* Format code with mix format
* Bump ueberauth to v0.7.0

## v0.6.0

* Support Ueberauth 0.7.x
* Fix deprecated token in query params

## v0.5.0

* Pin OAuth2 to 0.8.0
* Configurable `redirect_uri`
* Fix bug with OAuth and `client_opts`
* Fix Slack bug with parsing `users:read` scope

## v0.4.1

* Avoid exceptions when team is missing

## v0.4.0

* Target Elixir 1.3 or greater
* Pin OAuth2 to 0.6.0
* Update dependencies
* Fix warnings

## v0.3.0

* Load team information when scope is present

## v0.2.0

* Bump to follow Ueberauth 0.2.0
