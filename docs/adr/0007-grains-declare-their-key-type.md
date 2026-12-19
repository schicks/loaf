# Grains used by a Multigrain declare their key type

A **Grain** can declare `key_type:` (an Ecto type such as `:integer` or `:binary_id`), and every Grain of a **Multigrain**'s **Members** must. A union needs one type per column, and an integer key and a UUID key cannot share one, so the Multigrain gives each distinct key type its own column and needs the type to bind a cursor's boundary key (a UUID string must be dumped to bytes on a source Ecto knows no types for) and to load keys back into native values, so a row's id is `{:orders, 42}`. The alternative, carrying every key as text, would make ids `{:orders, "42"}`, push parsing onto every caller, and order ties by the text form, which an index cannot serve ([ADR 0006](0006-multigrain-is-a-union-of-independent-branches.md)).

The cost is one extra declaration on a Grain, checked when the Multigrain compiles. Grains that are not used in a Multigrain need not declare it.
