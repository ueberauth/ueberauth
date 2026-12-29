# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.4.3](https://github.com/ueberauth/ueberauth/compare/ueberauth_twitter-v0.4.2...ueberauth_twitter-v0.4.3) (2026-12-23)


### Bug Fixes

* **ueberauth_twitter:** report non-JSON errors instead of raising ArgumentError ([#278](https://github.com/ueberauth/ueberauth/issues/278)) ([c8c1d9a](https://github.com/ueberauth/ueberauth/commit/c8c1d9af9294c6496a7087c1412ebf7b15fef55a))

## [0.4.2](https://github.com/ueberauth/ueberauth/compare/ueberauth_twitter-v0.4.1...ueberauth_twitter-v0.4.2) (2026-12-17)


### Bug Fixes

* **ueberauth_twitter:** check the callback oauth_token against the session request token ([20a6563](https://github.com/ueberauth/ueberauth/commit/20a656308f4c0e751409e937d0bf4e9be566d05e))
* **ueberauth_twitter:** fail the callback instead of raising on API errors ([20a6563](https://github.com/ueberauth/ueberauth/commit/20a656308f4c0e751409e937d0bf4e9be566d05e))
* **ueberauth_twitter:** fail the callback when the user response is not a map ([20a6563](https://github.com/ueberauth/ueberauth/commit/20a656308f4c0e751409e937d0bf4e9be566d05e))
* **ueberauth_twitter:** match the Content-Type header case-insensitively ([20a6563](https://github.com/ueberauth/ueberauth/commit/20a656308f4c0e751409e937d0bf4e9be566d05e))
* **ueberauth_twitter:** return errors for malformed JSON and non-atom transport reasons ([20a6563](https://github.com/ueberauth/ueberauth/commit/20a656308f4c0e751409e937d0bf4e9be566d05e))

## [Unreleased]

## v0.4.1 - 2021-07-19

* Protect against CSRF attacks by adding a state parameter
* Bump version of Ueberauth to `0.7`

## v0.3.0 - 2019-03-15

* Use JSON library from Ueberauth
* Bump version of Ueberauth to `0.6`

## v0.2.4 - 2017-03-15

* Add Poison dependency
* Improve OAuth error handling

## v0.2.3 - 2016-08-15

* Fix Elixir 1.3 warnings

## v0.2.2 - 2015-12-20

* Credentials now include token and secret

## v0.2.1 - 2015-12-12

* Fix missing parenthesis
* Update `ueberauth` and `plug`

## v0.2.0 - 2015-11-28

* Bump revision to follow ueberauth 0.2.0

## v0.1.0 - 2015-11-24

* Initial Twitter OAuth strategy
