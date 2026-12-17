defmodule Ueberauth.Strategy.VK.OAuth do
  @moduledoc ~S"""
  OAuth2 for VK.

  Add `client_id` and `client_secret` to your configuration:

      config :ueberauth, Ueberauth.Strategy.VK.OAuth,
        client_id: System.get_env("VK_APP_ID"),
        client_secret: System.get_env("VK_APP_SECRET")
  """
  use OAuth2.Strategy

  alias OAuth2.Client
  alias OAuth2.Strategy.AuthCode

  @defaults [
    strategy: __MODULE__,
    site: "https://api.vk.com/method",
    authorize_url: "https://oauth.vk.com/authorize",
    token_url: "https://oauth.vk.com/access_token"
  ]

  @doc """
  Construct a client for requests to vk.com

  This will be setup automatically for you in `Ueberauth.Strategy.VK`.
  These options are only useful for usage outside the normal callback phase
  of Ueberauth.
  """
  def client(opts \\ []) do
    config = Application.get_env(:ueberauth, Ueberauth.Strategy.VK.OAuth)

    @defaults
    |> Keyword.merge(config)
    |> Keyword.merge(opts)
    |> Client.new()
    |> Client.put_serializer("application/json", Ueberauth.json_library())
  end

  @doc """
  Provides the authorize url for the request phase of Ueberauth.
  No need to call this usually.
  """
  def authorize_url!(params \\ [], opts \\ []) do
    opts
    |> client()
    |> Client.authorize_url!(params)
  end

  def get_token!(params \\ [], opts \\ []) do
    opts
    |> client()
    |> Client.get_token!(params)
  end

  @doc """
  Exchanges the authorization code for an access token.

  Returns `{:ok, token}`, or `{:error, {error, description}}` when VK rejects
  the code, returns a response without an access token, or cannot be reached.
  """
  def get_access_token(params \\ [], opts \\ []) do
    case opts |> client() |> Client.get_token(params) do
      {:ok, %Client{token: token}} ->
        check_token(token)

      {:error, %OAuth2.Response{body: %{"error" => error} = body}} when is_binary(error) ->
        token_error(body)

      {:error, %OAuth2.Response{status_code: status_code}} ->
        {:error, {"OAuth2", "unexpected status #{status_code}"}}

      {:error, %OAuth2.Error{reason: reason}} ->
        {:error, {"OAuth2", reason_message(reason)}}
    end
  end

  @doc false
  # A message for an `OAuth2.Error` reason, which can be any term.
  def reason_message(reason) when is_binary(reason) or is_atom(reason), do: to_string(reason)
  def reason_message(reason), do: inspect(reason)

  # Strategy Callbacks

  def authorize_url(client, params) do
    AuthCode.authorize_url(client, params)
  end

  def get_token(client, params, headers) do
    client
    |> put_param(:client_secret, client.client_secret)
    |> put_header("Accept", "application/json")
    |> AuthCode.get_token(params, headers)
  end

  # VK's token response always carries the user_id. A response without it,
  # such as an HTML error page that oauth2 turns into a token, is not a token.
  defp check_token(%{access_token: access_token, other_params: %{"user_id" => _}} = token)
       when is_binary(access_token) and access_token != "" do
    {:ok, permanent_token(token)}
  end

  defp check_token(token), do: token_error(token.other_params)

  # VK sends expires_in 0 for tokens that do not expire (the offline scope).
  # oauth2 drops the raw expires_in and sets expires_at to now + expires_in,
  # so a token that "expires" no later than now, right after the exchange,
  # had expires_in 0 (or less) and is treated as non-expiring.
  defp permanent_token(%{expires_at: expires_at} = token) when is_integer(expires_at) do
    if expires_at <= System.os_time(:second), do: %{token | expires_at: nil}, else: token
  end

  defp permanent_token(token), do: token

  defp token_error(%{"error" => error} = body) when is_binary(error) do
    {:error, {error, description(body["error_description"])}}
  end

  defp token_error(_body), do: {:error, {"invalid_token_response", "VK returned no access token"}}

  defp description(description) when is_binary(description), do: description
  defp description(_description), do: ""
end
