# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.11.0](https://github.com/ueberauth/ueberauth/compare/ueberauth_facebook-v0.10.1...ueberauth_facebook-v0.11.0) (2026-12-17)


### ⚠ BREAKING CHANGES

* **ueberauth_facebook:** the ?scope= request parameter is ignored by default and default_scope is always requested, including when allowed_request_params lists :scope. Set allowed_scopes: ["email", "public_profile", "user_friends"] to let requests pick from those scopes, or allowed_scopes: :any to accept any scope param as before.
* **ueberauth_facebook:** default_scope ("email,public_profile" unless configured) is now always sent to Facebook, including when a custom allowed_request_params leaves out :scope. To keep asking for no extra permissions, set default_scope to the scopes you want, for example default_scope: "public_profile".

### Bug Fixes

* **ueberauth_facebook:** ignore the scope request parameter unless allowed ([4cb45ba](https://github.com/ueberauth/ueberauth/commit/4cb45baccfd51b063617ff9cc6b44f9e2f715616))
* **ueberauth_facebook:** report expired tokens as unauthorized ([4cb45ba](https://github.com/ueberauth/ueberauth/commit/4cb45baccfd51b063617ff9cc6b44f9e2f715616))
* **ueberauth_facebook:** report token errors as text ([4cb45ba](https://github.com/ueberauth/ueberauth/commit/4cb45baccfd51b063617ff9cc6b44f9e2f715616))
* **ueberauth_facebook:** request tokens with POST ([4cb45ba](https://github.com/ueberauth/ueberauth/commit/4cb45baccfd51b063617ff9cc6b44f9e2f715616))


### Documentation

* **ueberauth_facebook:** note that default_scope is always sent ([4cb45ba](https://github.com/ueberauth/ueberauth/commit/4cb45baccfd51b063617ff9cc6b44f9e2f715616))

## [0.10.1](https://github.com/ueberauth/ueberauth/compare/ueberauth_facebook-v0.10.0...ueberauth_facebook-v0.10.1) (2026-12-16)


### Bug Fixes

* **ueberauth_facebook:** stop pinning Graph API v2.8 and fix profile images ([#252](https://github.com/ueberauth/ueberauth/issues/252)) ([3084aec](https://github.com/ueberauth/ueberauth/commit/3084aec527eca4d1b5494a5741bb88ba92da4517)), refs [#229](https://github.com/ueberauth/ueberauth/issues/229) [#228](https://github.com/ueberauth/ueberauth/issues/228)

## [Unreleased]

## v0.10.0 - 2021-09-23

* Allows errors from the provider to be thrown back to the user.

## v0.9.0 - 2021-09-23

* Require at least Ueberauth 0.7 due to changed builtin CSRF protection

## v0.8.2 - 2021-07-15

* Allow OAuth options to be configured from the connection
* Set default profile image to large

## v0.8.1 - 2020-03-02

* Handle errors from fetching the access token with an invalid/expired code
* Support OAuth2 version 2.0 library
* Set OAuth2 JSON library based on Ueberauth's JSON libray

## v0.8.0 - 2019-03-09

* Add option to specify scheme for user avatar URL
* Stop sending empty params to the Facebook auth dialog

## v0.7.0 - 2017-07-18

* Support `:appsecret_proof` parameter
* Set the required `:profile_fields` to get the email back

## v0.6.0 - 2016-12-27

* Support `:display` parameter
* Use OAuth2 0.8

## v0.5.0 - 2016-09-21

* Pin OAuth2 to 0.6 to avoid errors

## v0.4.0 - 2016-07-19

* Allow `:state` param to be configured

## v0.3.2 - 2016-02-15

* Fix support for auth_type

## v0.3.1 - 2016-02-10

* Add support for missing Locale parameter

## v0.3.0 - 2016-02-04

* Add support for auth_type
* Support for additional request variables

## v0.2.1 - 2015-12-11

* Add missing `profile_fields` parameter

## v0.2.0 - 2015-11-28

* Release to follow the Ueberauth 0.2.0 release

## v0.1.4 - 2015-11-18

* Added oauth2 and ueberauth to applications list

## v0.1.1 - 2015-11-16

* Fixed character encoding errors in Hex package

## v0.1.0 - 2015-11-16

* Initial strategy
