defmodule Ueberauth.Strategy.Twitter do
  @moduledoc """
  Twitter Strategy for Überauth.
  """

  use Ueberauth.Strategy, uid_field: :id_str

  alias Ueberauth.Auth.Credentials
  alias Ueberauth.Auth.Extra
  alias Ueberauth.Auth.Info
  alias Ueberauth.Strategy.Twitter.OAuth

  @doc """
  Handles initial request for Twitter authentication.
  """
  def handle_request!(conn) do
    params = with_state_param([], conn)
    token = OAuth.request_token!([], redirect_uri: callback_url(conn, params))

    conn
    |> put_session(:twitter_token, token)
    |> redirect!(OAuth.authorize_url!(token))
  end

  @doc """
  Handles the callback from Twitter.
  """
  def handle_callback!(%Plug.Conn{params: %{"oauth_verifier" => oauth_verifier}} = conn) do
    case verified_request_token(conn) do
      {:ok, token} -> exchange_token(conn, token, oauth_verifier)
      {:error, error} -> set_errors!(conn, [error])
    end
  end

  @doc false
  def handle_callback!(conn) do
    set_errors!(conn, [error("missing_code", "No code received")])
  end

  @doc false
  def handle_cleanup!(conn) do
    conn
    |> put_private(:twitter_user, nil)
    |> put_session(:twitter_token, nil)
  end

  @doc """
  Fetches the uid field from the response.
  """
  def uid(conn) do
    uid_field =
      conn
      |> option(:uid_field)
      |> to_string

    conn.private.twitter_user[uid_field]
  end

  @doc """
  Includes the credentials from the twitter response.
  """
  def credentials(conn) do
    {token, secret} = conn.private.twitter_token

    %Credentials{token: token, secret: secret}
  end

  @doc """
  Fetches the fields to populate the info section of the `Ueberauth.Auth` struct.
  """
  def info(conn) do
    user = conn.private.twitter_user

    %Info{
      email: user["email"],
      image: user["profile_image_url_https"],
      name: user["name"],
      nickname: user["screen_name"],
      description: user["description"],
      location: user["location"],
      urls: %{
        Twitter: "https://twitter.com/#{user["screen_name"]}",
        Website: user["url"]
      }
    }
  end

  @doc """
  Stores the raw information (including the token) obtained from the twitter callback.
  """
  def extra(conn) do
    {token, _secret} = get_session(conn, :twitter_token)

    %Extra{
      raw_info: %{
        token: token,
        user: conn.private.twitter_user
      }
    }
  end

  defp exchange_token(conn, token, oauth_verifier) do
    case OAuth.access_token(token, oauth_verifier) do
      {:ok, access_token} -> fetch_user(conn, access_token)
      {:error, reason} -> set_errors!(conn, [token_error(reason)])
    end
  end

  defp token_error(%OAuth.ApiError{code: code, message: message}) when is_binary(message),
    do: error(to_string(code || "access_token_error"), message)

  defp token_error(reason) when is_binary(reason), do: error("access_token_error", reason)
  defp token_error(_reason), do: error("access_token_error", "Unexpected response from Twitter")

  # The oauth_token Twitter sends back must be the request token this session
  # started with, otherwise a verifier from another flow could be redeemed.
  defp verified_request_token(conn) do
    with {:ok, {token, _secret} = request_token} <- session_request_token(conn),
         true <- same_token?(conn.params["oauth_token"], token) do
      {:ok, request_token}
    else
      {:error, error} -> {:error, error}
      false -> {:error, error("invalid_token", "oauth_token does not match the request token")}
    end
  end

  defp session_request_token(conn) do
    case get_session(conn, :twitter_token) do
      {token, secret} = request_token when is_binary(token) and is_binary(secret) ->
        {:ok, request_token}

      _ ->
        {:error, error("missing_token", "No request token found in the session")}
    end
  end

  defp same_token?(callback_token, session_token) when is_binary(callback_token),
    do: Plug.Crypto.secure_compare(callback_token, session_token)

  defp same_token?(_callback_token, _session_token), do: false

  defp fetch_user(conn, token) do
    params = [{"include_entities", false}, {"skip_status", true}, {"include_email", true}]

    case OAuth.get("/1.1/account/verify_credentials.json", params, token) do
      {:ok, %{status_code: 401, body: _, headers: _}} ->
        set_errors!(conn, [error("token", "unauthorized")])

      {:ok, %{status_code: status_code, body: user, headers: _}}
      when status_code in 200..399 and is_map(user) ->
        conn
        |> put_private(:twitter_token, token)
        |> put_private(:twitter_user, user)

      {:ok, %{status_code: status_code, body: _, headers: _}} when status_code in 200..399 ->
        set_errors!(conn, [error("invalid_user", "Unexpected user response from Twitter")])

      {:ok, %{status_code: _, body: body, headers: _}} ->
        set_errors!(conn, [error("token", api_error_message(body))])

      {:error, reason} ->
        set_errors!(conn, [error("token", transport_error_message(reason))])
    end
  end

  defp api_error_message(%{"errors" => [%{"message" => message} | _]}) when is_binary(message),
    do: message

  defp api_error_message(_body), do: "Unexpected response from Twitter"

  defp transport_error_message(%{reason: reason}) when is_binary(reason) or is_atom(reason),
    do: to_string(reason)

  defp transport_error_message(_reason), do: "Request to Twitter failed"

  defp option(conn, key) do
    default = Keyword.get(default_options(), key)

    conn
    |> options
    |> Keyword.get(key, default)
  end
end
