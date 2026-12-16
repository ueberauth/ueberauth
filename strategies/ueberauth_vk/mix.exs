defmodule UeberauthVK.Mixfile do
  use Mix.Project

  @source_url "https://github.com/ueberauth/ueberauth"
  @source_path "strategies/ueberauth_vk"
  @version "0.4.0"

  def project do
    [
      app: :ueberauth_vk,
      version: @version,
      name: "Ueberauth VK Strategy",
      package: package(),
      elixir: "~> 1.14",
      build_embedded: Mix.env() == :prod,
      start_permanent: Mix.env() == :prod,
      source_url: @source_url,
      homepage_url: "#{@source_url}/tree/main/#{@source_path}",
      description: description(),
      deps: deps(),

      # Docs
      name: "ueberauth_vk",
      docs: docs(),

      # Test coverage:
      test_coverage: [tool: ExCoveralls]
    ]
  end

  def cli do
    [
      preferred_envs: [
        coveralls: :test,
        "coveralls.detail": :test,
        "coveralls.post": :test,
        "coveralls.html": :test
      ]
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp deps do
    [
      # Auth:
      ueberauth_dep(),
      {:oauth2, "~> 1.0 or ~> 2.0"},

      # Tests:
      {:mock, "~> 0.3", only: :test},
      {:excoveralls, ">= 0.0.0", only: :test},

      # Docs:
      {:ex_doc, ">= 0.0.0", only: :dev, runtime: false},

      # Lint:
      {:credo, ">= 0.0.0", only: [:dev, :test], runtime: false}
    ]
  end

  defp docs do
    [
      source_url_pattern:
        "#{@source_url}/blob/ueberauth_vk-v#{@version}/#{@source_path}/%{path}#L%{line}",
      extras: ["README.md"],
      main: "readme"
    ]
  end

  defp description do
    "An Uberauth strategy for VK authentication."
  end

  defp package do
    [
      files: ["lib", "mix.exs", "README.md", "LICENSE.md"],
      maintainers: ["Sobolev Nikita"],
      licenses: ["MIT"],
      links: %{GitHub: "#{@source_url}/tree/main/#{@source_path}"}
    ]
  end

  # Develop and test against the core library in this repository. Set
  # HEX_PUBLISH to build the package against the published Hex release.
  defp ueberauth_dep do
    if System.get_env("HEX_PUBLISH"),
      do: {:ueberauth, "~> 0.7"},
      else: {:ueberauth, path: "../.."}
  end
end
