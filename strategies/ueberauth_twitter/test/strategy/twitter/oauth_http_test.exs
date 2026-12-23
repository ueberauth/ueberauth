defmodule Ueberauth.Strategy.Twitter.OAuthHttpTest do
  # Exercises OAuth against a mocked HTTP layer (the sibling OAuthTest hits the
  # real Twitter API). Mock replaces modules globally, so this cannot be async.
  use ExUnit.Case, async: false

  import Mock

  alias Ueberauth.Strategy.Twitter.OAuth
  alias Ueberauth.Strategy.Twitter.OAuth.ApiError

  # The sibling OAuthTest overwrites the app env without a redirect_uri, so pass one explicitly.
  @opts [redirect_uri: "http://localhost/cb"]

  defp response(status, body, content_type \\ "text/plain"),
    do:
      {:ok,
       %HTTPoison.Response{
         status_code: status,
         body: body,
         headers: [{"content-type", content_type}]
       }}

  defp response_with_header(name, value, body),
    do: {:ok, %HTTPoison.Response{status_code: 200, body: body, headers: [{name, value}]}}

  defp with_http(result, fun) do
    with_mock HTTPoison, get: fn _url, _headers, _opts -> result end do
      fun.()
    end
  end

  describe "ApiError" do
    test "message includes the code when present" do
      assert Exception.message(%ApiError{message: "Rate limit exceeded", code: 88}) ==
               "Rate limit exceeded (Code 88)"
    end

    test "message is left alone without a code" do
      assert Exception.message(%ApiError{message: "Oops", code: nil}) == "Oops"
    end
  end

  describe "request_token/2" do
    test "decodes the token and secret from a form-encoded body" do
      body = "oauth_token=tok&oauth_token_secret=sec&oauth_callback_confirmed=true"

      with_http(response(200, body), fn ->
        assert OAuth.request_token([], redirect_uri: "http://localhost/cb") ==
                 {:ok, {"tok", "sec"}}
      end)
    end

    test "returns an ApiError for a JSON errors body" do
      body = ~s({"errors":[{"message":"Bad request","code":215}]})

      with_http(response(400, body, "application/json;charset=utf-8"), fn ->
        assert {:error, %ApiError{message: "Bad request", code: 215}} =
                 OAuth.request_token([], @opts)
      end)
    end

    test "returns the reason of a transport error as a string" do
      with_http({:error, %HTTPoison.Error{reason: :econnrefused}}, fn ->
        assert OAuth.request_token([], @opts) == {:error, "econnrefused"}
      end)
    end

    test "returns a non-atom transport error reason as a string" do
      with_http(
        {:error, %HTTPoison.Error{reason: {:tls_alert, {:handshake_failure, ~c"x"}}}},
        fn ->
          assert {:error, reason} = OAuth.request_token([], @opts)
          assert reason =~ "tls_alert"
        end
      )
    end

    test "returns an error for a malformed JSON body instead of raising" do
      with_http(response(400, "{not json", "application/json"), fn ->
        assert OAuth.request_token([], @opts) == {:error, "invalid_json"}
      end)
    end

    test "returns an error for an unexpected response" do
      with_http(response(500, "boom"), fn ->
        assert OAuth.request_token([], @opts) == {:error, ~s(500: "boom")}
      end)
    end

    test "request_token!/2 raises the status and body of a non-JSON error" do
      body = ~s(<errors><error code="415">Callback URL not approved</error></errors>)

      with_http(response(403, body, "application/xml"), fn ->
        assert_raise RuntimeError, ~r/403: .*Callback URL not approved/, fn ->
          OAuth.request_token!([], @opts)
        end
      end)
    end

    test "request_token!/2 raises the ApiError" do
      body = ~s({"errors":[{"message":"Bad request","code":215}]})

      with_http(response(400, body, "application/json"), fn ->
        assert_raise ApiError, ~r/Bad request \(Code 215\)/, fn ->
          OAuth.request_token!([], @opts)
        end
      end)
    end
  end

  describe "access_token/3" do
    test "returns the access token and secret" do
      with_http(response(200, "oauth_token=a&oauth_token_secret=b"), fn ->
        assert OAuth.access_token({"t", "s"}, "verifier") == {:ok, {"a", "b"}}
        assert OAuth.access_token!({"t", "s"}, "verifier") == {"a", "b"}
      end)
    end

    test "a 401 becomes a descriptive error" do
      with_http(response(401, "denied"), fn ->
        assert OAuth.access_token({"t", "s"}, "verifier") == {:error, ~s(401: "denied")}
      end)
    end
  end

  describe "get/3" do
    test "signs and decodes JSON responses" do
      with_http(response(200, ~s({"id_str":"1"}), "application/json"), fn ->
        assert {:ok, %{body: %{"id_str" => "1"}}} =
                 OAuth.get("/1.1/account/verify_credentials.json", {"t", "s"})
      end)
    end

    test "decodes JSON when the Content-Type header name is capitalised" do
      result = response_with_header("Content-Type", "application/json", ~s({"id_str":"1"}))

      with_http(result, fn ->
        assert {:ok, %{body: %{"id_str" => "1"}}} =
                 OAuth.get("/1.1/account/verify_credentials.json", {"t", "s"})
      end)
    end

    test "decodes JSON when the Content-Type header name is upper case" do
      result =
        response_with_header(
          "CONTENT-TYPE",
          "Application/JSON; charset=utf-8",
          ~s({"id_str":"1"})
        )

      with_http(result, fn ->
        assert {:ok, %{body: %{"id_str" => "1"}}} =
                 OAuth.get("/1.1/account/verify_credentials.json", {"t", "s"})
      end)
    end

    test "leaves a body that is not JSON undecoded" do
      result = response_with_header("Content-Type", "application/jsonp", ~s({"id_str":"1"}))

      with_http(result, fn ->
        assert {:ok, %{body: ~s({"id_str":"1"})}} =
                 OAuth.get("/1.1/account/verify_credentials.json", {"t", "s"})
      end)
    end

    test "resolves relative endpoints against the configured site" do
      test_pid = self()

      with_mock HTTPoison,
        get: fn url, _headers, _opts ->
          send(test_pid, {:url, url})
          response(200, "")
        end do
        OAuth.get("/1.1/foo.json", [], {"t", "s"})
        assert_received {:url, "https://api.twitter.com/1.1/foo.json"}
      end
    end
  end

  describe "authorize_url!/2" do
    test "builds the authorize url with the request token" do
      assert OAuth.authorize_url!({"tok", "sec"}) ==
               "https://api.twitter.com/oauth/authorize?oauth_token=tok"
    end

    test "honours the site option" do
      assert OAuth.authorize_url!({"tok", "sec"}, site: "https://example.test") ==
               "https://example.test/oauth/authorize?oauth_token=tok"
    end
  end
end
