# A Multigrain is a UNION ALL of independent Member queries

A **Multigrain** runs one query per **Member**, built by the same machinery as that **Table**'s page query (its own filters, lazy provider joins, keyset predicate and `page_size + 1` limit), and joins them with `UNION ALL`, which is then ordered and limited once more. The seek and limit are pushed into every branch, so no Member reads more than a page however large it is. The total is the sum of each Member's own count, computed as one `UNION ALL`. The alternative, a single query over a combined key, would need Members to share a grain and could not use each Member's own indexes and joins.

Because Members' keys cannot be assumed to sort against each other (or even to share a type), the order is made total with the **Type Attribute**'s ordinal (the Member's position in `members:`) and then the key's *text* form, rather than the Grain key of ADR 0003. The text form is only a deterministic tiebreak, so `10` sorts before `2` within a Member; the keyset predicate stays the expanded `OR`/`AND` chain, with the ordinal and key text as its final columns. The Multigrain's default sort must be declared, and must fit in the shared **Attributes**, because there is no grain key to fall back on.

The cost is that shared **Attributes** of different Members must already have types Postgres can unite. Loaf does not cast them.
