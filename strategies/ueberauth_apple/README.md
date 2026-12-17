# Ueberauth Apple

[![Hex.pm](https://img.shields.io/hexpm/v/ueberauth_apple)](https://hex.pm/packages/ueberauth_apple)
[![Documentation](https://img.shields.io/badge/hex-docs-blue)](https://hexdocs.pm/ueberauth_apple)
[![Contributor Covenant](https://img.shields.io/badge/Contributor%20Covenant-2.1-4baaaa.svg)](CODE_OF_CONDUCT.md)

Ueberauth plugin for Apple OAuth / _Sign In with Apple_

## What is this?

[Ueberauth](https://github.com/ueberauth/ueberauth) is an authentication framework for Elixir applications that specializes in [OAuth](https://oauth.net/).
This library is one of many [plugins](https://github.com/ueberauth/ueberauth/wiki/List-of-Strategies) (called Strategies) that allow Ueberauth to integrate with different identity providers.
Specifically, this one implements an OAuth integration with Apple, for their _Sign In with Apple_ service.

## Important Notes

Apple's OAuth implementation is different than you may expect.
Please keep the following in mind:

- There are only two scopes available, `name` and `email`, for retrieving personal information about the user signing in.
  Neither scope provides access to any API endpoints; instead they change the data returned during the sign-in process.

- Apple's callback **must** be a form POST to your application (`response_mode: "form_post"`).
  This strategy always requests an ID token (`response_type=code id_token`), and for that Apple only allows `form_post` or `fragment`; a fragment never reaches your server.
  Apple also requires `form_post` whenever scopes are requested.
  The strategy sends `form_post` when scopes are requested, but with no scopes it sends no `response_mode` unless you configure one, so always set `response_mode: "form_post"` and `callback_methods: ["POST"]`, and route `POST` requests to the callback path.
  Accepting POST callbacks requires additional setup with Ueberauth that may not be necessary for other providers.

- Because the callback is a cross-site form POST, any cookies that will be read during the callback phase **must** have `SameSite=None` (and, therefore, `Secure`).
  Otherwise the browser will block them from being sent along with the POST because it is not a top-level navigation.
  The strategy sets these attributes on Ueberauth's state cookie whenever it sends `response_mode=form_post`.

- Apple requires a **Primary App ID** (with the _Sign In with Apple_ capability enabled), **Services ID**, and **Private Key** to be set up in their [Apple Developer Console](https://developer.apple.com/account) before integration can occur.

- Apple OAuth Client Secrets are generated from a Private Key and have a maximum lifetime of six months.

- During callback validation, this strategy verifies ID token signature and registered claims.
  The token `iss` must be `https://appleid.apple.com`, `aud` must match your configured `client_id`, `exp` must be in the future, and `iat` is allowed a small clock skew.
  If `client_id` cannot be determined, callback authentication fails.

- The Ueberauth state is sent to Apple as the ID token `nonce`, and the callback fails unless the token's `nonce` matches the state that Ueberauth verified for this sign-in.
  A token without a `nonce` claim is accepted only when Apple marks it `nonce_supported: false`.

- After exchanging the authorization code, the strategy verifies the ID token returned by Apple's token endpoint the same way and fails the callback unless it identifies the same user (`sub`) as the ID token sent to the callback.

- Users may choose not to share their information with your application, in which case an anonymized private relay email address will be supplied during the callback phase.

- Apple does not supply the user's name in callback responses after the first time.

- Apple does not report which scopes the user granted, so `credentials.scopes` lists the configured `default_scope`, even when an allowed `scope` query param asked for other scopes.

- When Apple redirects back with an `error` param, the failure's `message_key` is that error code (for example `user_cancelled_authorize`), or `auth_failed` if the value does not look like an error code.
  The `message` is fixed text, never copied from the request.

## Quick Start

For detailed instructions, see [Getting Started](guides/getting-started.md).

1. Set up a Services ID and download a Private Key in the [Apple Developer Console](https://developer.apple.com/account).
   See [Getting Started](guides/getting-started.md) or the [official documentation](https://developer.apple.com/sign-in-with-apple/get-started/) for more information

2. Add `:ueberauth_apple` to your list of dependencies in `mix.exs` and run `mix deps.get`:

```elixir
def deps do
  [
    # ...
    {:ueberauth, "~> 0.10"},
    {:ueberauth_apple, "~> 0.7.0"}
  ]
end
```

3. Add this library as a new provider for Ueberauth (see [Getting Started](guides/getting-started.md#provider-configuration) for more information on the available options):

```elixir
config :ueberauth, Ueberauth,
  providers: [
    # Does not retrieve name or email address during sign-in.
    apple: {Ueberauth.Strategy.Apple, callback_methods: ["POST"], response_mode: "form_post"}

    # Alternative configuration: retrieve name and email during sign-in.
    apple: {Ueberauth.Strategy.Apple, callback_methods: ["POST"], default_scope: "name email", response_mode: "form_post"}
  ]
```

4. Configure the provider (see [Getting Started](guides/getting-started.md#oauth-configuration) for more information on generating client secrets):

```elixir
config :ueberauth, Ueberauth.Strategy.Apple.OAuth,
  client_id: System.get_env("APPLE_CLIENT_ID"),
  client_secret: {MyApp.Apple, :client_secret}
```

5. Create a Client Secret generator function.
   (Apple's Client Secrets are generated from a Private Key and have a maximum life of six months.)

6. Integrate Ueberauth with the rest of your application (usually: router and controller).
   See [Getting Started](guides/getting-started.md#plug-integration) or the [Ueberauth Example](https://github.com/ueberauth/ueberauth_example) application.

## Usage

Making a request to `/auth/apple` will redirect to the Apple sign-in page with the relevant query parameters.
The scopes are configured in the provider definition with `default_scope`.
A `scope` query param (`/auth/apple?scope=name%20email`) is ignored unless you allow it, because anyone can put it in a sign-in link.
To let requests choose from a set of scopes, list them in `allowed_scopes`; a request asking for any other scope uses `default_scope`:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    apple: {Ueberauth.Strategy.Apple, callback_methods: ["POST"], default_scope: "name", allowed_scopes: ["name", "email"], response_mode: "form_post"}
  ]
```

`allowed_scopes: :any` accepts any `scope` param, as earlier versions did. With ueberauth 0.11, which has no `Ueberauth.Strategy.Helpers.request_scope/3`, the `scope` query value is always ignored and `allowed_scopes` has no effect.

To guard against client-side request modification, it's important to still check the domain in `info.urls[:website]` within the `Ueberauth.Auth` struct if you want to limit sign-in to a specific domain.

## Email Verification

`info.email` is only set when Apple reports the address as verified (the ID token's `email_verified` claim, which Apple sends as `true` or `"true"`).
Apple may not verify the addresses of Sign in with Apple at Work & School users, so for an unverified address `info.email` is `nil` and apps that look up or link accounts by email are never given an address the user has not proven they control.
The `email` and `email_verified` claims are still available in `extra.raw_info.user`.
Apple recommends identifying users by `sub` (the default `uid`), not by email.

If you only display the address and want it even when it is unverified, opt out:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    apple: {Ueberauth.Strategy.Apple, allow_unverified_email: true, callback_methods: ["POST"], default_scope: "name email", response_mode: "form_post"}
  ]
```

With `uid_field: :email`, the email address becomes the `uid`, so sign-in fails with the `"missing_email"` error unless the ID token carries an address that `info.email` would report: one Apple verified, or any address when `allow_unverified_email: true` is set.
A token without an email address always fails, even with `allow_unverified_email: true`.

## Keeping Tokens Out of URLs and Logs

With `response_mode: "form_post"`, Apple sends the authorization `code` and the `id_token` in the body of a POST request rather than in the callback URL, where web server and proxy access logs, Phoenix request logs, browser history, and `Referer` headers could record them.
When you request no scopes, the strategy sends no `response_mode` unless you configure one, so set it even then:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    apple: {Ueberauth.Strategy.Apple, callback_methods: ["POST"], response_mode: "form_post"}
  ]
```

Your router must then accept `POST` requests on the callback path (see [Getting Started](guides/getting-started.md#plug-integration)).

Also keep these parameters out of Phoenix's request logs:

```elixir
config :phoenix, :filter_parameters, ["password", "id_token", "code", "user"]
```

## Acknowledgments

Thank you to [Loop Social](https://github.com/loopsocial/) for the original implementation of this library.

Thank you to [CodeSandbox](https://github.com/codesandbox/) for updates and maintenance of this library.

## License

Please see [LICENSE](LICENSE) for licensing details.
