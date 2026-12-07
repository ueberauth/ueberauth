import Config

config :ueberauth, Ueberauth,
  providers: [
    twitter: {Ueberauth.Strategy.Twitter, []}
  ]

config :ueberauth, Ueberauth.Strategy.Twitter.OAuth,
  consumer_key: "consumer_key",
  consumer_secret: "consumer_secret",
  redirect_uri: "http://www.example.com/auth/twitter/callback"
