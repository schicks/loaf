# Keyset pagination uses expanded OR predicates, nulls last, grain key tiebreak

Every sort is extended with the **Grain** key as a final tiebreaker to make the order total, and the **Cursor** predicate is written as an expanded `OR`/`AND` chain rather than a Postgres row-value comparison. Row-value comparison cannot express mixed ascending/descending directions or NULLs, and nullable **Attributes** are common sort keys. Nulls sort last in both directions. The cost is longer SQL and less index-friendly predicates than a pure row comparison.
