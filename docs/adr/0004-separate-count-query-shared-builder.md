# Total count is a separate query sharing the filter builder

The total is a separate `count(*)` over the filtered **Grain**, built by the same function that builds the page query's filtering, rather than `count(*) OVER ()` on the page query. This skips sort/select joins the count doesn't need and cannot drift from the page's filters. The cost is a second round trip; `count: :none` skips it.
