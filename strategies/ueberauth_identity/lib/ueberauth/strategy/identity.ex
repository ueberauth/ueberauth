defmodule Ueberauth.Strategy.Identity do
  @moduledoc """
  A username/password strategy for Ueberauth.

  The strategy only collects the submitted credentials. It does **not** check
  the password or look up the user. Your application must:

    * verify the password against a stored hash with a slow password hash
      (bcrypt, Argon2 or PBKDF2), and run a dummy verification when the user
      does not exist (for example `Bcrypt.no_user_verify/0`) so response times
      do not reveal which accounts exist;
    * protect the callback from cross-site request forgery: route it through
      Phoenix's `protect_from_forgery` or turn on the CSRF state check below;
    * accept the callback only by `POST` (see "Callback method" below);
    * rate limit sign-in attempts per account and per client;
    * renew the session after sign-in.

  ## Auth struct

  The configured profile fields fill `info` and the `uid`. The password and
  password confirmation are in `credentials.other`, for your application to
  verify. `extra.raw_info` holds only the configured profile fields, not the
  password or other request params.

  The callback fails with a `missing_uid` or `missing_password` error when the
  uid field or the password is missing, blank or not a string.

  ## Callback method

  The callback accepts credentials only by `POST`, so passwords do not end up
  in URLs, browser history or server logs. With the next ueberauth release
  after 0.11, the callback is routed for `POST` only by default. On ueberauth
  0.11, which routes callbacks by GET unless told otherwise, configure the
  provider with `callback_methods: ["POST"]`:

      config :ueberauth, Ueberauth,
        providers: [
          identity: {Ueberauth.Strategy.Identity, [callback_methods: ["POST"]]}
        ]

  Any other method fails the callback with an `invalid_method` error. To
  accept `GET` as well (not recommended), list it explicitly:
  `callback_methods: ["GET", "POST"]`.

  ## CSRF state check

  The form posts back to the callback from your own site, so the strategy
  does not check the `state` parameter by default
  (`ignores_csrf_attack: true`). Without a check, another site can make a
  visitor's browser submit the form with the attacker's credentials and sign
  them in to the attacker's account (login CSRF).

  If the callback is not already covered by CSRF protection such as Phoenix's
  `protect_from_forgery`, turn the check on with `ignores_csrf_attack: false`.
  This is recommended:

      config :ueberauth, Ueberauth,
        providers: [
          identity: {Ueberauth.Strategy.Identity, [ignores_csrf_attack: false]}
        ]

  The request phase (`GET /auth/identity` by default) then sets a signed state
  cookie and puts the state in `conn.private.ueberauth_state_param`. Render the
  login form from that request and include the state as a top-level hidden
  field named `state` (not nested under `param_nesting`):

      <input type="hidden" name="state" value={@conn.private.ueberauth_state_param} />

  The callback fails with a `csrf_attack` error when the `state` field is
  missing or does not match the cookie. The cookie expires after 10 minutes
  and is cleared on every callback, so after a failed sign-in redirect the
  user back to the request phase rather than re-rendering the form. The
  connection needs a `secret_key_base` to sign the cookie.

  This option needs the next `ueberauth` release after 0.11, which honours
  `ignores_csrf_attack: false` in provider options. With ueberauth 0.11 the
  strategy raises an `ArgumentError` instead of running without the check.
  """

  use Ueberauth.Strategy,
    callback_methods: ["POST"],
    ignores_csrf_attack: true,
    uid_field: :email,
    email_field: :email,
    name_field: :name,
    first_name_field: :first_name,
    last_name_field: :last_name,
    nickname_field: :nickname,
    phone_field: :phone,
    location_field: :location,
    description_field: :description,
    birthday_field: :birthday,
    password_field: :password,
    password_confirmation_field: :password_confirmation,
    param_nesting: nil,
    scrub_params: true

  alias Ueberauth.Auth.Info
  alias Ueberauth.Auth.Credentials
  alias Ueberauth.Auth.Extra

  @info_fields [
    :uid_field,
    :email_field,
    :name_field,
    :first_name_field,
    :last_name_field,
    :nickname_field,
    :phone_field,
    :location_field,
    :description_field,
    :birthday_field
  ]

  def handle_request!(conn) do
    ensure_csrf_check_supported!(conn)
  end

  def handle_callback!(conn) do
    conn = ensure_csrf_check_supported!(conn)

    cond do
      not allowed_method?(conn) ->
        set_errors!(conn, [error("invalid_method", "The credentials were sent with a method that is not allowed")])

      blank?(param_for(conn, :uid_field)) ->
        set_errors!(conn, [error("missing_uid", "No uid was given")])

      blank?(param_for(conn, :password_field)) ->
        set_errors!(conn, [error("missing_password", "No password was given")])

      true ->
        conn
    end
  end

  def uid(conn) do
    param_for(conn, :uid_field)
  end

  def info(conn) do
    struct(
      Info,
      email: param_for(conn, :email_field),
      name: param_for(conn, :name_field),
      first_name: param_for(conn, :first_name_field),
      last_name: param_for(conn, :last_name_field),
      nickname: param_for(conn, :nickname_field),
      phone: param_for(conn, :phone_field),
      location: param_for(conn, :location_field),
      description: param_for(conn, :description_field),
      birthday: param_for(conn, :birthday_field)
    )
  end

  def credentials(conn) do
    struct(
      Credentials,
      other: %{
        password: param_for(conn, :password_field),
        password_confirmation: param_for(conn, :password_confirmation_field)
      }
    )
  end

  # Only the configured profile fields: the request params also hold the
  # password and anything else the client chose to send.
  def extra(conn) do
    params = field_params(conn)

    raw_info =
      for field <- @info_fields,
          key = to_string(option(conn, field)),
          value = Map.get(params, key),
          is_binary(value),
          into: %{},
          do: {key, value}

    struct(Extra, raw_info: raw_info)
  end

  # Older versions of ueberauth read `ignores_csrf_attack` only from the
  # strategy, so they would silently skip a check the application asked for.
  defp ensure_csrf_check_supported!(conn) do
    if option(conn, :ignores_csrf_attack) == false and not csrf_opt_in_supported?() do
      raise ArgumentError,
            "ignores_csrf_attack: false needs a version of ueberauth that " <>
              "supports enabling the state check in provider options"
    end

    conn
  end

  defp csrf_opt_in_supported? do
    Code.ensure_loaded?(Ueberauth.Strategy) and
      function_exported?(Ueberauth.Strategy, :ignores_csrf_attack?, 2)
  end

  # Ueberauth 0.11 routes callbacks by the provider's `callback_methods` and
  # defaults to GET, so the strategy itself rejects methods the application
  # did not list. Without a `callback_methods` provider option only POST is
  # accepted, which keeps passwords out of URLs and logs.
  defp allowed_method?(conn) do
    allowed =
      conn
      |> option(:callback_methods)
      |> Enum.map(&String.upcase(to_string(&1)))

    conn.method in allowed
  end

  # Blank values count as missing even with `scrub_params: false`.
  defp blank?(nil), do: true
  defp blank?(param), do: scrub?(param)

  defp option(conn, name) do
    Keyword.get(options(conn), name, Keyword.get(default_options(), name))
  end

  defp param_for(conn, name) do
    conn
    |> field_params()
    |> Map.get(to_string(option(conn, name)))
    |> string_param()
    |> scrub_param(option(conn, :scrub_params))
  end

  # Params such as `email[]=x` or `password[a]=x` decode to lists and maps.
  defp string_param(param) when is_binary(param), do: param
  defp string_param(_param), do: nil

  # The params that hold the form fields, after `param_nesting`.
  defp field_params(conn) do
    field_params(conn.params, option(conn, :param_nesting))
  end

  defp field_params(params, nil), do: params

  defp field_params(params, nesting) do
    nesting
    |> List.wrap()
    |> Enum.reduce(params, &nested_params/2)
  end

  # A client can send a string where the nesting expects a map (`user=x`).
  defp nested_params(key, params) do
    case Map.get(params, to_string(key)) do
      nested when is_map(nested) -> nested
      _ -> %{}
    end
  end

  defp scrub_param(param, false), do: param

  defp scrub_param(param, _) do
    if scrub?(param), do: nil, else: param
  end

  defp scrub?(" " <> rest), do: scrub?(rest)
  defp scrub?(""), do: true
  defp scrub?(_), do: false
end
