# Üeberauth Identity

[![Module Version](https://img.shields.io/hexpm/v/ueberauth_identity.svg)](https://hex.pm/packages/ueberauth_identity)
[![Hex Docs](https://img.shields.io/badge/hex-docs-lightgreen.svg)](https://hexdocs.pm/ueberauth_identity/)
[![Total Download](https://img.shields.io/hexpm/dt/ueberauth_identity.svg)](https://hex.pm/packages/ueberauth_identity)
[![License](https://img.shields.io/hexpm/l/ueberauth_identity.svg)](https://github.com/ueberauth/ueberauth/blob/main/strategies/ueberauth_identity/LICENSE.md)
[![Last Updated](https://img.shields.io/github/last-commit/ueberauth/ueberauth.svg?path=strategies%2Fueberauth_identity)](https://github.com/ueberauth/ueberauth/commits/main/strategies/ueberauth_identity)

> A simple username/password strategy for Überauth.

This strategy only collects the submitted credentials. It does **not** check
the password or look up the user: your application must do that in the
callback (see [Security](#security)).

## Installation

1.  Add `:ueberauth_identity` to your list of dependencies in `mix.exs`:

    ```elixir
    def deps do
      [
        {:ueberauth_identity, "~> 0.5"}
      ]
    end
    ```

2.  Add the strategy to your applications:

    ```elixir
    def application do
      [
        applications: [:ueberauth_identity]
      ]
    end
    ```

3.  Add Identity to your Überauth configuration:

    ```elixir
    config :ueberauth, Ueberauth,
      providers: [
        identity: {Ueberauth.Strategy.Identity, [
          callback_methods: ["POST"]
        ]}
      ]
    ```

4.  Include the Überauth plug in your controller:

    ```elixir
    defmodule MyApp.AuthController do
      use MyApp.Web, :controller
      plug Ueberauth
      ...
    end
    ```

5.  Create the request and callback routes if you haven't already. The callback
    takes credentials only by `POST`:

    ```elixir
    scope "/auth", MyApp do
      pipe_through :browser

      get "/identity", AuthController, :request
      post "/identity/callback", AuthController, :identity_callback
    end
    ```

6. Your request phase handler should render a form that posts the login
   information to the callback.

7.  The controller callback must verify the password itself, using the
    `Ueberauth.Auth` struct:

    ```elixir
    def identity_callback(%{assigns: %{ueberauth_auth: auth}} = conn, _params) do
      case MyApp.Accounts.authenticate(auth.uid, auth.credentials.other.password) do
        {:ok, user} ->
          conn
          |> configure_session(renew: true)
          |> put_session(:user_id, user.id)
          |> redirect(to: "/")

        :error ->
          conn
          |> put_flash(:error, "Invalid email or password.")
          |> redirect(to: "/auth/identity")
      end
    end

    def identity_callback(%{assigns: %{ueberauth_failure: _failure}} = conn, _params) do
      conn
      |> put_flash(:error, "Invalid email or password.")
      |> redirect(to: "/auth/identity")
    end
    ```

    with a lookup that takes the same time whether or not the user exists
    (shown with `bcrypt_elixir`):

    ```elixir
    def authenticate(email, password) do
      case Repo.get_by(User, email: email) do
        nil ->
          Bcrypt.no_user_verify()
          :error

        user ->
          if Bcrypt.verify_pass(password, user.hashed_password), do: {:ok, user}, else: :error
      end
    end
    ```

For an example implementation see the [Überauth Example](https://github.com/ueberauth/ueberauth_example) application.

## Security

The strategy does not verify passwords. An `Ueberauth.Auth` in
`conn.assigns.ueberauth_auth` means only that the form was submitted with a
uid and a password. Your application must:

- verify the password against a stored hash with a slow password hash
  (bcrypt, Argon2 or PBKDF2), and run a dummy verification when the user does
  not exist (for example `Bcrypt.no_user_verify/0`) so response times do not
  reveal which accounts exist;
- protect the callback from cross-site request forgery: route it through
  Phoenix's `protect_from_forgery` (the `:browser` pipeline) or turn on the
  [CSRF state check](#csrf-state-check);
- accept the callback only by `POST` (see [Callback method](#callback-method));
- rate limit sign-in attempts per account and per client to slow down
  password guessing;
- renew the session after sign-in (`configure_session(conn, renew: true)`).

## Auth struct

The configured profile fields fill `info` and the `uid`. The password and
password confirmation are in `credentials.other`, for your application to
verify. `extra.raw_info` holds only the configured profile fields, not the
password or other request params.

The callback fails with a `missing_uid` or `missing_password` error when the
uid field or the password is missing, blank or not a string.

## Callback method

The callback accepts credentials only by `POST`, so passwords do not end up in
URLs, browser history or server logs. With the next ueberauth release after
0.11, the callback is routed for `POST` only by default. On ueberauth 0.11,
which routes callbacks by `GET` unless told otherwise, configure the provider
with `callback_methods: ["POST"]` as in the installation steps above. Any other
method fails the callback with an `invalid_method` error. To accept `GET` as
well (not recommended), list it explicitly:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    identity: {Ueberauth.Strategy.Identity, [callback_methods: ["GET", "POST"]]}
  ]
```

## CSRF state check

The form posts back to the callback from your own site, so the strategy does
not check the `state` parameter by default. Without a check, another site can
make a visitor's browser submit the form with the attacker's credentials and
sign them in to the attacker's account (login CSRF).

If the callback is not already covered by CSRF protection such as Phoenix's
`protect_from_forgery`, turn the check on. This is recommended:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    identity: {Ueberauth.Strategy.Identity, [ignores_csrf_attack: false]}
  ]
```

The request phase (`GET /auth/identity` by default) then sets a signed state
cookie and puts the state in `conn.private.ueberauth_state_param`. Render the
login form from that request and include the state as a top-level hidden field
named `state` (not nested under `param_nesting`):

```heex
<input type="hidden" name="state" value={@conn.private.ueberauth_state_param} />
```

The callback fails with a `csrf_attack` error when the `state` field is missing
or does not match the cookie. The cookie expires after 10 minutes and is
cleared on every callback, so after a failed sign-in redirect the user back to
the request phase rather than re-rendering the form. The connection needs a
`secret_key_base` to sign the cookie.

This option needs the next `ueberauth` release after 0.11, which honours
`ignores_csrf_attack: false` in provider options. With ueberauth 0.11 the
strategy raises an `ArgumentError` instead of running without the check.

## Nested form attributes

Sometimes it's convenient to nest the returned params under a namespace. For
example if you're using a "user" form, your params may come back as:

```elixir
%{ "user" => { "email" => "my@email.com" … }
```

If you're using a nested set of attributes like this you'll need to let
Überauth Identity know about it. To do this set an option in your config:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    identity: {Ueberauth.Strategy.Identity, [param_nesting: "user"]}
  ]
```

## Params scrubbing

By default Überauth Identity will be changing empty values from the returned
params to nil.
If you want to disable that behaviour set the following option in your config:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    identity: {Ueberauth.Strategy.Identity, [scrub_params: false]}
  ]
```

## Calling

With the default paths, the login form is served from the request phase,
`GET /auth/identity`, and posts to the callback, `POST /auth/identity/callback`.

## Copyright and License

Copyright (c) 2015 Daniel Neighman

Released under the MIT License, which can be found in the repository in [LICENSE.md](https://github.com/ueberauth/ueberauth/blob/main/strategies/ueberauth_identity/LICENSE.md).
