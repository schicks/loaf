# Facets are computed with the **Request** minus the facet's own filter

A **Filter**'s **Facets** are counted under every other active filter but not its own selection, so choosing a value never hides the alternatives. The library builds that base query and the filter's `facets/3` callback returns a query over it; the library, not the filter, enforces limits. Each facet is its own query, so callers ask only for the facets they render.
