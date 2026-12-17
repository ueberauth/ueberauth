defmodule Ueberauth.Strategy.Apple.TokenTest do
  use ExUnit.Case, async: false
  use Mimic

  alias Ueberauth.Strategy.Apple.Token

  @client_id "com.example.my-app"
  @keys_url "https://appleid.apple.com/auth/keys"

  @key_cache {Token, :public_keys}
  @opts [client_id: @client_id, public_keys: {UeberauthApple.Keys, :public_keys, []}]

  setup do
    :persistent_term.erase(@key_cache)
    on_exit(fn -> :persistent_term.erase(@key_cache) end)
  end

  describe "payload/2" do
    test "returns the claims for a valid token" do
      assert {:ok, claims} = Token.payload(sign(), @opts)
      assert claims["sub"] == "uid-abc123"
      assert claims["aud"] == @client_id
      assert claims["email"] == "email-abc123@privaterelay.appleid.com"
    end

    test "requires a client_id" do
      assert {:error, :missing_expected_audience} =
               Token.payload(sign(), public_keys: {UeberauthApple.Keys, :public_keys, []})

      assert {:error, :missing_expected_audience} =
               Token.payload(sign(), [client_id: ""] ++ @opts)
    end

    test "rejects a different audience" do
      assert {:error, :invalid_audience} = Token.payload(sign(%{"aud" => "other"}), @opts)
    end

    test "rejects a missing audience" do
      assert {:error, :invalid_audience} = Token.payload(sign(%{}, ["aud"]), @opts)
    end

    test "rejects a different issuer" do
      assert {:error, :invalid_issuer} =
               Token.payload(sign(%{"iss" => "https://evil.example"}), @opts)
    end

    test "accepts a custom issuer" do
      token = sign(%{"iss" => "https://custom.example"})

      assert {:ok, _} = Token.payload(token, [issuer: "https://custom.example"] ++ @opts)
      assert {:error, :invalid_issuer} = Token.payload(token, @opts)
    end

    test "rejects an expired token" do
      assert {:error, :expired_token} = Token.payload(sign(%{"exp" => now() - 120}), @opts)
    end

    test "accepts a token expired within the clock skew" do
      assert {:ok, _} = Token.payload(sign(%{"exp" => now() - 30}), @opts)
    end

    test "rejects a token without an exp claim" do
      assert {:error, :expired_token} = Token.payload(sign(%{}, ["exp"]), @opts)
    end

    test "rejects a non-integer exp claim" do
      assert {:error, :expired_token} = Token.payload(sign(%{"exp" => "soon"}), @opts)
    end

    test "rejects a token issued in the future" do
      assert {:error, :not_yet_valid_token} =
               Token.payload(sign(%{"iat" => now() + 300}), @opts)
    end

    test "accepts a token without an iat claim" do
      assert {:ok, _} = Token.payload(sign(%{}, ["iat"]), @opts)
    end

    test "rejects a token signed by a different key with the same kid" do
      other = JOSE.JWK.generate_key({:rsa, 2048})

      token =
        other
        |> JOSE.JWT.sign(%{"alg" => "RS256", "kid" => "key-abc123"}, claims())
        |> JOSE.JWS.compact()
        |> elem(1)

      assert {:error, :invalid_signature} = Token.payload(token, @opts)
    end

    test "rejects a token with tampered claims" do
      [header, _payload, signature] = String.split(sign(), ".")

      forged =
        %{"sub" => "someone-else"}
        |> claims()
        |> Jason.encode!()
        |> Base.url_encode64(padding: false)

      assert {:error, :invalid_signature} =
               Token.payload(Enum.join([header, forged, signature], "."), @opts)
    end

    test "rejects a token whose algorithm does not match the key" do
      token =
        "secret"
        |> JOSE.JWK.from_oct()
        |> JOSE.JWT.sign(%{"alg" => "HS256", "kid" => "key-abc123"}, claims())
        |> JOSE.JWS.compact()
        |> elem(1)

      assert {:error, :invalid_signature} = Token.payload(token, @opts)
    end

    test "rejects a token with an unknown kid" do
      token =
        UeberauthApple.Keys.private_key()
        |> JOSE.JWT.sign(%{"alg" => "RS256", "kid" => "unknown-kid"}, claims())
        |> JOSE.JWS.compact()
        |> elem(1)

      assert {:error, :no_matching_key} = Token.payload(token, @opts)
    end

    test "rejects a token that is not a JWT" do
      assert {:error, :malformed_token} = Token.payload("not-a-jwt", @opts)
    end

    test "rejects a token with a known kid and a malformed body" do
      header = Base.url_encode64(~s({"alg":"RS256","kid":"key-abc123"}), padding: false)
      not_json = Base.url_encode64("not-json", padding: false)
      not_object = Base.url_encode64("[]", padding: false)

      for body <- ["!!!.sig", not_json <> ".c2ln", not_object <> ".c2ln", "e30.!!!"] do
        assert {:error, :malformed_token} = Token.payload(header <> "." <> body, @opts)
      end
    end

    test "rejects a token without a kid" do
      token =
        UeberauthApple.Keys.private_key()
        |> JOSE.JWT.sign(%{"alg" => "RS256"}, claims())
        |> JOSE.JWS.compact()
        |> elem(1)

      assert {:error, :missing_key_id} = Token.payload(token, @opts)
    end

    test "propagates a failure to fetch keys" do
      stub(UeberauthApple.Keys, :public_keys, fn -> {:error, :request_error} end)

      assert {:error, :request_error} = Token.payload(sign(), @opts)
    end

    test "checks the nonce when given" do
      assert {:ok, _} = Token.payload(sign(), [nonce: "nonce-abc123"] ++ @opts)
      assert {:error, :invalid_nonce} = Token.payload(sign(), [nonce: "other"] ++ @opts)
    end

    test "does not check the nonce when none is expected" do
      assert {:ok, _} = Token.payload(sign(%{"nonce" => "anything"}), @opts)
    end

    test "rejects a blank expected nonce" do
      assert {:error, :missing_expected_nonce} = Token.payload(sign(), [nonce: ""] ++ @opts)
    end

    test "tolerates a missing nonce when the platform does not support nonces" do
      token = sign(%{"nonce_supported" => false}, ["nonce"])
      assert {:ok, _} = Token.payload(token, [nonce: "expected"] ++ @opts)
    end

    test "rejects a different nonce even when the platform does not support nonces" do
      token = sign(%{"nonce" => "other", "nonce_supported" => false})
      assert {:error, :invalid_nonce} = Token.payload(token, [nonce: "expected"] ++ @opts)
    end

    test "rejects a missing nonce when nonces are supported" do
      token = sign(%{}, ["nonce", "nonce_supported"])
      assert {:error, :invalid_nonce} = Token.payload(token, [nonce: "expected"] ++ @opts)
    end

    test "fetches keys from Apple by default" do
      {:ok, keys} = UeberauthApple.Keys.public_keys()

      expect(HTTPoison, :get, fn @keys_url ->
        {:ok, %HTTPoison.Response{status_code: 200, body: Jason.encode!(%{"keys" => keys})}}
      end)

      assert {:ok, %{"sub" => "uid-abc123"}} = Token.payload(sign(), client_id: @client_id)
    end
  end

  describe "payload/2 with Apple's keys" do
    test "caches the keys between calls" do
      expect_key_fetch(apple_keys())

      assert {:ok, _} = Token.payload(sign(), client_id: @client_id)
      assert {:ok, _} = Token.payload(sign(), client_id: @client_id)
    end

    test "refetches the keys after an hour" do
      cache_keys(apple_keys(), 60 * 60)
      expect_key_fetch(apple_keys())

      assert {:ok, _} = Token.payload(sign(), client_id: @client_id)
    end

    test "refetches the keys once for an unknown kid" do
      cache_keys([%{"kid" => "rotated-out"}], 120)
      expect_key_fetch(apple_keys())

      assert {:ok, _} = Token.payload(sign(), client_id: @client_id)
      assert {:ok, _} = Token.payload(sign(), client_id: @client_id)
    end

    test "refetches for an unknown kid at most once a minute" do
      cache_keys([%{"kid" => "rotated-out"}], 0)
      reject(&HTTPoison.get/1)

      assert {:error, :no_matching_key} = Token.payload(sign(), client_id: @client_id)
    end

    test "does not fetch keys for a malformed token" do
      reject(&HTTPoison.get/1)

      assert {:error, :malformed_token} = Token.payload("not-a-jwt", client_id: @client_id)
    end

    test "does not cache a failed fetch" do
      expect(HTTPoison, :get, fn @keys_url -> {:error, %HTTPoison.Error{reason: :timeout}} end)
      expect_key_fetch(apple_keys())

      assert {:error, :request_error} = Token.payload(sign(), client_id: @client_id)
      assert {:ok, _} = Token.payload(sign(), client_id: @client_id)
    end

    test "calls a configured key function on every call" do
      keys = apple_keys()
      expect(UeberauthApple.Keys, :public_keys, 2, fn -> {:ok, keys} end)
      reject(&HTTPoison.get/1)

      assert {:ok, _} = Token.payload(sign(), @opts)
      assert {:ok, _} = Token.payload(sign(), @opts)
    end
  end

  describe "fetch_public_keys/0" do
    test "returns keys from a successful response" do
      keys = [%{"kid" => "k1"}]

      expect(HTTPoison, :get, fn @keys_url ->
        {:ok, %HTTPoison.Response{status_code: 200, body: Jason.encode!(%{"keys" => keys})}}
      end)

      assert {:ok, ^keys} = Token.fetch_public_keys()
    end

    test "returns :invalid_response for a non-200 status" do
      expect(HTTPoison, :get, fn _ ->
        {:ok, %HTTPoison.Response{status_code: 503, body: ""}}
      end)

      assert {:error, :invalid_response} = Token.fetch_public_keys()
    end

    test "returns :request_error when the request fails" do
      expect(HTTPoison, :get, fn _ -> {:error, %HTTPoison.Error{reason: :timeout}} end)

      assert {:error, :request_error} = Token.fetch_public_keys()
    end

    test "returns the decode error for a body that is not JSON" do
      expect(HTTPoison, :get, fn _ ->
        {:ok, %HTTPoison.Response{status_code: 200, body: "<html>"}}
      end)

      assert {:error, %Jason.DecodeError{}} = Token.fetch_public_keys()
    end

    test "returns :invalid_keys when keys is not a list" do
      expect(HTTPoison, :get, fn _ ->
        {:ok, %HTTPoison.Response{status_code: 200, body: ~s({"keys": "none"})}}
      end)

      assert {:error, :invalid_keys} = Token.fetch_public_keys()
    end

    test "returns :invalid_keys when the body has no keys" do
      expect(HTTPoison, :get, fn _ ->
        {:ok, %HTTPoison.Response{status_code: 200, body: ~s({"other": []})}}
      end)

      assert {:error, :invalid_keys} = Token.fetch_public_keys()
    end
  end

  defp now, do: DateTime.utc_now() |> DateTime.to_unix()

  defp apple_keys do
    {:ok, keys} = UeberauthApple.Keys.public_keys()
    keys
  end

  defp cache_keys(keys, age_seconds) do
    fetched_at = System.monotonic_time(:second) - age_seconds
    :persistent_term.put(@key_cache, {fetched_at, keys})
  end

  defp expect_key_fetch(keys) do
    expect(HTTPoison, :get, fn @keys_url ->
      {:ok, %HTTPoison.Response{status_code: 200, body: Jason.encode!(%{"keys" => keys})}}
    end)
  end

  defp claims(overrides \\ %{}) do
    now = now()

    Map.merge(
      %{
        "aud" => @client_id,
        "email" => "email-abc123@privaterelay.appleid.com",
        "email_verified" => "true",
        "exp" => now + 600,
        "iat" => now - 60,
        "is_private_email" => "true",
        "iss" => "https://appleid.apple.com",
        "nonce" => "nonce-abc123",
        "nonce_supported" => true,
        "sub" => "uid-abc123"
      },
      overrides
    )
  end

  defp sign(overrides \\ %{}, drop \\ []) do
    claims = overrides |> claims() |> Map.drop(drop)

    UeberauthApple.Keys.private_key()
    |> JOSE.JWT.sign(%{"alg" => "RS256", "kid" => "key-abc123"}, claims)
    |> JOSE.JWS.compact()
    |> elem(1)
  end
end
