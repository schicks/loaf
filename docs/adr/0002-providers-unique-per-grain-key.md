# Attribute Providers must be unique per grain key

An **Attribute Provider** is left-joined to the **Grain** and must yield at most one row per grain key; the library does not de-duplicate. Fan-out would corrupt both the total count and keyset pagination, and silently de-duplicating (DISTINCT / GROUP BY) would hide the bug and cost performance on every query. Provider authors pre-aggregate in their own query; a test-time assertion helps catch violations.
