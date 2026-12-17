defmodule Ueberauth.Strategy.Apple.Token do
  @apple_issuer "https://appleid.apple.com"
  @public_key_url "https://appleid.apple.com/auth/keys"
  @clock_skew_seconds 60
  @key_cache {__MODULE__, :public_keys}
  @key_cache_ttl_seconds 60 * 60
  @key_refetch_interval_seconds 60

  @moduledoc """
  Provides helpers for working with Apple-generated tokens.

  Apple provides a public list of keys that may be used for token signing at #{@public_key_url}.
  Additional documentation about the Identity Token issued by Apple can be found
  [here](https://developer.apple.com/documentation/signinwithapplejs/authorizationi/id_token).
  """

  @typedoc "ID Token supplied by the Apple Auth API"
  @type t :: String.t()

  @typedoc "Public Key used by Apple to sign ID Tokens"
  @type public_key :: map

  @doc """
  Decode an ID Token provided by the Apple Auth API.

  ## Options

    * `:client_id`: The expected audience of the token. This is required.

    * `:issuer`: The expected issuer of the token. Defaults to `#{inspect(@apple_issuer)}`.

    * `:public_keys`: `{Module, :function, args}` to call in order to get a list of public keys.
      The returned data must be in the form `{:ok, keys}` where `keys` is a list of maps matching
      the structure found at #{@public_key_url}. The function is called on every call to
      `payload/2`, so cache the keys yourself if you set it. Defaults to requesting Apple's keys
      with HTTPoison and caching them for one hour. If a token names a key that is not in the
      cache, the keys are requested again, at most once a minute.

    * `:nonce`: The expected value of the token's `nonce` claim. When given, a token whose `nonce`
      claim differs is rejected, as is a token without a `nonce` claim unless it also carries
      `nonce_supported: false`. A blank value is rejected with `:missing_expected_nonce`. When
      omitted, the `nonce` claim is not checked: pass it whenever your authorization request sent
      a nonce, otherwise a captured token can be replayed. `Ueberauth.Strategy.Apple` always
      passes the verified Ueberauth state here.

  """
  @spec payload(t, keyword) :: {:ok, map} | {:error, term}
  def payload(id_token, opts \\ []) do
    with {:ok, key} <- public_key(id_token, Keyword.get(opts, :public_keys)),
         {:ok, fields} <- verify_signature(key, id_token) do
      validate_claims(fields, opts)
    end
  end

  @doc false
  @spec fetch_public_keys :: {:ok, [public_key]} | {:error, term}
  def fetch_public_keys do
    with {:ok, %HTTPoison.Response{status_code: 200, body: body}} <-
           HTTPoison.get(@public_key_url),
         {:ok, response} <- Ueberauth.json_library().decode(body),
         %{"keys" => keys} when is_list(keys) <- response do
      {:ok, keys}
    else
      {:ok, %HTTPoison.Response{}} -> {:error, :invalid_response}
      {:error, %HTTPoison.Error{}} -> {:error, :request_error}
      {:error, reason} -> {:error, reason}
      _ -> {:error, :invalid_keys}
    end
  end

  @spec public_key(t, mfa | nil) :: {:ok, public_key} | {:error, term}
  defp public_key(id_token, nil) do
    with {:ok, kid} <- key_id(id_token), do: cached_public_key(kid)
  end

  defp public_key(id_token, {key_mod, key_fun, key_args}) do
    with {:ok, keys} <- apply(key_mod, key_fun, key_args), do: choose_key(keys, id_token)
  end

  # Apple's keys are cached for an hour. A kid that is not in the cache may be a newly rotated
  # key, so refetch, but not more than once a minute: the kid comes from an unverified token.
  @spec cached_public_key(String.t()) :: {:ok, public_key} | {:error, term}
  defp cached_public_key(kid) do
    now = System.monotonic_time(:second)

    case :persistent_term.get(@key_cache, nil) do
      {fetched_at, keys} when now - fetched_at < @key_cache_ttl_seconds ->
        find_cached_key(keys, kid, now - fetched_at)

      _expired_or_missing ->
        fetch_and_find_key(kid)
    end
  end

  @spec find_cached_key([public_key], String.t(), integer) :: {:ok, public_key} | {:error, term}
  defp find_cached_key(keys, kid, age) do
    case find_key(keys, kid) do
      {:error, :no_matching_key} when age >= @key_refetch_interval_seconds ->
        fetch_and_find_key(kid)

      result ->
        result
    end
  end

  @spec fetch_and_find_key(String.t()) :: {:ok, public_key} | {:error, term}
  defp fetch_and_find_key(kid) do
    with {:ok, keys} <- fetch_public_keys() do
      :persistent_term.put(@key_cache, {System.monotonic_time(:second), keys})
      find_key(keys, kid)
    end
  end

  @spec verify_signature(public_key, t) ::
          {:ok, map} | {:error, :invalid_signature | :malformed_token}
  defp verify_signature(key, id_token) do
    case JOSE.JWT.verify_strict(key, [key["alg"]], id_token) do
      {true, %JOSE.JWT{fields: fields}, _jws} when is_map(fields) -> {:ok, fields}
      {false, _jwt, _jws} -> {:error, :invalid_signature}
      _error -> {:error, :malformed_token}
    end
  rescue
    _error -> {:error, :malformed_token}
  end

  @spec choose_key([public_key], t) ::
          {:ok, public_key} | {:error, :malformed_token | :missing_key_id | :no_matching_key}
  defp choose_key(keys, id_token) do
    with {:ok, kid} <- key_id(id_token), do: find_key(keys, kid)
  end

  @spec find_key([public_key], String.t()) :: {:ok, public_key} | {:error, :no_matching_key}
  defp find_key(keys, kid) do
    case Enum.find(keys, fn x -> x["kid"] == kid end) do
      nil -> {:error, :no_matching_key}
      key -> {:ok, key}
    end
  end

  @spec key_id(t) :: {:ok, String.t()} | {:error, :malformed_token | :missing_key_id}
  defp key_id(id_token) when is_binary(id_token) do
    case JOSE.JWT.peek_protected(id_token) do
      %JOSE.JWS{fields: %{"kid" => kid}} when is_binary(kid) -> {:ok, kid}
      _protected -> {:error, :missing_key_id}
    end
  rescue
    _error -> {:error, :malformed_token}
  end

  defp key_id(_id_token), do: {:error, :malformed_token}

  @spec validate_claims(map, keyword) :: {:ok, map} | {:error, term}
  defp validate_claims(fields, opts) do
    with :ok <- validate_issuer(fields, Keyword.get(opts, :issuer, @apple_issuer)),
         :ok <- validate_audience(fields, Keyword.get(opts, :client_id)),
         :ok <- validate_issued_time(fields),
         :ok <- validate_expiration_time(fields),
         :ok <- validate_nonce(fields, Keyword.get(opts, :nonce)) do
      {:ok, fields}
    end
  end

  # Apple documentation:
  #
  # The audience registered claim identifies the recipient of the identity token. Because the
  # token is for your app, the value is the client_id from your developer account.
  #
  @spec validate_audience(map, String.t() | nil) ::
          :ok | {:error, :missing_expected_audience | :invalid_audience}
  defp validate_audience(_fields, nil), do: {:error, :missing_expected_audience}
  defp validate_audience(_fields, ""), do: {:error, :missing_expected_audience}
  defp validate_audience(%{"aud" => expected_audience}, expected_audience), do: :ok
  defp validate_audience(_fields, _expected_audience), do: {:error, :invalid_audience}

  # Apple documentation:
  #
  # The expiration time registered claim identifies the time that the identity token expires, in
  # the number of seconds since the Unix epoch in UTC. The value must be greater than the current
  # date and time when verifying the token.
  #
  @spec validate_expiration_time(map) :: :ok | {:error, :expired_token}
  defp validate_expiration_time(%{"exp" => exp}) when is_integer(exp) do
    if exp > System.os_time(:second) - @clock_skew_seconds do
      :ok
    else
      {:error, :expired_token}
    end
  end

  defp validate_expiration_time(_fields), do: {:error, :expired_token}

  # Apple does not issue an `nbf` claim, so we validate the `iat` claim instead (if present).
  #
  @spec validate_issued_time(map) :: :ok | {:error, :not_yet_valid_token}
  defp validate_issued_time(%{"iat" => iat}) when is_integer(iat) do
    if iat <= System.os_time(:second) + @clock_skew_seconds do
      :ok
    else
      {:error, :not_yet_valid_token}
    end
  end

  defp validate_issued_time(_fields), do: :ok

  # Apple documentation:
  #
  # The issuer registered claim identifies the principal that issues the identity token. Because
  # Apple generates the token, the value is https://appleid.apple.com.
  #
  @spec validate_issuer(map, String.t()) :: :ok | {:error, :invalid_issuer}
  defp validate_issuer(%{"iss" => expected_issuer}, expected_issuer), do: :ok
  defp validate_issuer(_fields, _expected_issuer), do: {:error, :invalid_issuer}

  # Apple documentation:
  #
  # nonce
  #
  # A string for associating a client session with the identity token. This value mitigates replay
  # attacks and is present only if you pass it in the authorization request.
  #
  # nonce_supported
  #
  # A Boolean value that indicates whether the transaction is on a platform that supports
  # anti-replay values. If you send an anti-replay value in the authorization request, but don’t
  # see the anti-replay value claim in the identity token, check this claim to determine how to
  # proceed. If this claim returns true, treat nonce as mandatory and fail the transaction;
  # otherwise, you can proceed treating the anti-replay value as optional.
  #
  # A token that carries a `nonce` claim must always match. Only a token without one may rely on
  # `nonce_supported: false`.
  #
  @spec validate_nonce(map, String.t() | nil) ::
          :ok | {:error, :missing_expected_nonce | :invalid_nonce}
  defp validate_nonce(_fields, nil), do: :ok
  defp validate_nonce(_fields, ""), do: {:error, :missing_expected_nonce}
  defp validate_nonce(%{"nonce" => expected_nonce}, expected_nonce), do: :ok
  defp validate_nonce(%{"nonce" => _other_nonce}, _expected_nonce), do: {:error, :invalid_nonce}
  defp validate_nonce(%{"nonce_supported" => false}, _expected_nonce), do: :ok
  defp validate_nonce(_fields, _expected_nonce), do: {:error, :invalid_nonce}
end
