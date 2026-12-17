defmodule Ueberauth.Strategy.Slack.OAuth do
  @moduledoc false
  use OAuth2.Strategy

  @defaults [
    strategy: __MODULE__,
    site: "https://slack.com/api",
    authorize_url: "https://slack.com/oauth/authorize",
    token_url: "https://slack.com/api/oauth.access"
  ]

  def client(opts \\ []) do
    slack_config = Application.get_env(:ueberauth, Ueberauth.Strategy.Slack.OAuth)

    client_opts =
      @defaults
      |> Keyword.merge(slack_config)
      |> Keyword.merge(opts)

    json_library = Ueberauth.json_library()

    client_opts
    |> OAuth2.Client.new()
    |> OAuth2.Client.put_serializer("application/json", json_library)
  end

  def get(token, url, params \\ %{}, headers \\ [], opts \\ []) do
    url = to_url(client(), url, params)
    headers = headers ++ [authorization: "Bearer #{token.access_token}"]

    OAuth2.Client.get(client(), url, headers, opts)
  end

  def authorize_url!(params \\ [], opts \\ []) do
    opts
    |> client
    |> OAuth2.Client.authorize_url!(params)
  end

  @doc """
  Exchanges the code for an access token.

  Returns `{:ok, token}`, or `{:error, {message_key, message}}` with fixed
  messages that never include the response body or headers.
  """
  def get_access_token(params \\ [], options \\ %{}) do
    headers = Map.get(options, :headers, [])
    options = Map.get(options, :options, [])
    client_options = Keyword.get(options, :client_options, [])

    client_options
    |> client()
    |> OAuth2.Client.get_token(params, headers, options)
    |> token_result()
  end

  @doc false
  def reason_message(reason) when is_atom(reason), do: Atom.to_string(reason)
  def reason_message(_reason), do: "Request to Slack failed"

  # Slack's documented oauth.access success responses do not all include "ok",
  # so only "ok": false is an error. A response body that is not JSON becomes an
  # access token with no other params, so a token without any other field (Slack
  # always returns at least the granted scope) is rejected too.
  defp token_result({:ok, %OAuth2.Client{token: token}}), do: check_token(token)

  defp token_result({:error, %OAuth2.Error{reason: reason}}),
    do: {:error, {"OAuth2", reason_message(reason)}}

  defp token_result(_result), do: {:error, {"OAuth2", "Slack token request failed"}}

  @doc false
  # Returns {:ok, token} for a usable token response, else {:error, {key, message}}.
  def check_token(%OAuth2.AccessToken{} = token) do
    %{access_token: access_token, other_params: other_params} = token

    if present?(access_token) and other_params["ok"] != false and other_params != %{} do
      {:ok, token}
    else
      {:error, token_error(other_params)}
    end
  end

  def check_token(_token), do: {:error, {"OAuth2", "No access token received"}}

  defp present?(value), do: is_binary(value) and value != ""

  defp token_error(%{"error" => error} = params) when is_binary(error) and error != "" do
    case params["error_description"] do
      description when is_binary(description) -> {error, description}
      _description -> {error, "Slack returned an error"}
    end
  end

  defp token_error(_params), do: {"OAuth2", "No access token received"}

  # Strategy Callbacks

  def authorize_url(client, params) do
    OAuth2.Strategy.AuthCode.authorize_url(client, params)
  end

  # OAuth2.Strategy.AuthCode sends the client credentials with HTTP Basic auth,
  # so the secret is not repeated in the request body.
  def get_token(client, params, headers) do
    client
    |> put_header("Accept", "application/json")
    |> OAuth2.Strategy.AuthCode.get_token(params, headers)
  end

  defp endpoint("/" <> _path = endpoint, client), do: client.site <> endpoint
  defp endpoint(endpoint, _client), do: endpoint

  defp to_url(client, endpoint, params) do
    client_endpoint =
      client
      |> Map.get(endpoint, endpoint)
      |> endpoint(client)

    final_endpoint =
      if params do
        client_endpoint <> "?" <> URI.encode_query(params)
      else
        client_endpoint
      end

    final_endpoint
  end
end
