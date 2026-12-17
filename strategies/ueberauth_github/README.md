# Überauth GitHub

[![Build Status](https://travis-ci.org/ueberauth/ueberauth_github.svg?branch=master)](https://travis-ci.org/ueberauth/ueberauth_github)
[![Module Version](https://img.shields.io/hexpm/v/ueberauth_github.svg)](https://hex.pm/packages/ueberauth_github)
[![Hex Docs](https://img.shields.io/badge/hex-docs-lightgreen.svg)](https://hexdocs.pm/ueberauth_github/)
[![Total Download](https://img.shields.io/hexpm/dt/ueberauth_github.svg)](https://hex.pm/packages/ueberauth_github)
[![License](https://img.shields.io/hexpm/l/ueberauth_github.svg)](https://github.com/ueberauth/ueberauth/blob/main/strategies/ueberauth_github/LICENSE)
[![Last Updated](https://img.shields.io/github/last-commit/ueberauth/ueberauth.svg?path=strategies%2Fueberauth_github)](https://github.com/ueberauth/ueberauth/commits/main/strategies/ueberauth_github)

> GitHub OAuth2 strategy for Überauth.

## Installation

1.  Setup your application at [GitHub Developer](https://developer.github.com).

2.  Add `:ueberauth_github` to your list of dependencies in `mix.exs`:

    ```elixir
    def deps do
      [
        {:ueberauth_github, "~> 0.8"}
      ]
    end
    ```

3.  Add GitHub to your Überauth configuration:

    ```elixir
    config :ueberauth, Ueberauth,
      providers: [
        github: {Ueberauth.Strategy.Github, []}
      ]
    ```

4.  Update your provider configuration:

    ```elixir
    config :ueberauth, Ueberauth.Strategy.Github.OAuth,
      client_id: System.get_env("GITHUB_CLIENT_ID"),
      client_secret: System.get_env("GITHUB_CLIENT_SECRET")
    ```

    Or, to read the client credentials at runtime:

    ```elixir
    config :ueberauth, Ueberauth.Strategy.Github.OAuth,
      client_id: {:system, "GITHUB_CLIENT_ID"},
      client_secret: {:system, "GITHUB_CLIENT_SECRET"}
    ```

5.  Include the Überauth plug in your router:

    ```elixir
    defmodule MyApp.Router do
      use MyApp.Web, :router

      pipeline :browser do
        plug Ueberauth
        ...
       end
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

7.  Your controller needs to implement callbacks to deal with `Ueberauth.Auth`
    and `Ueberauth.Failure` responses.

For an example implementation see the [Überauth Example](https://github.com/ueberauth/ueberauth_example) application.

## Calling

Depending on the configured url you can initiate the request through:

    /auth/github

By default the requested scope is `"user:email"`, which grants read access to
the user's email addresses so that a verified address can be returned (see
[Email Addresses](#email-addresses)). To request only public information, set
`default_scope: ""`. GitHub then does not share the user's email addresses, so
`email` in the returned `%Ueberauth.Auth.Info{}` is `nil` (or the noreply
address with `allow_private_emails: true`).
See more at [GitHub's OAuth Documentation](https://developer.github.com/apps/building-integrations/setting-up-and-registering-oauth-apps/about-scopes-for-oauth-apps/).

Scope is configured in your configuration:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    github: {Ueberauth.Strategy.Github, [default_scope: "user,public_repo,notifications"]}
  ]
```

A `scope` query value on the request path (`/auth/github?scope=user:email%20public_repo`)
is ignored unless you allow it, because anyone can put it in a sign-in link and
make users grant broader access than your app needs. To let requests choose
from a set of scopes, list them in `allowed_scopes`; a request asking for any
other scope gets `default_scope`:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    github: {Ueberauth.Strategy.Github, [allowed_scopes: ["user:email", "public_repo"]]}
  ]
```

Scopes in the query value may be separated by spaces or commas
(`?scope=user:email,public_repo` works too); an allowed value is sent to GitHub
space-separated, as GitHub documents it.

`allowed_scopes: :any` accepts any `scope` query value, as earlier versions did. With ueberauth 0.11, which has no `Ueberauth.Strategy.Helpers.request_scope/3`, the `scope` query value is always ignored and `allowed_scopes` has no effect.

It is also possible to disable the sending of the `redirect_uri` to GitHub.
This is particularly useful when your production application sits behind a
proxy that handles SSL connections. In this case, the `redirect_uri` sent by
`Ueberauth` will start with `http` instead of `https`, and if you configured
your GitHub OAuth application's callback URL to use HTTPS, GitHub will throw an
`uri_mismatch` error.

To prevent `Ueberauth` from sending the `redirect_uri`, you should add the
following to your configuration:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    github: {Ueberauth.Strategy.Github, [send_redirect_uri: false]}
  ]
```

## Email Addresses

`email` in `%Ueberauth.Auth.Info{}` is only ever an address that GitHub reports
as verified in its [list of the user's email addresses](https://docs.github.com/en/rest/users/emails#list-email-addresses-for-the-authenticated-user).
Reading that list needs the `user:email` (or `user`) scope.

- The verified primary address is used first.
- Otherwise the public profile email is used, but only if the list shows it as
  verified.
- Otherwise `email` is `nil`. This includes the case where the list cannot be
  read, for example without the `user:email` scope: GitHub does not document
  that the public profile email is verified, so it is not used on its own.

The full list, including each address's `verified` and `primary` flags, is in
`auth.extra.raw_info.user["emails"]` when GitHub returned it.

Earlier versions returned the public profile email or the primary address
without checking whether GitHub had verified it. Do not find or link accounts by
an email address that the provider has not verified.

## Private Emails

GitHub now allows you to keep your email address private. If you don't mind
that you won't know a users email address you can specify
`allow_private_emails`. When no verified address is available, this will set
the users email as `id+username@users.noreply.github.com`.

```elixir
config :ueberauth, Ueberauth,
  providers: [
    github: {Ueberauth.Strategy.Github, [allow_private_emails: true]}
  ]
```

## Copyright and License

Copyright (c) 2015 Daniel Neighman

This library is released under the MIT License. See the [LICENSE](./LICENSE) file
