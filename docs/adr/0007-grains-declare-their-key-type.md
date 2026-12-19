# Grains used by a Multigrain declare their key type

A **Grain** can declare `key_type:` (an Ecto type such as `:integer` or `:binary_id`), and every Grain of a **Multigrain**'s **Members** must. In the union the key travels as text, because an integer key and a UUID key cannot share a column; the declared type casts it back, so a row's id is `{:orders, 42}` rather than `{:orders, "42"}`. The alternative, leaving ids as text, would push parsing onto every caller and make the id useless for looking the row up.

The cost is one extra declaration on a Grain, checked when the Multigrain compiles. Grains that are not used in a Multigrain need not declare it.
