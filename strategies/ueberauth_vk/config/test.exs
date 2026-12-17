import Config

config :ueberauth, Ueberauth,
  providers: [
    vk: {Ueberauth.Strategy.VK, []},
    vk_email: {Ueberauth.Strategy.VK, [uid_field: :email]}
  ]

config :ueberauth, Ueberauth.Strategy.VK.OAuth,
  client_id: "appid",
  client_secret: "secret",
  redirect_uri: "/callback"

config :plug, :validate_header_keys_during_test, true
