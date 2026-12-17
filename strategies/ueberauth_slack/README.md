# Überauth Slack

> Slack OAuth2 strategy for Überauth.

## Installation

1. Setup your application at [Slack API](https://api.slack.com).

1. Add `:ueberauth_slack` to your list of dependencies in `mix.exs`:

    ```elixir
    def deps do
      [{:ueberauth_slack, "~> 0.7"}]
    end
    ```

1. Add the strategy to your applications:

    ```elixir
    def application do
      [applications: [:ueberauth_slack]]
    end
    ```

1. Add Slack to your Überauth configuration:

    ```elixir
    config :ueberauth, Ueberauth,
      providers: [
        slack: {Ueberauth.Strategy.Slack, []}
      ]
    ```

    You can optionally restrict authentication to one team by providing its team ID. [Find your Slack team ID here](https://api.slack.com/methods/auth.test/test). Note that this is NOT your team's Slack domain name!
    Slack may let users authorize with another workspace, so the strategy checks the team ID Slack returns and fails the callback with `"invalid_team"` when it differs or is missing.

    ```elixir
    config :ueberauth, Ueberauth,
      providers: [
        slack: {Ueberauth.Strategy.Slack, [team: "0ABCDEF"]}
      ]
    ```

1.  Update your provider configuration:

    ```elixir
    config :ueberauth, Ueberauth.Strategy.Slack.OAuth,
      client_id: System.get_env("SLACK_CLIENT_ID"),
      client_secret: System.get_env("SLACK_CLIENT_SECRET")
    ```

1.  Include the Überauth plug in your controller:

    ```elixir
    defmodule MyApp.AuthController do
      use MyApp.Web, :controller
      plug Ueberauth
      ...
    end
    ```

1.  Create the request and callback routes if you haven't already:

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

Depending on the configured url you can initiate the request through:

    /auth/slack

By default the requested scope is "users:read". Set another scope in your configuration:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    slack: {Ueberauth.Strategy.Slack, [default_scope: "users:read,users:write"]}
  ]
```

The `scope` query parameter (`/auth/slack?scope=users:read,team:read`) is ignored unless you list the scopes a request may ask for in `allowed_scopes`, because anyone can put it in a sign-in link:

```elixir
config :ueberauth, Ueberauth,
  providers: [
    slack: {Ueberauth.Strategy.Slack, [allowed_scopes: ["users:read", "team:read"]]}
  ]
```

A request asking for a scope that is not listed gets `default_scope`. `allowed_scopes: :any` accepts any `scope` parameter, as earlier versions did. Scopes may be separated by commas or spaces and are sent to Slack comma-separated. `allowed_scopes` needs a version of `ueberauth` with `Ueberauth.Strategy.Helpers.request_scope/3`; with older versions the parameter is always ignored.

## UID

Slack user ids are only unique within a workspace, so the uid is the team id
and the user id joined by a colon, for example `"T0001:U0001"`. The two ids are
also in `extra.raw_info.team_id` and `extra.raw_info.user_id`.

Set `uid_field: :user_id` to use the Slack user id alone (only when every user
belongs to one workspace), or `uid_field: :email` to use the profile email
(not recommended, see below). Other values fail the callback with
`"invalid_uid_field"`.

With `uid_field: :email` the callback fails with `"missing_email"` when Slack
returns no email; reading it needs the `users:read.email` scope as well as
`users:read`. Slack's `users.info` and `users.identity` do not say whether the
email is verified, so email uids are not recommended.

### Migrating from 0.7

Earlier versions used the profile email as the uid by default and accepted any
`Ueberauth.Auth.Info` field, such as `:nickname`. Accounts stored under those
uids will not match the new uid. To move them over, look the account up by the
new uid first and, when there is none, by the old value once, then store the new
uid on the account:

```elixir
def find_account(%Ueberauth.Auth{uid: uid, info: info}) do
  Repo.get_by(Account, slack_uid: uid) || migrate_account(info.email, uid)
end
```

Be careful with the old value: Slack's `users.info` and `users.identity` do not
say whether the profile email is verified, and users can change their nickname.
A matching email from another workspace is not proof that it is the same person,
so migrate by email only when sign-in is limited to your workspace with the
`team` option, and never migrate by nickname.

## License

Please see [LICENSE](https://github.com/ueberauth/ueberauth/blob/main/strategies/ueberauth_slack/LICENSE) for licensing details.

