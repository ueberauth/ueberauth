# Überauth VK

[![Hex Version](https://img.shields.io/hexpm/v/ueberauth_vk.svg)](https://hex.pm/packages/ueberauth_vk) [![License](http://img.shields.io/badge/license-MIT-brightgreen.svg)](http://opensource.org/licenses/MIT)

> VK OAuth2 strategy for Überauth.

## Requirements

We support `elixir` versions `1.14` and above.

## Installation

1. Setup your application at [VK Developers](https://vk.com/dev).

2. Add `:ueberauth_vk` to your list of dependencies in `mix.exs`:

    ```elixir
    def deps do
      [{:ueberauth_vk, "~> 0.3"}]
    end
    ```

3. Add the strategy to your applications:

    ```elixir
    def application do
      [applications: [:ueberauth_vk]]
    end
    ```

4. Add VK to your Überauth configuration:

    ```elixir
    config :ueberauth, Ueberauth,
      providers: [
        vk: {Ueberauth.Strategy.VK, []}
      ]
    ```

5.  Update your provider configuration:

    ```elixir
    config :ueberauth, Ueberauth.Strategy.VK.OAuth,
      client_id: System.get_env("VK_CLIENT_ID"),
      client_secret: System.get_env("VK_CLIENT_SECRET")
    ```

6.  Include the Überauth plug in your controller:

    ```elixir
    defmodule MyApp.AuthController do
      use MyApp.Web, :controller
      plug Ueberauth
      ...
    end
    ```

7.  Create the request and callback routes if you haven't already:

    ```elixir
    scope "/auth", MyApp do
      pipe_through :browser

      get "/:provider", AuthController, :request
      get "/:provider/callback", AuthController, :callback
    end
    ```

8. You controller needs to implement callbacks to deal with `Ueberauth.Auth` and `Ueberauth.Failure` responses.

For an example implementation see the [Überauth Example](https://github.com/ueberauth/ueberauth_example) application.

## Customizing

You can customize [multiple fields](https://vk.com/dev/auth_sites), such as `default_scope`, `default_display`, `default_state`, `profile_fields`, and `uid_field`.

### Scope

By default no scope is requested (`default_scope: ""`), which gives access to the user's public profile. Configure the
scopes to request with `default_scope`, separated by commas:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    vk: {Ueberauth.Strategy.VK, [default_scope: "friends,video,offline"]}
  ]
```

A `scope` query value on the request path (`/auth/vk?scope=email,friends`) is ignored unless you allow it, because
anyone can put it in a sign-in link. This also applies when `allowed_request_params` includes `:scope`.
To let requests choose from a set of scopes, list them in `allowed_scopes`; a request asking for any other scope gets
`default_scope`:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    vk: {Ueberauth.Strategy.VK, [allowed_scopes: ["email", "friends", "offline"]]}
  ]
```

`allowed_scopes: :any` accepts any `scope` query value, as earlier versions did. With ueberauth 0.11, which has no
`Ueberauth.Strategy.Helpers.request_scope/3`, the `scope` query value is always ignored and `allowed_scopes` has no
effect.

### Profile Fields

You can also provide custom fields for user profile:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    vk: {Ueberauth.Strategy.VK, [profile_fields: "photo_200,location,online"]}
  ]
```

See [VK API Method Reference > User](https://vk.com/dev/users.get) for full list of fields.

### API Version

The strategy calls `users.get` with VK API version `5.124` by default. Set `api_version` to use another 5.x version,
for example when VK retires the default:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    vk: {Ueberauth.Strategy.VK, [api_version: "5.199"]}
  ]
```

### State

You can also set the custom field called [`state`](https://github.com/ueberauth/ueberauth_vk/pull/20). It is used to prevent "man in the middle" attacks.

```elixir
config :ueberauth, Ueberauth,
  providers: [
    vk: {Ueberauth.Strategy.VK, [default_state: "secret-state-value"]}
  ]
```

This state will be passed to you in the callback as `/auth/vk?state=<session_id>` and will be available in the success struct.

Ueberauth sets `state` itself to protect against CSRF, so a custom state is only sent when the provider is configured with
`ignores_csrf_attack: true`. Otherwise Ueberauth's own value is used and checked against a signed cookie in the callback.

### Email

VK returns the user's email address in the token response when the `email` scope is granted, but does not document
whether the address has been verified. `info.email` is therefore `nil` by default. The address is still available in
`extra.raw_info.token.other_params["email"]`.

To report it in `info.email` anyway, for example when you only display it, set `allow_unverified_email: true`:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    vk: {Ueberauth.Strategy.VK, [default_scope: "email", allow_unverified_email: true]}
  ]
```

### UID Field

By default the uid is the user's numeric VK id (`uid_field: :uid`). If `users.get` returns no id, the callback fails
with the `"missing_uid"` error.

You can use `uid_field: :email` instead. It needs the `email` scope and `allow_unverified_email: true`; otherwise, or
when VK returns no email, the callback fails with the `"missing_email"` error. Email addresses are unverified and can
change, so prefer the default id to link accounts.

```elixir
config :ueberauth, Ueberauth,
  providers: [
    vk: {Ueberauth.Strategy.VK, [
      default_scope: "email",
      allow_unverified_email: true,
      uid_field: :email
    ]}
  ]
```

## License

MIT. Please see [LICENSE.md](https://github.com/ueberauth/ueberauth/blob/main/strategies/ueberauth_vk/LICENSE.md) for licensing details.
