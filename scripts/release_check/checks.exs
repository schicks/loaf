# The release checks as plain functions, so test/release_check_test.exs can cover them.
# Needs Elixir 1.18+ (the built-in JSON module).

defmodule ReleaseCheck do
  @moduledoc false

  @doc "The tag must be `v` followed by the mix.exs version."
  def check_tag(tag, version) do
    expected = "v" <> version

    if tag == expected,
      do: :ok,
      else:
        {:error,
         "release tag #{inspect(tag)} does not match mix.exs version (expected #{inspect(expected)})"}
  end

  @doc """
  The version must be valid semver and strictly greater than every published version.
  `published` is a list of version strings; an empty list means a first release.
  """
  def check_bump(version, published) do
    with {:ok, new} <- parse(version),
         {:ok, old} <- parse_all(published) do
      case Enum.max(old, Version, fn -> nil end) do
        nil ->
          :ok

        highest ->
          if Version.compare(new, highest) == :gt,
            do: :ok,
            else:
              {:error,
               "version #{version} is not a bump over the published #{highest} (it must be greater)"}
      end
    end
  end

  @doc """
  CHANGELOG.md (Keep a Changelog layout) must hold a `## [VERSION] - YYYY-MM-DD` section with
  content, and any `## [Unreleased]` section must be empty.
  """
  def check_changelog(text, version) do
    sections = sections(text)

    with :ok <- check_unreleased(sections) do
      check_entry(sections, version)
    end
  end

  # Splits the file into [{heading, body}] on `## ` headings (headings only, not `###`).
  defp sections(text) do
    text
    |> String.split(~r/^## /m)
    |> tl()
    |> Enum.map(fn chunk ->
      [heading | body] = String.split(chunk, "\n", parts: 2)
      {String.trim(heading), body |> Enum.join() |> String.trim()}
    end)
  end

  defp check_unreleased(sections) do
    case Enum.find(sections, fn {h, _} -> String.downcase(h) =~ ~r/^\[?unreleased\]?/ end) do
      {_, body} when body != "" ->
        {:error,
         "CHANGELOG.md still has content under Unreleased; move it into the entry for the new version"}

      _ ->
        :ok
    end
  end

  defp check_entry(sections, version) do
    pattern = ~r/^\[?#{Regex.escape(version)}\]?\s+-\s+\d{4}-\d{2}-\d{2}\s*$/

    case Enum.find(sections, fn {h, _} -> h =~ pattern end) do
      nil -> {:error, "CHANGELOG.md has no `## [#{version}] - YYYY-MM-DD` entry"}
      {_, ""} -> {:error, "CHANGELOG.md entry for #{version} is empty"}
      _ -> :ok
    end
  end

  defp parse(version) do
    case Version.parse(version) do
      {:ok, v} -> {:ok, v}
      :error -> {:error, "#{inspect(version)} is not a valid semantic version"}
    end
  end

  defp parse_all(versions) do
    Enum.reduce_while(versions, {:ok, []}, fn v, {:ok, acc} ->
      case parse(v) do
        {:ok, parsed} -> {:cont, {:ok, [parsed | acc]}}
        error -> {:halt, error}
      end
    end)
  end

  @doc "Versions of `package` already on Hex. `[]` when the package does not exist yet."
  def published_versions(package) do
    url = "https://hex.pm/api/packages/#{package}"

    # curl rather than :httpc, which needs the optional :inets application.
    args =
      ["--silent", "--show-error", "--location", "--max-time", "30"] ++
        ["--header", "accept: application/json", "--write-out", "\n%{http_code}", url]

    case System.cmd("curl", args, stderr_to_stdout: true) do
      {out, 0} ->
        [status | rest] = out |> String.split("\n") |> Enum.reverse()
        body = rest |> Enum.reverse() |> Enum.join("\n")

        case status do
          "200" ->
            {:ok, body |> JSON.decode!() |> Map.fetch!("releases") |> Enum.map(& &1["version"])}

          "404" ->
            {:ok, []}

          other ->
            {:error, "hex.pm answered HTTP #{other} while listing #{package} versions"}
        end

      {out, code} ->
        {:error, "could not reach hex.pm (curl exit #{code}): #{String.trim(out)}"}
    end
  end

  def main([tag]) do
    config = Mix.Project.config()
    version = Keyword.fetch!(config, :version)
    package = Atom.to_string(Keyword.fetch!(config, :app))

    result =
      with :ok <- check_tag(tag, version),
           :ok <- check_changelog(File.read!("CHANGELOG.md"), version),
           {:ok, published} <- published_versions(package),
           :ok <- check_bump(version, published) do
        {:ok, published}
      end

    case result do
      {:ok, published} ->
        previous =
          if published == [], do: "none (first release)", else: Enum.join(published, ", ")

        IO.puts("OK: #{package} #{version} (tag #{tag}); previously published: #{previous}")

      {:error, message} ->
        IO.puts(:stderr, "Release check failed: #{message}")
        System.halt(1)
    end
  end

  def main(_),
    do:
      (
        IO.puts(:stderr, "usage: release_check.exs <tag>")
        System.halt(2)
      )
end
