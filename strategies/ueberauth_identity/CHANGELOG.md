# Changelog

## [0.5.0](https://github.com/ueberauth/ueberauth/compare/ueberauth_identity-v0.4.2...ueberauth_identity-v0.5.0) (2026-12-17)


### ⚠ BREAKING CHANGES

* **ueberauth_identity:** callbacks that send credentials by GET now fail with `invalid_method` or are no longer routed. Post the form; on ueberauth 0.11 also configure the provider with `callback_methods: ["POST"]`. To keep accepting GET, set `callback_methods: ["GET", "POST"]`.
* **ueberauth_identity:** extra.raw_info no longer contains the password, password_confirmation or params other than the configured profile fields. Read the password from credentials.other, and other form fields from conn.params.

### Features

* **ueberauth_identity:** optional CSRF state check ([7c8d0df](https://github.com/ueberauth/ueberauth/commit/7c8d0dfbc62c3d672229eb4b33bb2c281f296409))


### Bug Fixes

* **ueberauth_identity:** accept credentials only by POST ([7c8d0df](https://github.com/ueberauth/ueberauth/commit/7c8d0dfbc62c3d672229eb4b33bb2c281f296409))
* **ueberauth_identity:** fail the callback when uid or password is missing ([7c8d0df](https://github.com/ueberauth/ueberauth/commit/7c8d0dfbc62c3d672229eb4b33bb2c281f296409))
* **ueberauth_identity:** ignore non-string credential params ([7c8d0df](https://github.com/ueberauth/ueberauth/commit/7c8d0dfbc62c3d672229eb4b33bb2c281f296409))
* **ueberauth_identity:** keep the password out of extra.raw_info ([7c8d0df](https://github.com/ueberauth/ueberauth/commit/7c8d0dfbc62c3d672229eb4b33bb2c281f296409))

## v0.3.0 - 2019-09-30

* Add ability to past a list in `param_nesting`.
* Fix warnings for Elixir 1.4.
* Add Credo to project.

## v0.2.3 - 2016-03-07

* Remove unused Poison dependency.

## v0.2.2 - 2016-02-04

* Scrub parameters.

## v0.2.1 - 2015-12-04

* Allow specifying a nested parameter to find the params in.

## v0.2.0 - 2015-12-04

* Bump the version to follow the Ueberauth release.

## v0.1.0 - 2015-11-15

* Initial release.
