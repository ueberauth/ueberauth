# Überauth Twitter

[![Module Version](https://img.shields.io/hexpm/v/ueberauth_twitter.svg)](https://hex.pm/packages/ueberauth_twitter)
[![Hex Docs](https://img.shields.io/badge/hex-docs-lightgreen.svg)](https://hexdocs.pm/ueberauth_twitter/)
[![Total Download](https://img.shields.io/hexpm/dt/ueberauth_twitter.svg)](https://hex.pm/packages/ueberauth_twitter)
[![License](https://img.shields.io/hexpm/l/ueberauth_twitter.svg)](https://github.com/ueberauth/ueberauth/blob/main/strategies/ueberauth_twitter/LICENSE.md)
[![Last Updated](https://img.shields.io/github/last-commit/ueberauth/ueberauth.svg?path=strategies%2Fueberauth_twitter)](https://github.com/ueberauth/ueberauth/commits/main/strategies/ueberauth_twitter)

> Twitter strategy for Überauth.

_Note_: Sessions are required for this strategy.

## Installation

1. Setup your application at [Twitter Developers](https://dev.twitter.com/).

2.  Add `:ueberauth_twitter` to your list of dependencies in `mix.exs`:

    ```elixir
    def deps do
      [
        {:ueberauth_twitter, "~> 0.4"}
      ]
    end
    ```

3.  Add Twitter to your Überauth configuration:

    ```elixir
    config :ueberauth, Ueberauth,
      providers: [
        twitter: {Ueberauth.Strategy.Twitter, []}
      ]
    ```

4.  Update your provider configuration:

    ```elixir
    config :ueberauth, Ueberauth.Strategy.Twitter.OAuth,
      consumer_key: System.get_env("TWITTER_CONSUMER_KEY"),
      consumer_secret: System.get_env("TWITTER_CONSUMER_SECRET")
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

7. Your controller needs to implement callbacks to deal with `Ueberauth.Auth`
   and `Ueberauth.Failure` responses.

For an example implementation see the [Überauth Example](https://github.com/ueberauth/ueberauth_example) application.

## Calling

Depending on the configured url you can initiate the request through:

    /auth/twitter

## Callback URL configuration

By default, Überauth builds the callback URL from the incoming request. With the
Phoenix routes above, the callback path is `/auth/twitter/callback`.

To set a fixed URL, add `:callback_url` to the Twitter provider in step 3 of
[Installation](#installation).

```elixir
config :ueberauth, Ueberauth,
  providers: [
    twitter: {Ueberauth.Strategy.Twitter,
              [callback_url: "https://app.example.com/auth/twitter/callback"]}
  ]
```

Register the callback URL in your Twitter developer application settings. The
strategy adds the OAuth `state` parameter automatically, so omit it from both
Überauth's configuration and the URL you register with Twitter.

If Twitter returns error code `415`, check that the scheme, hostname, port, and
path of the callback URL match the URL approved for your application.

### Development mode

For local development, you can register these values with Twitter.

    Website - http://127.0.0.1
    Callback URL - http://127.0.0.1:4000/auth/twitter/callback

`localhost` and `127.0.0.1` are different hostnames. With the default callback
URL and the settings above, start sign-in at `http://127.0.0.1:4000/auth/twitter`.

## Copyright and License

Copyright (c) 2015 Sean Callan

This library is released under the MIT License. See the [LICENSE.md](./LICENSE.md) file
for further details.
