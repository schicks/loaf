# Releasing

Releases go to [Hex](https://hex.pm/packages/loaf) from CI when you publish a GitHub release. Nothing is published from a laptop.

## One-time setup

1. **Check the name is free.** `loaf` was unclaimed on hex.pm when this was written (<https://hex.pm/api/packages/loaf> answered 404). Check again right before the first release, since the first publish claims the name: `mix hex.search loaf` or open <https://hex.pm/packages/loaf>.
2. **Hex account.** You need a hex.pm account with a verified email (`mix hex.user register`, then `mix hex.user auth`).
3. **Create an API key for CI** on your machine:

   ```sh
   mix hex.user key generate --key-name github-actions --permission api:write
   ```

   Copy the printed key. It is shown once.
4. **Store it as an environment secret.** In GitHub, Settings → Environments → New environment, named `hex-publish`. Add required reviewers, restrict deployment to the `v*` tag pattern, and add `HEX_API_KEY` under Environment secrets (or `gh secret set HEX_API_KEY --env hex-publish`). Do not also keep it as a repository secret, or any workflow can read it. The release job declares `environment: hex-publish`, so each release waits for a reviewer's approval before it starts.

To rotate the key, revoke the old one with `mix hex.user key revoke github-actions` and repeat steps 3 and 4.

## Cutting a release

1. Pick the next version following [semver](https://semver.org/): breaking changes bump the major (the minor while below 1.0), features the minor, fixes the patch.
2. In a PR, set `@version` in `mix.exs` and move everything under `## [Unreleased]` in `CHANGELOG.md` into a new `## [x.y.z] - YYYY-MM-DD` entry. Leave Unreleased empty. Merge it to `main`.
3. On GitHub, create a release: new tag `vX.Y.Z` (the version with a leading `v`) targeting `main`, and publish it. Drafts do nothing; publishing triggers the workflow.
4. Watch the **Release** run under the Actions tab. When it is green the package and its docs are on Hex.

## What the workflow checks

`.github/workflows/release.yml` runs on `release: published` and refuses to publish unless all of these hold:

- **Tag matches the version.** The tag is exactly `v` plus the `mix.exs` version.
- **Tag is on `main`.** The tagged commit is reachable from `origin/main`.
- **The version is a bump.** It is valid semver and strictly greater than every version already on Hex (queried from the Hex API). A first release has nothing to compare against. A re-used or lower version fails.
- **The changelog is clean.** `CHANGELOG.md` has a `## [x.y.z] - YYYY-MM-DD` entry with content for this version, and `## [Unreleased]` is empty.
- **The code is healthy.** Formatting, compilation with warnings as errors, and the full test suite against Postgres 16 all pass, and `mix hex.build` succeeds.

Only then does `mix hex.publish --yes` publish the package and build its docs.

The tag, changelog and bump checks live in `scripts/release_check.exs` (logic in `scripts/release_check/checks.exs`, covered by `test/release_check_test.exs`). To run them locally against a tag you are about to create:

```sh
mix run --no-start scripts/release_check.exs v0.1.0
```

## If something goes wrong

- **A check fails before publishing.** Nothing reached Hex. Delete the GitHub release and tag, fix the problem on `main`, and create the release again.
- **Published by mistake.** Hex allows replacing a version only for one hour (`mix hex.publish --replace`); after that use `mix hex.retire loaf x.y.z <reason>` and release a fixed version. Only the owner can do this from their own machine.

## Keeping workflow pins current

Actions and the Postgres service image in `.github/workflows/` are pinned to commit SHAs and image digests, with a `# ratchet:` comment recording the tag they came from. CI runs `ratchet lint` and fails on anything unpinned.

To bump them, install [ratchet](https://github.com/sethvargo/ratchet) (`go install github.com/sethvargo/ratchet@v0.12.0`), set `GITHUB_TOKEN`, and run `ratchet update .github/workflows/*.yml` (same tag, new commit) or `ratchet upgrade ...` (newest release). Review the diff before merging. New actions: write `uses: owner/repo@v1`, then run `ratchet pin`.

`.github/workflows/workflow-security.yml` runs [zizmor](https://docs.zizmor.sh) on every PR and weekly (advisories appear after the fact), and weekly checks that the pins are current (`ratchet update` leaves no diff). Findings fail the job. To run it locally: `pip install zizmor && GH_TOKEN=$(gh auth token) zizmor .github`.

Dependabot covers the Mix dependencies only; it does not read ratchet's comments. The mise toolchain in `mise.toml` is pinned to exact versions with `mise.lock`; bump by hand and run `mise lock`.
