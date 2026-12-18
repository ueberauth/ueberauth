# Überauth Google

[![Continuous Integration](https://github.com/ueberauth/ueberauth/actions/workflows/ci.yml/badge.svg)](https://github.com/ueberauth/ueberauth/actions/workflows/ci.yml)
[![Build Status](https://travis-ci.org/ueberauth/ueberauth_google.svg?branch=master)](https://travis-ci.org/ueberauth/ueberauth_google)
[![Module Version](https://img.shields.io/hexpm/v/ueberauth_google.svg)](https://hex.pm/packages/ueberauth_google)
[![Hex Docs](https://img.shields.io/badge/hex-docs-lightgreen.svg)](https://hexdocs.pm/ueberauth_google/)
[![Total Download](https://img.shields.io/hexpm/dt/ueberauth_google.svg)](https://hex.pm/packages/ueberauth_google)
[![License](https://img.shields.io/hexpm/l/ueberauth_google.svg)](https://github.com/ueberauth/ueberauth/blob/main/strategies/ueberauth_google/LICENSE)
[![Last Updated](https://img.shields.io/github/last-commit/ueberauth/ueberauth.svg?path=strategies%2Fueberauth_google)](https://github.com/ueberauth/ueberauth/commits/main/strategies/ueberauth_google)


> Google OAuth2 strategy for Überauth.

## Installation

1.  Setup your application at [Google Developer Console](https://console.developers.google.com/home).

2.  Add `:ueberauth_google` to your list of dependencies in `mix.exs`:

    ```elixir
    def deps do
      [
        {:ueberauth_google, "~> 0.10"}
      ]
    end
    ```

3.  Add Google to your Überauth configuration:

    ```elixir
    config :ueberauth, Ueberauth,
      providers: [
        google: {Ueberauth.Strategy.Google, []}
      ]
    ```

4.  Update your provider configuration:

    Use that if you want to read client ID/secret from the environment
    variables in the compile time:

    ```elixir
    config :ueberauth, Ueberauth.Strategy.Google.OAuth,
      client_id: System.get_env("GOOGLE_CLIENT_ID"),
      client_secret: System.get_env("GOOGLE_CLIENT_SECRET")
    ```

    Use that if you want to read client ID/secret from the environment
    variables in the run time:

    ```elixir
    config :ueberauth, Ueberauth.Strategy.Google.OAuth,
      client_id: {System, :get_env, ["GOOGLE_CLIENT_ID"]},
      client_secret: {System, :get_env, ["GOOGLE_CLIENT_SECRET"]}
    ```

5.  Include the Überauth plug in your controller:

    ```elixir
    defmodule MyApp.AuthController do
      use MyApp.Web, :controller
      plug Ueberauth
      ...
    end
    ```

6.  Create the request and callback routes if you haven't already:

    ```elixir
    scope "/auth", MyApp do
      pipe_through :browser

      get "/:provider", AuthController, :request
      get "/:provider/callback", AuthController, :callback
    end
    ```

7.  Your controller needs to implement callbacks to deal with `Ueberauth.Auth` and `Ueberauth.Failure` responses.

For an example implementation see the [Überauth Example](https://github.com/ueberauth/ueberauth_example) application.

## Calling

Depending on the configured url you can initiate the request through:

    /auth/google

By default the requested scope is "email". Scope is configured in your configuration:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    google: {Ueberauth.Strategy.Google, [default_scope: "email profile plus.me"]}
  ]
```

A `scope` query value on the request path (`/auth/google?scope=email%20profile`) is ignored unless you allow it, because anyone can put it in a sign-in link.
To let requests choose from a set of scopes, list them in `allowed_scopes`; a request asking for any other scope gets `default_scope`:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    google: {Ueberauth.Strategy.Google, [allowed_scopes: ["email", "profile"]]}
  ]
```

`allowed_scopes: :any` accepts any `scope` query value, as earlier versions did. With ueberauth 0.11, which has no `Ueberauth.Strategy.Helpers.request_scope/3`, the `scope` query value is always ignored and `allowed_scopes` has no effect.

You can also pass options such as the `hd` parameter to restrict sign-in to a Google Workspace hosted domain, `prompt` and `access_type` options to request refresh_tokens and offline access (both have to be present), or `include_granted_scopes` parameter to allow [incremental authorization](https://developers.google.com/identity/protocols/oauth2/web-server#incrementalAuth).

```elixir
config :ueberauth, Ueberauth,
  providers: [
    google: {Ueberauth.Strategy.Google, [hd: "example.com", prompt: "select_account", access_type: "offline", include_granted_scopes: true]}
  ]
```

In some cases, it may be necessary to update the user info endpoint, such as when deploying to countries that block access to the default endpoint.

```elixir
config :ueberauth, Ueberauth,
  providers: [
    google: {Ueberauth.Strategy.Google, [userinfo_endpoint: "https://www.googleapis.cn/oauth2/v3/userinfo"]}
  ]
```

This may also be set via runtime configuration by passing a 2 or 3 argument tuple. To use this feature, the first argument must be the atom `:system`, and the second argument must represent the environment variable containing the endpoint url.
A third argument may be passed representing a default value if the environment variable is not found, otherwise the library default will be used.

```elixir
config :ueberauth, Ueberauth,
  providers: [
    google: {Ueberauth.Strategy.Google, [
      userinfo_endpoint: {:system, "GOOGLE_USERINFO_ENDPOINT", "https://www.googleapis.cn/oauth2/v3/userinfo"}
    ]}
  ]
```

When `hd` is set, it is enforced at the callback: sign-in fails with the `"invalid_hd"` error unless the `hd` claim Google returns for the account equals the configured domain exactly (the comparison is case-sensitive). Set `hd: "*"` to allow any Google Workspace account but no personal Google accounts. Only `hd: nil` (the default) disables the check and lets any Google account sign in.

### Email verification

`info.email` is only set when Google reports the address as verified (the `email_verified` claim). For an unverified address it is `nil`.

A verified address only means the user controlled it when Google verified it. Google warns that the email claim may not be unique to an account and could change over time, and that it should not be used as a unique identifier for a user. Key your user records on `uid`, which by default is Google's `sub` claim (unique among all Google accounts, never reused, and unchanged when the account's email address changes), and treat the email as a convenience for display or contact rather than as the identity to look up or link accounts by.

The same verification applies to `uid` when you set `uid_field: :email`: if there is no verified address, the callback fails with the `"missing_email"` error instead of signing the user in without a uid. For the reasons above, prefer the default `uid_field: :sub`. The full userinfo response, including `email` and `email_verified`, is still available in `extra.raw_info.user`.

If you only display the address and want it even when it is unverified, opt out (this also restores an unverified address as the `uid` with `uid_field: :email`):

```elixir
config :ueberauth, Ueberauth,
  providers: [
    google: {Ueberauth.Strategy.Google, [allow_unverified_email: true]}
  ]
```

### Callback URL

By default, the callback URL is automatically generated from the current request. For most local development setups, no configuration is needed.

If you need to override the callback URL (e.g., behind a reverse proxy, custom domain, or SSL termination), you can configure it explicitly:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    google: {Ueberauth.Strategy.Google, [
      callback_url: "https://example.com/auth/google/callback"
    ]}
  ]
```

## Troubleshooting

### `missing_code` (No code received)

`Ueberauth.Strategy.Google.handle_callback!/1` returns `missing_code` when the callback reaches the strategy without a `code` parameter. For example, if a user declines authorization, Google can return `error=access_denied` without a code. An intermediate redirect that drops the `code` parameter can produce the same failure.

If `conn.assigns.ueberauth_failure` is present, check its `errors` list in your callback action. When an error has `message_key: "missing_code"`, offer the user a chance to sign in again.

To diagnose the failure, check whether `conn.params` contains `"code"` or an OAuth `"error"` and whether any redirects preserve the query parameters. Log only whether each parameter is present. Never log the full callback URL, authorization codes, state values, or tokens.

## Copyright and License

Copyright (c) 2015 Sean Callan

Released under the MIT License, which can be found in the repository in [LICENSE](https://github.com/ueberauth/ueberauth/blob/main/strategies/ueberauth_google/LICENSE).
