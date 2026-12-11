# Contributing to Ueberauth

## Pull Requests Welcome

1. fork ueberauth
2. create a topic branch
3. make logically-grouped commits with clear commit messages
4. push commits to your fork
5. open a pull request against `ueberauth/main`
6. title the pull request using [Conventional Commits](https://www.conventionalcommits.org/)
   (for example `fix: handle missing state cookie` or `feat: add trust_forwarded_headers option`).
   Pull requests are squash merged, so the title becomes the commit message on `main`.

   When a change only touches one strategy, scope it to that package, e.g. `fix(ueberauth_google): ...`.

Do not bump the version in `mix.exs` or edit `CHANGELOG.md`. [Release Please](https://github.com/googleapis/release-please)
opens a release pull request per package that updates both from the commit history, and merging it publishes that
release to Hex.

## Repository Layout

This repository holds `ueberauth` itself (at the root) and the strategies maintained by the Überauth team
(under `strategies/`). Each strategy is its own Mix project and Hex package, versioned and released independently.

Strategies depend on `ueberauth` from this checkout (`path: "../.."`), so their tests always run against the core
library on `main`. To work on a strategy:

```sh
cd strategies/ueberauth_google
mix deps.get
mix test
```

Release Please assigns a commit to a package by the files it changes, so keep changes to core and to a strategy in
separate pull requests where you can.

## Code Conventions

These come up repeatedly in review. Following them saves a round trip.

- **Run `mix format` and `mix credo`** before pushing. CI runs both, and a Credo failure blocks the merge.
- **Start pipelines with a raw value, and only pipe when there are two or more calls.**
  Write `conn |> get_req_header("x-forwarded-proto") |> List.first()`, not `get_req_header(conn, ...) |> List.first()`.
  Do not pipe into a single function call.
- **Keep functions flat.** Break up nested `case`/`if`/`with` blocks into small named functions, even if Credo
  does not flag them. Public functions come first, private ones after.
- **Prefer simple, idiomatic Elixir:**
  - `list == []`, `Enum.empty?/1`, or pattern matching rather than `length(list) == 0`
  - no parentheses on zero-arity definitions (`def foo do`)
  - don't append to the tail of a list with `++`; prepend, or use `Keyword.put/3`
  - `Application.fetch_env!/2` when the key must exist
  - sort map and keyword keys alphabetically where order does not matter
- **Read configuration at runtime, never into module attributes.** `@json_library Application.get_env(...)` bakes
  the value in at compile time, so a library consumer must recompile to change it. Call `Application.get_env/3`
  inside the function. Config reads on the hot path are cheap.
- **Keep it simple.** Don't add a module, option, or layer for a single call site. Put a public helper in the
  closest existing module (for example `Ueberauth.json_library/0`) rather than in a new `Config` module.
- **Avoid breaking changes.** If a provider ships a new, incompatible API, add a new module and deprecate the old
  one rather than changing it in place. If a change is breaking, mark it with `!` or a `BREAKING CHANGE:` footer in
  the commit title. Default to the safest option, and make anything less strict opt-in.
- **Don't overload the OAuth2 `state` parameter.** It exists for CSRF protection. Carry application data (such as a
  redirect URL) in your own cookie or a signed value.
- **Document public functions and options** with `@doc`, including what the default is and why you would change it.
  Update the README or moduledocs when behavior changes.

## Tests

- **Every bug fix needs a regression test, and every feature needs tests.** Reviewers regularly ask for a test
  that fails without your change. Reproduce a reported bug in a test before you fix it.
- **Don't test against real providers.** Mock HTTP calls with the `Mock` library (as `ueberauth_google` does),
  or use `Ueberauth.Strategy.Test` for end-to-end flows.
- **Test support code follows the same style rules** as `lib/`, including the pipeline rule above.
- **Remove unused or duplicated tests and helpers** (for example two `build_conn/2` definitions) rather than leaving them.

## Pull Request Hygiene

- **One concern per pull request.** Don't mix a formatting sweep, CI change, or version bump into a bug fix.
  Revert unrelated CI or tooling changes if `main` has already moved on.
- **Explain the why.** Say what problem your change solves and who hits it, not only what you changed.
  Maintainers push back on changes they can't tie to a concrete use case.
- **Squash fixup commits** before review, or expect the maintainers to squash on merge.
- **Discuss big ideas first.** For a new architecture, new configuration surface, or a debatable design
  (such as encoding JSON into `state`), open an issue or discussion before the pull request.
- **Strategy changes:** when you add or change a provider option, update that strategy's README and tests in the same pull request.
- **Docs and typos.** Fix typos you see, but check that README and moduledoc copy match.

## Security-Sensitive Changes

CSRF, state handling, cookies, and redirect/forwarded-header logic are reviewed conservatively. Secure defaults win.
Behavior that weakens a check must be opt-in, documented, and tested. Set `http_only`, `secure`, and `same_site`
explicitly on cookies.

## Issues

If you believe there to be a bug, please provide the maintainers with enough
detail to reproduce or a link to an app exhibiting unexpected behavior. For
help, please start with Stack Overflow or the Elixir Forum.
