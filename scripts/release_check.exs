# Pre-publish checks for a GitHub release. Run by .github/workflows/release.yml:
#
#     mix run --no-start scripts/release_check.exs "$RELEASE_TAG"
#
# Fails (exit 1) unless
#   1. the tag is `v<mix.exs version>`,
#   2. CHANGELOG.md has a dated entry for the version and nothing left under Unreleased, and
#   3. the version is a semver bump over everything already published on Hex.
#
# The checks live in release_check/checks.exs.

Code.require_file("release_check/checks.exs", __DIR__)
ReleaseCheck.main(System.argv())
