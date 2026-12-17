# Changelog

## [0.4.0](https://github.com/ueberauth/ueberauth/compare/ueberauth_vk-v0.3.1...ueberauth_vk-v0.4.0) (2026-12-17)


### ⚠ BREAKING CHANGES

* **ueberauth_vk:** info.email is nil by default. Set allow_unverified_email: true to report the address VK returns, as before. With uid_field: :email the callback fails with "missing_email" unless allow_unverified_email: true is set and VK returns an email.
* **ueberauth_vk:** the ?scope= request parameter is ignored by default and default_scope ("" unless configured) is always sent to VK, including when a custom allowed_request_params leaves out :scope (before, no scope was sent then). Set allowed_scopes: ["email", "friends"] to let requests pick from those scopes, or allowed_scopes: :any to accept any scope param as before.
* **ueberauth_vk:** with the default uid_field :uid, auth.uid is now the VK user id instead of nil, and a users.get response without the uid field fails the callback with "missing_uid" instead of signing in with a nil uid.
* **ueberauth_vk:** ueberauth_vk now requires oauth2 ~> 1.0 or ~> 2.0. Applications locked to oauth2 0.9 must upgrade it. The `config :oauth2, serializers: ...` setting is no longer needed.

### Features

* **ueberauth_vk:** make the API version configurable ([a08c26c](https://github.com/ueberauth/ueberauth/commit/a08c26c3a88d78c055816ce699b79708329084c7))
* **ueberauth_vk:** support oauth2 1.x and 2.x ([8835174](https://github.com/ueberauth/ueberauth/commit/88351742d425e3c9f174d9b0dcb027590908cfd0))


### Bug Fixes

* **ueberauth_vk:** do not report unverified email addresses ([a08c26c](https://github.com/ueberauth/ueberauth/commit/a08c26c3a88d78c055816ce699b79708329084c7))
* **ueberauth_vk:** fail the callback instead of raising on unexpected responses ([a08c26c](https://github.com/ueberauth/ueberauth/commit/a08c26c3a88d78c055816ce699b79708329084c7))
* **ueberauth_vk:** ignore the scope request parameter unless allowed ([a08c26c](https://github.com/ueberauth/ueberauth/commit/a08c26c3a88d78c055816ce699b79708329084c7))
* **ueberauth_vk:** read the user id VK API 5.x returns ([#263](https://github.com/ueberauth/ueberauth/issues/263)) ([fa463ab](https://github.com/ueberauth/ueberauth/commit/fa463ab268542d986f86bac35ebe612f3310f8b1))
* **ueberauth_vk:** report credentials expiry and location correctly ([a08c26c](https://github.com/ueberauth/ueberauth/commit/a08c26c3a88d78c055816ce699b79708329084c7))
* **ueberauth_vk:** send the access token in the request body, not the URL ([a08c26c](https://github.com/ueberauth/ueberauth/commit/a08c26c3a88d78c055816ce699b79708329084c7))
* **ueberauth_vk:** send Ueberauth's CSRF state param to VK ([ed666f0](https://github.com/ueberauth/ueberauth/commit/ed666f0b40f00a15bb4c9d26f1f57479c7885ef0))
* **ueberauth_vk:** support uid_field: :email ([#264](https://github.com/ueberauth/ueberauth/issues/264)) ([04e376e](https://github.com/ueberauth/ueberauth/commit/04e376e84e341b770d182199f18e76b240dca866))
* **ueberauth_vk:** take the uid from the users.get id field ([a08c26c](https://github.com/ueberauth/ueberauth/commit/a08c26c3a88d78c055816ce699b79708329084c7))

## v0.3.1

* Fixes docs generation

## v0.3.0

* Updates requirements versions
* Fixes failing tests

## v0.2.4

* Fixes `state` issue, see https://github.com/sobolevn/ueberauth_vk/issues/21

## v0.2.3

* Adds `state` parameter

## v0.2.2

* Fixed `ex_doc` version
* Fixed documentation issues
* Removed `earmark` from `dev` dependencies

## v0.2.1

* Changed default linter from `dogma` to `credo`
* Added `elixir` 1.4 support

## v0.2.0

* Changed the `oauth2` version to `0.6.0`
* Changed how `profile_url` is generated
* Changed supported `elixir` version to `1.2` and greater

## v0.1.3

* Changed the default `:site` url
* Added `LICENSE` information
* Removed unused lines from `mix.exs`

## v0.1.2

* Added tests
* Added `coverage` information
* Changed how `%Info{}` is created

## v0.1.1

* Fixed issues with scopes, images and uid
* Added `.editorconfig` with styleguide
* Updated style issues and removed deprecated modules

## v0.1.0

* Initial strategy
