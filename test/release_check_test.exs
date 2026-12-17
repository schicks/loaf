Code.require_file("../scripts/release_check/checks.exs", __DIR__)

defmodule ReleaseCheckTest do
  use ExUnit.Case, async: true

  alias ReleaseCheck, as: R

  describe "check_tag/2" do
    test "accepts v<version>" do
      assert R.check_tag("v1.2.3", "1.2.3") == :ok
    end

    test "rejects a missing v, a different version or a different ref" do
      assert {:error, _} = R.check_tag("1.2.3", "1.2.3")
      assert {:error, _} = R.check_tag("v1.2.4", "1.2.3")
      assert {:error, _} = R.check_tag("main", "1.2.3")
    end
  end

  describe "check_bump/2" do
    test "first release is fine" do
      assert R.check_bump("0.1.0", []) == :ok
    end

    test "must beat the highest published version" do
      assert R.check_bump("0.1.1", ["0.1.0"]) == :ok
      assert R.check_bump("0.2.0", ["0.1.0", "0.1.5"]) == :ok
      assert R.check_bump("1.0.0", ["0.9.9"]) == :ok
      assert R.check_bump("1.0.0", ["1.0.0-rc.1"]) == :ok
    end

    test "rejects a repeat, a downgrade or a bump below the highest" do
      assert {:error, msg} = R.check_bump("0.1.0", ["0.1.0"])
      assert msg =~ "not a bump"
      assert {:error, _} = R.check_bump("0.1.0", ["0.2.0"])
      assert {:error, _} = R.check_bump("0.1.9", ["0.1.0", "0.2.0"])
      assert {:error, _} = R.check_bump("1.0.0-rc.1", ["1.0.0"])
    end

    test "rejects versions that are not semver" do
      assert {:error, _} = R.check_bump("1.0", ["0.1.0"])
      assert {:error, _} = R.check_bump("1.0.0", ["nope"])
    end
  end

  describe "check_changelog/2" do
    @clean """
    # Changelog

    ## [Unreleased]

    ## [0.2.0] - 2026-02-01

    ### Added

    - Something new.

    ## [0.1.0] - 2026-01-01

    - First release.
    """

    test "accepts a dated entry and an empty Unreleased section" do
      assert R.check_changelog(@clean, "0.2.0") == :ok
    end

    test "accepts a changelog with no Unreleased section" do
      assert R.check_changelog(String.replace(@clean, "## [Unreleased]\n\n", ""), "0.2.0") == :ok
    end

    test "rejects leftover Unreleased content" do
      text =
        String.replace(@clean, "## [Unreleased]\n", "## [Unreleased]\n\n- Not yet shipped.\n")

      assert {:error, msg} = R.check_changelog(text, "0.2.0")
      assert msg =~ "Unreleased"
    end

    test "rejects a missing or undated entry" do
      assert {:error, msg} = R.check_changelog(@clean, "0.3.0")
      assert msg =~ "no `## [0.3.0]"
      assert {:error, _} = R.check_changelog("# Changelog\n\n## [0.3.0] - soon\n\n- x\n", "0.3.0")

      assert {:error, _} =
               R.check_changelog("# Changelog\n\n## [0.30.0] - 2026-01-01\n\n- x\n", "0.3.0")
    end

    test "rejects an empty entry" do
      assert {:error, msg} =
               R.check_changelog(
                 "# Changelog\n\n## [0.3.0] - 2026-01-01\n\n## [0.2.0] - 2026-01-01\n\n- x\n",
                 "0.3.0"
               )

      assert msg =~ "empty"
    end
  end
end
