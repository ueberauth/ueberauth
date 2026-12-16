import Config

config :ueberauth, Ueberauth,
  providers: [
    vk: {Ueberauth.Strategy.VK, []}
  ]

config :ueberauth, Ueberauth.Strategy.VK.OAuth,
  client_id: "appid",
  client_secret: "secret",
  redirect_uri: "/callback"

# oauth2 0.9 defaults to Poison, which is not a dependency.
config :oauth2, serializers: %{"application/json" => Jason}

config :exvcr,
  vcr_cassette_library_dir: "test/fixtures/vcr_cassettes"

config :plug, :validate_header_keys_during_test, true
