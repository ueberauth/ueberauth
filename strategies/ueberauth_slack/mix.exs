defmodule UeberauthSlack.Mixfile do
  use Mix.Project

  @source_url "https://github.com/ueberauth/ueberauth"
  @source_path "strategies/ueberauth_slack"
  @version "0.8.0"

  def project do
    [
      app: :ueberauth_slack,
      version: @version,
      name: "Ueberauth Slack",
      package: package(),
      elixir: "~> 1.14",
      build_embedded: Mix.env() == :prod,
      start_permanent: Mix.env() == :prod,
      source_url: @source_url,
      homepage_url: "#{@source_url}/tree/main/#{@source_path}",
      description: description(),
      deps: deps(),
      docs: docs()
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp deps do
    [
      {:oauth2, "~> 2.1"},
      ueberauth_dep(),
      {:jason, "~> 1.0"},

      # dev/test dependencies
      {:credo, ">= 0.0.0", only: [:dev, :test], runtime: false},
      {:ex_doc, ">= 0.0.0", only: :dev, runtime: false},
      {:mock, "~> 0.3", only: :test}
    ]
  end

  defp docs do
    [
      source_url_pattern:
        "#{@source_url}/blob/ueberauth_slack-v#{@version}/#{@source_path}/%{path}#L%{line}",
      extras: ["README.md", "CONTRIBUTING.md"]
    ]
  end

  defp description do
    "An Ueberauth strategy for using Slack to authenticate your users"
  end

  defp package do
    [
      files: ["lib", "mix.exs", "README.md"],
      maintainers: ["Daniel Neighman"],
      licenses: ["MIT"],
      links: %{GitHub: "#{@source_url}/tree/main/#{@source_path}"}
    ]
  end

  # Develop and test against the core library in this repository. Set
  # HEX_PUBLISH to build the package against the published Hex release.
  defp ueberauth_dep do
    if System.get_env("HEX_PUBLISH"),
      do: {:ueberauth, "~> 0.11"},
      else: {:ueberauth, path: "../.."}
  end
end
