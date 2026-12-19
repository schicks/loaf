# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Put unreleased work under `## [Unreleased]` while developing. Before cutting a release, move it
into a `## [x.y.z] - YYYY-MM-DD` entry and leave Unreleased empty: the release workflow refuses to
publish otherwise. See [docs/releasing.md](https://github.com/schicks/loaf/blob/main/docs/releasing.md).

## [Unreleased]

### Added

- `Loaf.Multigrain`: combines several Tables over a shared set of attributes and filters into one
  sorted, paged list (a timeline of orders and refunds, say). Rows have ids like `{:orders, 42}`,
  a built-in type attribute with a filter and facet, and run as a `UNION ALL` of independent
  Member queries.
- Detail Attributes in `Loaf.Multigrain`: any selectable attribute a Member has that is not
  shared (a refund's approver, say) can be selected by name and comes back under the row's
  `:details`, only on rows of Members that have it. They are read in one extra query per Member on
  the page, so they cost nothing unless selected ([ADR 0008](docs/adr/0008-multigrain-detail-attributes-are-read-after-the-union.md)).
- `Loaf.Grain` accepts `key_type:`, required of Grains used by a Multigrain.
- A benchmark (`mise run bench`) over a million orders and a Multigrain, with saved results, and
  `docs/db-best-practices.md` on indexing for it.
- `nullable: false` on an attribute, which lets keyset paging forward use an index on it.

### Changed

- Keyset paging compares the grain key, and attributes declared `nullable: false`, as plain ranges
  instead of `col > v OR col IS NULL`, which an index cannot answer as a range.
- Keyset paging adds a redundant range bound on the first sort column, so a deep page can use an
  index on it instead of scanning from the start: always when paging backward, and when paging
  forward over an attribute declared `nullable: false`.

## [0.1.0] - 2026-12-17

Initial release.

### Added

- `Loaf.Table`: one API over a Grain, Attribute Providers and Filters, returning a
  `Loaf.Page` with keyset pagination (cursors valid for the sort they were issued for) and a
  total count that can be skipped with `count: :none`.
- `Loaf.Grain` and `Loaf.AttributeProvider`, with providers left-joined only when a
  selected attribute, sort key or active filter needs them, and
  `AttributeProvider.assert_unique_per_key!/2` for testing them.
- Built-in filters: `InSet`, `Ilike`, `DateRange` and `NumericRange`, plus the `Loaf.Filter`
  behaviour for your own.
- Facets that count rows under every other active filter but not their own.
- `Loaf.Request.from_params/3` to build a request from string-keyed params without creating
  atoms.
- Compile-time validation of Table wiring, and tagged errors instead of raises for bad caller
  input.
