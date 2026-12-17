# Überauth Facebook

[![Build Status](https://travis-ci.org/ueberauth/ueberauth_facebook.svg?branch=master)](https://travis-ci.org/ueberauth/ueberauth_facebook)
[![Module Version](https://img.shields.io/hexpm/v/ueberauth_facebook.svg)](https://hex.pm/packages/ueberauth_facebook)
[![Hex Docs](https://img.shields.io/badge/hex-docs-lightgreen.svg)](https://hexdocs.pm/ueberauth_facebook/)
[![Total Download](https://img.shields.io/hexpm/dt/ueberauth_facebook.svg)](https://hex.pm/packages/ueberauth_facebook)
[![License](https://img.shields.io/hexpm/l/ueberauth_facebook.svg)](https://github.com/ueberauth/ueberauth/blob/main/strategies/ueberauth_facebook/LICENSE)
[![Last Updated](https://img.shields.io/github/last-commit/ueberauth/ueberauth.svg?path=strategies%2Fueberauth_facebook)](https://github.com/ueberauth/ueberauth/commits/main/strategies/ueberauth_facebook)

> Facebook OAuth2 strategy for Überauth.

## Installation

1. Setup your application at [Facebook Developers](https://developers.facebook.com).

1. Add `:ueberauth_facebook` to your list of dependencies in `mix.exs`:

   ```elixir
   def deps do
     [
       {:ueberauth_facebook, "~> 0.8"}
     ]
   end
   ```

1. Add the strategy to your applications:

   ```elixir
   def application do
     [
       applications: [:ueberauth_facebook]
     ]
   end
   ```

1. Add Facebook to your Überauth configuration:

   ```elixir
   config :ueberauth, Ueberauth,
     providers: [
       facebook: {Ueberauth.Strategy.Facebook, []}
     ]
   ```

1. Update your provider configuration:

   ```elixir
   config :ueberauth, Ueberauth.Strategy.Facebook.OAuth,
     client_id: System.get_env("FACEBOOK_CLIENT_ID"),
     client_secret: System.get_env("FACEBOOK_CLIENT_SECRET")
   ```

1. Include the Überauth plug in your controller:

   ```elixir
   defmodule MyApp.AuthController do
     use MyApp.Web, :controller
     plug Ueberauth
     ...
   end
   ```

1. Create the request and callback routes if you haven't already:

   ```elixir
   scope "/auth", MyApp do
     pipe_through :browser

     get "/:provider", AuthController, :request
     get "/:provider/callback", AuthController, :callback
   end
   ```

1. Your controller needs to implement callbacks to deal with `Ueberauth.Auth` and `Ueberauth.Failure` responses.

For an example implementation see the [Überauth Example](https://github.com/ueberauth/ueberauth_example) application.

## Calling

Depending on the configured URL you can initialize the request through:

    /auth/facebook

Or with options (`auth_type`, `locale`, `display`):

    /auth/facebook?display=popup

By default the requested scope is "email,public_profile". Scope is configured in your configuration:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    facebook: {Ueberauth.Strategy.Facebook, [default_scope: "email,public_profile,user_friends"]}
  ]
```

A `scope` query value on the request path (`/auth/facebook?scope=email,user_friends`) is ignored unless you allow it, because anyone can put it in a sign-in link.
This also applies when `allowed_request_params` includes `:scope`.
To let requests choose from a set of scopes, list them in `allowed_scopes`; a request asking for any other scope gets `default_scope`:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    facebook: {Ueberauth.Strategy.Facebook, [allowed_scopes: ["email", "public_profile", "user_friends"]]}
  ]
```

`allowed_scopes: :any` accepts any `scope` query value, as earlier versions did. With ueberauth 0.11, which has no `Ueberauth.Strategy.Helpers.request_scope/3`, the `scope` query value is always ignored and `allowed_scopes` has no effect.

Additionally you can now specify the `display` param to pass to Facebook:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    facebook: {Ueberauth.Strategy.Facebook, [
      default_scope: "email,public_profile,user_friends",
      display: "popup"
    ]}
  ]
```

`display` can be the following values: `page` (default), `async`, `iframe`, `popup`, `touch`, `wap`

Starting with Graph API version 2.4, Facebook has limited the default fields returned when fetching the user profile.
Fields can be explicitly requested using the `profile_fields` option:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    facebook: {Ueberauth.Strategy.Facebook, [profile_fields: "name,email,first_name,last_name"]}
  ]
```

See [Graph API Reference > User](https://developers.facebook.com/docs/graph-api/reference/user) for full list of fields.

Keep `picture.type(large)` in a custom `profile_fields` list to fill `info.image` with the user's profile picture.
Without it, `info.image` falls back to a public picture URL, which Facebook now answers with a placeholder.

## Upgrading

### From 0.10

`default_scope` is now always sent to Facebook, including when a custom `allowed_request_params` leaves out `:scope`.
Before, such a configuration sent no `scope` parameter.
To keep asking for no extra permissions, set `default_scope` to the scopes you want, for example `default_scope: "public_profile"`.

The `scope` request parameter is also ignored unless you set `allowed_scopes` (see [Calling](#calling)).

## Copyright and License

Copyright (c) 2015 Sean Callan

Released under the MIT License, which can be found in the repository in [LICENSE](./LICENSE).
