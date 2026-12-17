defmodule Ueberauth.Strategy.AppleTest do
  use ExUnit.Case, async: false
  use Mimic
  import Plug.Conn
  import Plug.Test

  alias Ueberauth.Strategy.Apple

  @provider {Apple,
             [
               callback_methods: ["POST"],
               default_scope: "name email",
               public_keys: {UeberauthApple.Keys, :public_keys, []}
             ]}

  setup do
    OAuth2.Client
    |> stub(:get_token, fn _client, _params ->
      {:ok,
       %OAuth2.Client{
         token: %OAuth2.AccessToken{
           access_token: "access-abc123",
           expires_at: 1_662_751_328,
           other_params: %{
             "id_token" => sign_id_token(%{}, ["nonce"])
           },
           refresh_token: "refresh-abc123",
           token_type: "Bearer"
         }
       }}
    end)

    :ok
  end

  describe "handle_request!/1" do
    setup do
      conn =
        conn(:get, "/auth/apple", %{})
        |> put_private(:ueberauth_request_options, %{
          callback_methods: ["POST"],
          callback_params: nil,
          callback_path: "/auth/apple/callback",
          callback_port: nil,
          callback_scheme: nil,
          callback_url: "https://my-app.example.com/auth/apple/callback",
          options: [
            callback_url: "https://my-app.example.com/auth/apple/callback",
            default_scope: "name email",
            callback_methods: ["POST"]
          ],
          request_path: "/auth/apple",
          request_port: nil,
          request_scheme: nil,
          strategy: Ueberauth.Strategy.Apple,
          strategy_name: :apple
        })
        |> put_private(:ueberauth_state_param, "state-abc123")
        |> put_resp_cookie("ueberauth.state_param.apple", "state-abc123")

      %{conn: conn}
    end

    test "redirects to Apple sign-in", %{conn: conn} do
      conn = Apple.handle_request!(conn)
      assert {302, headers, _body} = sent_resp(conn)
      assert %{"location" => sign_in_page} = Enum.into(headers, %{})
      assert sign_in_page =~ "https://appleid.apple.com/auth/authorize"
    end

    # Scopes

    test "ignores the scope parameter by default", %{conn: conn} do
      conn = %{conn | params: %{"scope" => "email"}}
      query = conn |> Apple.handle_request!() |> redirect_query()
      assert query["scope"] == "name email"
    end

    test "uses an allowed scope parameter", %{conn: conn} do
      conn =
        put_strategy_options(%{conn | params: %{"scope" => "email"}},
          default_scope: "name",
          allowed_scopes: ["name", "email"]
        )

      query = conn |> Apple.handle_request!() |> redirect_query()
      assert query["scope"] == "email"
      assert query["response_mode"] == "form_post"
    end

    test "uses the default scope when the scope parameter is not allowed", %{conn: conn} do
      conn =
        put_strategy_options(%{conn | params: %{"scope" => "email openid"}},
          default_scope: "name",
          allowed_scopes: ["name", "email"]
        )

      query = conn |> Apple.handle_request!() |> redirect_query()
      assert query["scope"] == "name"
    end

    test "uses GET callbacks when no scopes are used", %{conn: conn} do
      conn =
        put_strategy_options(%{conn | params: %{"scope" => ""}},
          default_scope: "name email",
          allowed_scopes: :any
        )

      conn = Apple.handle_request!(conn)
      assert {302, headers, _body} = sent_resp(conn)
      assert %{"location" => sign_in_page} = Enum.into(headers, %{})
      refute sign_in_page =~ "response_mode"
    end

    test "uses POST callbacks when scopes are used", %{conn: conn} do
      conn = Apple.handle_request!(conn)
      assert {302, headers, _body} = sent_resp(conn)
      assert %{"location" => sign_in_page} = Enum.into(headers, %{})
      assert sign_in_page =~ "response_mode=form_post"
    end

    # Nonce (Ueberauth State)

    test "sets state cookie and uses it as nonce", %{conn: conn} do
      conn = Apple.handle_request!(conn)
      assert {_status, headers, _body} = sent_resp(conn)
      assert %{"location" => sign_in_page, "set-cookie" => cookie} = Enum.into(headers, %{})
      assert cookie =~ "ueberauth.state_param.apple=state-abc123"
      assert cookie =~ "secure"
      assert cookie =~ "SameSite=None"

      # We use "nonce" as an anti-replay mechanism.
      assert sign_in_page =~ "nonce=state-abc123"

      # Ueberauth requires uses "state" as a CSRF protection mechanism.
      assert sign_in_page =~ "state=state-abc123"
    end

    test "forces SameSite=None and Secure cookies for POST callbacks", %{conn: conn} do
      conn = Apple.handle_request!(conn)
      assert {_status, headers, _body} = sent_resp(conn)
      assert %{"set-cookie" => cookie} = Enum.into(headers, %{})
      assert cookie =~ "secure"
      assert cookie =~ "SameSite=None"
    end

    # Client

    test "sets client ID based on configuration", %{conn: conn} do
      conn = Apple.handle_request!(conn)
      assert {302, headers, _body} = sent_resp(conn)
      assert %{"location" => sign_in_page} = Enum.into(headers, %{})
      assert sign_in_page =~ "client_id=com.example.my-app"
    end

    # Redirect URI

    test "sets redirect URI based on configuration", %{conn: conn} do
      conn = Apple.handle_request!(conn)
      assert {302, headers, _body} = sent_resp(conn)
      assert %{"location" => sign_in_page} = Enum.into(headers, %{})

      assert sign_in_page =~
               "redirect_uri=https%3A%2F%2Fmy-app.example.com%2Fauth%2Fapple%2Fcallback"
    end
  end

  describe "handle_callback!/1" do
    setup do
      conn =
        conn(:post, "/auth/apple/callback", %{
          "code" => "code-abc123",
          "id_token" => "token-abc123",
          # Core has already checked the state against the signed state cookie.
          "state" => "nonce-abc123"
        })
        |> put_private(:ueberauth_request_options, %{
          callback_methods: ["POST"],
          callback_params: nil,
          callback_path: "/auth/apple/callback",
          callback_port: nil,
          callback_scheme: nil,
          callback_url: "https://my-app.example.com/auth/apple/callback",
          options: [
            callback_url: "https://my-app.example.com/auth/apple/callback",
            default_scope: "name email",
            callback_methods: ["POST"],
            public_keys: {UeberauthApple.Keys, :public_keys, []}
          ],
          request_path: "/auth/apple",
          request_port: nil,
          request_scheme: nil,
          strategy: Ueberauth.Strategy.Apple,
          strategy_name: :apple
        })

      token = sign_id_token()

      %{conn: conn, token: token}
    end

    test "handles an error response", %{conn: conn} do
      conn = %{conn | params: %{"error" => "some error"}}
      conn = Apple.handle_callback!(conn)
      assert conn.assigns[:ueberauth_failure]
    end

    test "retrieves Apple user and token", %{conn: conn, token: token} do
      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)
      assert %OAuth2.AccessToken{access_token: "access-abc123"} = conn.private[:apple_token]

      assert conn.private[:apple_user] == %{
               "email" => "email-abc123@privaterelay.appleid.com",
               "email_verified" => "true",
               "uid" => "uid-abc123"
             }
    end

    test "ignores forged email in unsigned user param when id_token has no email claim", %{
      conn: conn
    } do
      token = sign_id_token(%{}, ["email", "email_verified", "is_private_email"])

      forged_user =
        Jason.encode!(%{
          "email" => "ceo@victim-corp.example",
          "name" => %{"firstName" => "Victim", "lastName" => "CEO"}
        })

      conn = %{
        conn
        | params: Map.merge(conn.params, %{"id_token" => token, "user" => forged_user})
      }

      conn = Apple.handle_callback!(conn)

      refute conn.assigns[:ueberauth_failure]
      assert Apple.uid(conn) == "uid-abc123"

      assert %Ueberauth.Auth.Info{
               email: nil,
               first_name: "Victim",
               last_name: "CEO"
             } = Apple.info(conn)

      assert conn.private[:apple_user] == %{
               "uid" => "uid-abc123",
               "name" => %{"firstName" => "Victim", "lastName" => "CEO"}
             }

      refute Map.has_key?(Apple.extra(conn).raw_info.user, "email")
    end

    test "prefers id_token email over unsigned user param email", %{conn: conn, token: token} do
      forged_user =
        Jason.encode!(%{
          "email" => "ceo@victim-corp.example",
          "name" => %{"firstName" => "Jane", "lastName" => "Doe"}
        })

      conn = %{
        conn
        | params: Map.merge(conn.params, %{"id_token" => token, "user" => forged_user})
      }

      conn = Apple.handle_callback!(conn)

      assert Apple.info(conn).email == "email-abc123@privaterelay.appleid.com"
      assert Apple.info(conn).first_name == "Jane"
      assert Apple.info(conn).last_name == "Doe"
    end

    test "ignores arbitrary keys and forged uid in unsigned user param", %{
      conn: conn,
      token: token
    } do
      forged_user =
        Jason.encode!(%{
          "uid" => "victim-uid",
          "sub" => "victim-sub",
          "admin" => true,
          "name" => %{"firstName" => "Jane", "extra" => "ignored"}
        })

      conn = %{
        conn
        | params: Map.merge(conn.params, %{"id_token" => token, "user" => forged_user})
      }

      conn = Apple.handle_callback!(conn)

      assert conn.private[:apple_user] == %{
               "email" => "email-abc123@privaterelay.appleid.com",
               "email_verified" => "true",
               "uid" => "uid-abc123",
               "name" => %{"firstName" => "Jane"}
             }
    end

    test "handles malformed or unexpected user param without crashing", %{
      conn: conn,
      token: token
    } do
      for bad_user <- ["not-json", "[]", "null", ~s({"name":"not-a-map"}), %{"email" => "x"}] do
        bad_conn = %{
          conn
          | params: Map.merge(conn.params, %{"id_token" => token, "user" => bad_user})
        }

        result = Apple.handle_callback!(bad_conn)

        refute result.assigns[:ueberauth_failure]

        assert %Ueberauth.Auth.Info{
                 email: "email-abc123@privaterelay.appleid.com",
                 first_name: nil,
                 last_name: nil
               } = Apple.info(result)
      end
    end

    test "rejects callback with invalid issuer", %{conn: conn} do
      token = sign_id_token(%{"iss" => "https://evil.example"})
      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert conn.assigns[:ueberauth_failure]

      assert [
               %{
                 message: "Error while reading authentication token",
                 message_key: "invalid_issuer"
               }
             ] =
               conn.assigns.ueberauth_failure.errors
    end

    test "rejects callback with invalid audience", %{conn: conn} do
      token = sign_id_token(%{"aud" => "com.example.other-app"})
      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert conn.assigns[:ueberauth_failure]

      assert [
               %{
                 message: "Error while reading authentication token",
                 message_key: "invalid_audience"
               }
             ] = conn.assigns.ueberauth_failure.errors
    end

    test "allows callback with expired token within clock skew", %{conn: conn} do
      now = DateTime.utc_now() |> DateTime.to_unix()
      token = sign_id_token(%{"exp" => now - 55})
      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      refute conn.assigns[:ueberauth_failure]
    end

    test "rejects callback with expired token", %{conn: conn} do
      now = DateTime.utc_now() |> DateTime.to_unix()
      token = sign_id_token(%{"exp" => now - 65})
      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert conn.assigns[:ueberauth_failure]

      assert [
               %{
                 message: "Error while reading authentication token",
                 message_key: "expired_token"
               }
             ] =
               conn.assigns.ueberauth_failure.errors
    end

    test "rejects callback with null-signed token", %{conn: conn} do
      JOSE.unsecured_signing(true)

      now = DateTime.utc_now() |> DateTime.to_unix()

      claims = %{
        "aud" => "com.example.my-app",
        "email" => "email-abc123@privaterelay.appleid.com",
        "email_verified" => "true",
        "exp" => now + 600,
        "iat" => now - 60,
        "is_private_email" => "true",
        "iss" => "https://appleid.apple.com",
        "nonce" => "nonce-abc123",
        "nonce_supported" => true,
        "sub" => "uid-abc123"
      }

      kid = UeberauthApple.Keys.private_key().fields["kid"]

      token =
        JOSE.JWT.sign(%JOSE.JWK{}, %{"alg" => "none", "typ" => "JWT", "kid" => kid}, claims)
        |> JOSE.JWS.compact()
        |> elem(1)

      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert conn.assigns[:ueberauth_failure]

      assert [
               %{
                 message: "Error while reading authentication token",
                 message_key: "invalid_signature"
               }
             ] =
               conn.assigns.ueberauth_failure.errors
    end

    test "accepts callback when iat is within skew", %{conn: conn} do
      now = DateTime.utc_now() |> DateTime.to_unix()
      token = sign_id_token(%{"iat" => now + 30})
      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert %OAuth2.AccessToken{access_token: "access-abc123"} = conn.private[:apple_token]
    end

    test "rejects callback when iat is beyond skew", %{conn: conn} do
      now = DateTime.utc_now() |> DateTime.to_unix()
      token = sign_id_token(%{"iat" => now + 120})
      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert conn.assigns[:ueberauth_failure]

      assert [
               %{
                 message: "Error while reading authentication token",
                 message_key: "not_yet_valid_token"
               }
             ] = conn.assigns.ueberauth_failure.errors
    end

    test "rejects callback when expected audience is unavailable", %{conn: conn, token: token} do
      original_oauth_config = Application.get_env(:ueberauth, Ueberauth.Strategy.Apple.OAuth, [])

      on_exit(fn ->
        Application.put_env(:ueberauth, Ueberauth.Strategy.Apple.OAuth, original_oauth_config)
      end)

      oauth_config_without_client_id = Keyword.delete(original_oauth_config, :client_id)

      Application.put_env(
        :ueberauth,
        Ueberauth.Strategy.Apple.OAuth,
        oauth_config_without_client_id
      )

      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert conn.assigns[:ueberauth_failure]

      assert [
               %{
                 message: "Error while reading authentication token",
                 message_key: "missing_expected_audience"
               }
             ] = conn.assigns.ueberauth_failure.errors
    end

    test "rejects callback when nonce is supported but does not match", %{conn: conn} do
      token = sign_id_token(%{"nonce" => "nonce-xyz789"})
      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert conn.assigns[:ueberauth_failure]

      assert [
               %{
                 message: "Error while reading authentication token",
                 message_key: "invalid_nonce"
               }
             ] = conn.assigns.ueberauth_failure.errors
    end

    test "accepts a token without a nonce when nonce is not supported", %{conn: conn} do
      token = sign_id_token(%{"nonce_supported" => false}, ["nonce"])
      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert %OAuth2.AccessToken{access_token: "access-abc123"} = conn.private[:apple_token]
    end

    test "rejects callback without a state to check the nonce against", %{conn: conn} do
      for params <- [Map.delete(conn.params, "state"), %{conn.params | "state" => ""}] do
        conn = %{conn | params: %{params | "id_token" => sign_id_token()}}
        conn = Apple.handle_callback!(conn)

        assert [%{message_key: "missing_nonce"}] = conn.assigns.ueberauth_failure.errors
        refute conn.private[:apple_token]
      end
    end

    test "includes user details sent on first sign-in", %{conn: conn, token: token} do
      user =
        Jason.encode!(%{
          "name" => %{"firstName" => "Ada", "lastName" => "Lovelace"},
          "email" => "ignored@example.com"
        })

      conn = %{conn | params: Map.merge(conn.params, %{"id_token" => token, "user" => user})}
      conn = Apple.handle_callback!(conn)

      # Claims from the verified token win over the unverified user payload.
      assert conn.private[:apple_user] == %{
               "name" => %{"firstName" => "Ada", "lastName" => "Lovelace"},
               "email" => "email-abc123@privaterelay.appleid.com",
               "email_verified" => "true",
               "uid" => "uid-abc123"
             }

      assert %Ueberauth.Auth.Info{
               email: "email-abc123@privaterelay.appleid.com",
               first_name: "Ada",
               last_name: "Lovelace"
             } = Apple.info(conn)
    end

    test "handles a token without an email claim", %{conn: conn} do
      token = sign_id_token(%{}, ["email"])
      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert conn.private[:apple_user] == %{"email_verified" => "true", "uid" => "uid-abc123"}
      assert %Ueberauth.Auth.Info{email: nil} = Apple.info(conn)
    end

    test "reports an email that Apple verified", %{conn: conn} do
      for verified <- [true, "true"] do
        assert callback_email(conn, %{"email_verified" => verified}) ==
                 "email-abc123@privaterelay.appleid.com"
      end
    end

    test "does not report an email that Apple did not verify", %{conn: conn} do
      for verified <- [false, "false", nil, "TRUE", 1] do
        assert callback_email(conn, %{"email_verified" => verified}) == nil
      end
    end

    test "does not report an email without an email_verified claim", %{conn: conn} do
      token = sign_id_token(%{}, ["email_verified"])
      conn = Apple.handle_callback!(%{conn | params: %{conn.params | "id_token" => token}})

      refute conn.assigns[:ueberauth_failure]
      assert Apple.uid(conn) == "uid-abc123"
      assert Apple.info(conn).email == nil
    end

    test "keeps an unverified email in extra", %{conn: conn} do
      token = sign_id_token(%{"email_verified" => false})
      conn = Apple.handle_callback!(%{conn | params: %{conn.params | "id_token" => token}})

      assert Apple.uid(conn) == "uid-abc123"
      assert Apple.info(conn).email == nil

      assert %{"email" => "email-abc123@privaterelay.appleid.com", "email_verified" => false} =
               Apple.extra(conn).raw_info.user
    end

    test "uses a verified email as the uid when uid_field is :email", %{conn: conn} do
      conn = uid_email_callback(conn, [], %{"email_verified" => true})

      refute conn.assigns[:ueberauth_failure]
      assert Apple.uid(conn) == "email-abc123@privaterelay.appleid.com"
    end

    test "fails when uid_field is :email and the email is not verified", %{conn: conn} do
      conn = uid_email_callback(conn, [], %{"email_verified" => "false"})

      assert_missing_email(conn)
    end

    test "fails when uid_field is :email and there is no email, even when unverified email is allowed",
         %{conn: conn} do
      conn = uid_email_callback(conn, [allow_unverified_email: true], %{}, ["email"])

      assert_missing_email(conn)
    end

    test "reports an unverified email when allow_unverified_email is set", %{conn: conn} do
      conn = put_strategy_options(conn, allow_unverified_email: true, default_scope: "name email")

      for verified <- [false, "false"] do
        assert callback_email(conn, %{"email_verified" => verified}) ==
                 "email-abc123@privaterelay.appleid.com"
      end
    end

    test "passes the callback URL to the token request", %{conn: conn} do
      expect(OAuth2.Client, :get_token, fn client, _params ->
        assert client.client_id == "com.example.my-app"
        assert client.redirect_uri == "https://my-app.example.com/auth/apple/callback"

        {:ok,
         %OAuth2.Client{
           token: %OAuth2.AccessToken{
             access_token: "access-opt",
             other_params: %{"id_token" => sign_id_token()}
           }
         }}
      end)

      conn = %{conn | params: %{conn.params | "id_token" => sign_id_token()}}
      conn = Apple.handle_callback!(conn)

      assert %OAuth2.AccessToken{access_token: "access-opt"} = conn.private[:apple_token]
    end

    test "reports an error response from the token endpoint", %{conn: conn, token: token} do
      expect(OAuth2.Client, :get_token, fn _client, _params ->
        {:error, %OAuth2.Response{status_code: 400, body: %{"error" => "invalid_grant"}}}
      end)

      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert [%{message_key: "invalid_grant", message: "error requesting token"}] =
               conn.assigns.ueberauth_failure.errors

      refute conn.private[:apple_token]
    end

    test "accepts a token endpoint id_token carrying the same nonce", %{conn: conn, token: token} do
      stub_exchanged_id_token(sign_id_token())

      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      refute conn.assigns[:ueberauth_failure]
      assert %OAuth2.AccessToken{access_token: "access-abc123"} = conn.private[:apple_token]
    end

    test "rejects a token endpoint id_token for another user", %{conn: conn, token: token} do
      stub_exchanged_id_token(sign_id_token(%{"sub" => "uid-xyz789"}, ["nonce"]))

      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert [%{message_key: "id_token_mismatch"}] = conn.assigns.ueberauth_failure.errors
      refute conn.private[:apple_token]
    end

    test "rejects a token endpoint response without an id_token", %{conn: conn, token: token} do
      stub_exchanged_id_token(nil)

      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert [%{message_key: "missing_id_token"}] = conn.assigns.ueberauth_failure.errors
      refute conn.private[:apple_token]
    end

    test "rejects a token endpoint id_token that fails verification", %{conn: conn, token: token} do
      stub_exchanged_id_token(sign_id_token(%{"aud" => "com.example.other-app"}, ["nonce"]))

      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert [%{message_key: "invalid_audience"}] = conn.assigns.ueberauth_failure.errors
      refute conn.private[:apple_token]
    end

    test "rejects a token endpoint id_token with a different nonce", %{conn: conn, token: token} do
      stub_exchanged_id_token(sign_id_token(%{"nonce" => "nonce-xyz789"}))

      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert [%{message_key: "invalid_nonce"}] = conn.assigns.ueberauth_failure.errors
      refute conn.private[:apple_token]
    end

    test "reports the error code sent by Apple", %{conn: conn} do
      conn = %{conn | params: %{"error" => "user_cancelled_authorize"}}
      conn = Apple.handle_callback!(conn)

      assert [
               %{
                 message_key: "user_cancelled_authorize",
                 message: "Sign in with Apple returned an error"
               }
             ] = conn.assigns.ueberauth_failure.errors
    end

    test "does not report arbitrary error text from the callback", %{conn: conn} do
      for error <- [
            "Your account is locked, call +1 555 0100",
            "<b>x</b>",
            "access_denied\n",
            %{"a" => "b"}
          ] do
        conn = %{conn | params: %{"error" => error}}
        conn = Apple.handle_callback!(conn)

        assert [%{message_key: "auth_failed", message: "Sign in with Apple returned an error"}] =
                 conn.assigns.ueberauth_failure.errors
      end
    end

    test "reports a missing code", %{conn: conn} do
      conn = %{conn | params: %{"state" => "state-abc123"}}
      conn = Apple.handle_callback!(conn)

      assert [%{message_key: "missing_code", message: "No code received"}] =
               conn.assigns.ueberauth_failure.errors
    end

    test "reports a missing id_token", %{conn: conn} do
      conn = %{conn | params: %{"code" => "code-abc123"}}
      conn = Apple.handle_callback!(conn)

      assert conn.assigns[:ueberauth_failure]
    end

    test "reports an unknown signing key", %{conn: conn} do
      token =
        UeberauthApple.Keys.private_key()
        |> JOSE.JWT.sign(
          %{"alg" => "RS256", "kid" => "unknown-kid"},
          %{"aud" => "com.example.my-app"}
        )
        |> JOSE.JWS.compact()
        |> elem(1)

      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert [%{message_key: "no_matching_key"}] = conn.assigns.ueberauth_failure.errors
    end

    test "reports a malformed id_token", %{conn: conn} do
      conn = %{conn | params: %{conn.params | "id_token" => "not-a-jwt"}}
      conn = Apple.handle_callback!(conn)

      assert [%{message_key: "malformed_token"}] = conn.assigns.ueberauth_failure.errors
    end

    test "reports an unexpected error while reading the id_token", %{conn: conn, token: token} do
      stub(UeberauthApple.Keys, :public_keys, fn -> {:error, %Jason.DecodeError{data: ""}} end)

      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert [%{message_key: "invalid_token"}] = conn.assigns.ueberauth_failure.errors
    end

    test "reports an id_token without a kid", %{conn: conn} do
      token =
        UeberauthApple.Keys.private_key()
        |> JOSE.JWT.sign(%{"alg" => "RS256"}, %{"aud" => "com.example.my-app"})
        |> JOSE.JWS.compact()
        |> elem(1)

      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert [%{message_key: "missing_key_id"}] = conn.assigns.ueberauth_failure.errors
    end

    test "reports a transport failure from the token endpoint", %{conn: conn, token: token} do
      expect(OAuth2.Client, :get_token, fn _client, _params ->
        {:error, %OAuth2.Error{reason: :econnrefused}}
      end)

      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert [%{message_key: "token_request_failed"}] = conn.assigns.ueberauth_failure.errors
      refute conn.private[:apple_token]
    end

    test "reports a token endpoint error without a JSON body", %{conn: conn, token: token} do
      expect(OAuth2.Client, :get_token, fn _client, _params ->
        {:error, %OAuth2.Response{status_code: 502, body: "<html>Bad Gateway</html>"}}
      end)

      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert [%{message_key: "token_request_failed"}] = conn.assigns.ueberauth_failure.errors
      refute conn.private[:apple_token]
    end

    test "reports an id_token param that is not a string", %{conn: conn} do
      conn = %{conn | params: %{conn.params | "id_token" => %{"nested" => "value"}}}
      conn = Apple.handle_callback!(conn)

      assert [%{message_key: "invalid_request"}] = conn.assigns.ueberauth_failure.errors
    end

    test "reports a code param that is not a string", %{conn: conn, token: token} do
      conn = %{conn | params: %{conn.params | "code" => ["code-abc123"], "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert [%{message_key: "invalid_request"}] = conn.assigns.ueberauth_failure.errors
      refute conn.private[:apple_token]
    end

    test "reports a failure to fetch Apple's public keys", %{conn: conn, token: token} do
      stub(UeberauthApple.Keys, :public_keys, fn -> {:error, :request_error} end)

      conn = %{conn | params: %{conn.params | "id_token" => token}}
      conn = Apple.handle_callback!(conn)

      assert [%{message_key: "request_error"}] = conn.assigns.ueberauth_failure.errors
    end
  end

  describe "request and callback through Ueberauth" do
    setup do
      request_conn =
        :get
        |> conn("/auth/apple", %{})
        |> with_secret_key_base()
        |> Ueberauth.run_request("apple", @provider)

      query = request_conn |> redirect_location() |> URI.parse() |> Map.get(:query)
      %{"nonce" => nonce, "state" => state} = URI.decode_query(query)

      %{nonce: nonce, request_conn: request_conn, state: state}
    end

    test "sends the state as the nonce", %{nonce: nonce, state: state} do
      assert nonce == state
    end

    test "accepts a token carrying this sign-in's nonce", %{nonce: nonce} = context do
      conn = run_callback(context, sign_id_token(%{"nonce" => nonce}))

      refute conn.assigns[:ueberauth_failure]
      assert %Ueberauth.Auth{uid: "uid-abc123"} = conn.assigns.ueberauth_auth
    end

    test "rejects a token issued for another sign-in", context do
      conn = run_callback(context, sign_id_token(%{"nonce" => "nonce-from-another-session"}))

      refute conn.assigns[:ueberauth_auth]
      assert [%{message_key: "invalid_nonce"}] = conn.assigns.ueberauth_failure.errors
    end

    test "rejects a token without a nonce when nonce is supported", context do
      conn = run_callback(context, sign_id_token(%{"nonce_supported" => true}, ["nonce"]))

      refute conn.assigns[:ueberauth_auth]
      assert [%{message_key: "invalid_nonce"}] = conn.assigns.ueberauth_failure.errors
    end

    test "rejects a token with a different nonce when nonce is not supported", context do
      token =
        sign_id_token(%{"nonce" => "nonce-from-another-session", "nonce_supported" => false})

      conn = run_callback(context, token)

      refute conn.assigns[:ueberauth_auth]
      assert [%{message_key: "invalid_nonce"}] = conn.assigns.ueberauth_failure.errors
    end
  end

  describe "handle_request!/1 options" do
    setup do
      conn =
        conn(:get, "/auth/apple", %{})
        |> put_strategy_options([])
        |> put_private(:ueberauth_state_param, "state-abc123")

      %{conn: conn}
    end

    test "ignores a client_id without a client_secret", %{conn: conn} do
      conn = put_strategy_options(conn, client_id: "com.example.other")
      conn = Apple.handle_request!(conn)

      assert redirect_location(conn) =~ "client_id=com.example.my-app"
    end

    test "omits the nonce and state when Ueberauth provides none", %{conn: conn} do
      conn = %{conn | private: Map.delete(conn.private, :ueberauth_state_param)}
      conn = Apple.handle_request!(conn)

      refute redirect_location(conn) =~ "nonce="
      refute redirect_location(conn) =~ "state="
    end

    test "requests the code and id_token response type", %{conn: conn} do
      conn = Apple.handle_request!(conn)
      assert redirect_location(conn) =~ "response_type=code+id_token"
    end

    test "uses the configured response mode when no scopes are requested", %{conn: conn} do
      conn = put_strategy_options(conn, response_mode: "fragment")
      conn = Apple.handle_request!(conn)

      location = redirect_location(conn)
      assert location =~ "response_mode=fragment"
      refute location =~ "scope="
    end

    test "does not force cookie attributes outside of form_post", %{conn: conn} do
      conn = Apple.handle_request!(conn)
      {_status, headers, _body} = sent_resp(conn)
      refute Enum.any?(headers, fn {key, _} -> key == "set-cookie" end)
    end
  end

  describe "cleanup" do
    setup do
      conn =
        conn(:post, "/auth/apple/callback", %{
          "code" => "code-abc123",
          "id_token" => "token-abc123",
          "state" => "state-abc123"
        })
        |> put_private(:ueberauth_request_options, %{
          callback_methods: ["POST"],
          callback_params: nil,
          callback_path: "/auth/apple/callback",
          callback_port: nil,
          callback_scheme: nil,
          callback_url: "https://my-app.example.com/auth/apple/callback",
          options: [
            callback_url: "https://my-app.example.com/auth/apple/callback",
            default_scope: "name email",
            callback_methods: ["POST"],
            public_keys: {UeberauthApple.Keys, :public_keys, []}
          ],
          request_path: "/auth/apple",
          request_port: nil,
          request_scheme: nil,
          strategy: Ueberauth.Strategy.Apple,
          strategy_name: :apple
        })
        |> put_private(:apple_token, %OAuth2.AccessToken{
          access_token: "access-abc123",
          expires_at: 1_662_751_328,
          other_params: %{"id_token" => "token-abc123"},
          refresh_token: "refresh-abc123",
          token_type: "Bearer"
        })
        |> put_private(:apple_user, %{
          "email" => "email-abc123@privaterelay.appleid.com",
          "email_verified" => true,
          "uid" => "uid-abc123"
        })

      %{conn: conn}
    end

    test "collects UID, credentials, and info", %{conn: conn} do
      assert Apple.uid(conn) == "uid-abc123"

      assert %Ueberauth.Auth.Credentials{
               expires: true,
               expires_at: 1_662_751_328,
               scopes: ["name", "email"],
               token_type: "Bearer",
               refresh_token: "refresh-abc123",
               token: "access-abc123"
             } = Apple.credentials(conn)

      assert %Ueberauth.Auth.Info{email: "email-abc123@privaterelay.appleid.com"} =
               Apple.info(conn)
    end
  end

  describe "accessors" do
    setup do
      conn =
        conn(:post, "/auth/apple/callback", %{})
        |> put_strategy_options(default_scope: "name email")
        |> put_private(:apple_token, %OAuth2.AccessToken{
          access_token: "access-abc123",
          expires_at: nil,
          refresh_token: "refresh-abc123",
          token_type: "Bearer"
        })
        |> put_private(:apple_user, %{
          "name" => %{"firstName" => "Ada", "lastName" => "Lovelace"},
          "email" => "ada@example.com",
          "email_verified" => true,
          "uid" => "uid-abc123"
        })

      %{conn: conn}
    end

    test "info includes the name from first sign-in", %{conn: conn} do
      assert %Ueberauth.Auth.Info{
               email: "ada@example.com",
               first_name: "Ada",
               last_name: "Lovelace"
             } = Apple.info(conn)
    end

    test "info has no name on later sign-ins", %{conn: conn} do
      conn = put_private(conn, :apple_user, %{"uid" => "uid-abc123"})

      assert %Ueberauth.Auth.Info{email: nil, first_name: nil, last_name: nil} =
               Apple.info(conn)
    end

    test "credentials do not expire without expires_at", %{conn: conn} do
      assert %Ueberauth.Auth.Credentials{expires: false, expires_at: nil} =
               Apple.credentials(conn)
    end

    test "credentials report the configured scope, not the scope param", %{conn: conn} do
      conn = %{conn | params: %{"scope" => "email admin"}}
      assert %Ueberauth.Auth.Credentials{scopes: ["name", "email"]} = Apple.credentials(conn)
    end

    test "credentials have no scopes when none are configured", %{conn: conn} do
      conn = put_strategy_options(conn, [])
      assert %Ueberauth.Auth.Credentials{scopes: []} = Apple.credentials(conn)
    end

    test "uid honours the uid_field option", %{conn: conn} do
      conn = put_strategy_options(conn, uid_field: :email)
      assert Apple.uid(conn) == "ada@example.com"
    end

    test "extra exposes the raw token and user", %{conn: conn} do
      assert %Ueberauth.Auth.Extra{raw_info: %{token: token, user: user}} = Apple.extra(conn)
      assert token.access_token == "access-abc123"
      assert user["uid"] == "uid-abc123"
    end

    test "cleanup clears the stored token and user", %{conn: conn} do
      conn = Apple.handle_cleanup!(conn)
      assert conn.private[:apple_token] == nil
      assert conn.private[:apple_user] == nil
    end
  end

  defp uid_email_callback(conn, options, claims, drop_keys \\ []) do
    token = sign_id_token(claims, drop_keys)

    conn
    |> put_strategy_options([default_scope: "name email", uid_field: :email] ++ options)
    |> Map.put(:params, %{conn.params | "id_token" => token})
    |> Apple.handle_callback!()
  end

  defp assert_missing_email(conn) do
    assert %Ueberauth.Failure{
             errors: [%Ueberauth.Failure.Error{message_key: "missing_email"} = error]
           } =
             conn.assigns[:ueberauth_failure]

    assert error.message == "Apple returned no usable email address to use as the uid"
    refute conn.private[:apple_user]
  end

  defp callback_email(conn, claims) do
    token = sign_id_token(claims)
    conn = Apple.handle_callback!(%{conn | params: %{conn.params | "id_token" => token}})

    refute conn.assigns[:ueberauth_failure]
    Apple.info(conn).email
  end

  defp redirect_query(conn) do
    conn |> redirect_location() |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()
  end

  defp put_strategy_options(conn, options) do
    put_private(conn, :ueberauth_request_options, %{
      callback_methods: ["POST"],
      callback_params: nil,
      callback_path: "/auth/apple/callback",
      callback_port: nil,
      callback_scheme: nil,
      callback_url: "https://my-app.example.com/auth/apple/callback",
      options:
        [
          callback_url: "https://my-app.example.com/auth/apple/callback",
          callback_methods: ["POST"],
          public_keys: {UeberauthApple.Keys, :public_keys, []}
        ] ++ options,
      request_path: "/auth/apple",
      request_port: nil,
      request_scheme: nil,
      strategy: Ueberauth.Strategy.Apple,
      strategy_name: :apple
    })
  end

  defp run_callback(%{request_conn: request_conn, state: state}, id_token) do
    :post
    |> conn("/auth/apple/callback", %{
      "code" => "code-abc123",
      "id_token" => id_token,
      "state" => state
    })
    |> recycle_cookies(request_conn)
    |> with_secret_key_base()
    |> Ueberauth.run_callback("apple", @provider)
  end

  defp with_secret_key_base(conn) do
    %{conn | secret_key_base: String.duplicate("abcdefgh", 8)}
  end

  defp stub_exchanged_id_token(id_token) do
    other_params = if id_token, do: %{"id_token" => id_token}, else: %{}

    stub(OAuth2.Client, :get_token, fn _client, _params ->
      {:ok,
       %OAuth2.Client{
         token: %OAuth2.AccessToken{access_token: "access-abc123", other_params: other_params}
       }}
    end)
  end

  defp redirect_location(conn) do
    {302, headers, _body} = sent_resp(conn)
    Map.fetch!(Enum.into(headers, %{}), "location")
  end

  defp sign_id_token(overrides \\ %{}, drop_keys \\ []) do
    now = DateTime.utc_now() |> DateTime.to_unix()

    claims =
      %{
        "aud" => "com.example.my-app",
        "email" => "email-abc123@privaterelay.appleid.com",
        "email_verified" => "true",
        "exp" => now + 600,
        "iat" => now - 60,
        "is_private_email" => "true",
        "iss" => "https://appleid.apple.com",
        "nonce" => "nonce-abc123",
        "nonce_supported" => true,
        "sub" => "uid-abc123"
      }
      |> Map.merge(overrides)
      |> Map.drop(drop_keys)

    UeberauthApple.Keys.private_key()
    |> JOSE.JWT.sign(%{"alg" => "RS256", "kid" => "key-abc123"}, claims)
    |> JOSE.JWS.compact()
    |> elem(1)
  end
end
