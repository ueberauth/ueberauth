defmodule Ueberauth.Strategy.Twitter.OAuth.Internal do
  @moduledoc """
  A layer to handle OAuth signing, etc.
  """

  def get(url, extraparams, {consumer_key, consumer_secret, _}, token \\ "", token_secret \\ "") do
    creds =
      OAuther.credentials(
        consumer_key: consumer_key,
        consumer_secret: consumer_secret,
        token: token,
        token_secret: token_secret
      )

    {header, params} =
      "get"
      |> OAuther.sign(url, extraparams, creds)
      |> OAuther.header()

    response = HTTPoison.get(url, [header, {"Accept", "application/json"}], params: params)

    response
    |> decode_body()
  end

  def decode_body({:ok, response}) do
    if json?(response.headers) do
      decode_json(response)
    else
      {:ok, response}
    end
  end

  def decode_body(other), do: other

  def params_decode(resp) do
    URI.decode_query(resp)
  end

  def token(params) do
    params["oauth_token"]
  end

  def token_secret(params) do
    params["oauth_token_secret"]
  end

  # Header names are case-insensitive, and hackney keeps the case the server
  # sent (`Content-Type` over HTTP/1.1). The media type is case-insensitive too
  # and may carry parameters such as `; charset=utf-8`.
  defp json?(headers) do
    Enum.any?(headers, fn {name, value} ->
      String.downcase(name) == "content-type" and json_media_type?(value)
    end)
  end

  defp json_media_type?(content_type) do
    media_type =
      content_type
      |> String.split(";", parts: 2)
      |> hd()
      |> String.trim()
      |> String.downcase()

    media_type == "application/json"
  end

  defp decode_json(response) do
    case Ueberauth.json_library().decode(response.body) do
      {:ok, json_body} -> {:ok, %{response | body: json_body}}
      {:error, _} -> {:error, %HTTPoison.Error{reason: :invalid_json}}
    end
  end
end
