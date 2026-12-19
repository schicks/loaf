# loaf benchmark

- orders: 1000000, Postgres 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1), shared_buffers=128MB, work_mem=4MB, effective_cache_size=4GB
- indexes: pk
- tables: orders 1.0M (74 MB), customers 100k (7880 kB), order_items 3.0M (214 MB), payments 1.5M (119 MB), shipments 800k (57 MB), reviews 300k (19 MB), returns 50k (4224 kB), order_tags 1.5M (64 MB), warehouses 50 (32 kB), refunds 500k (44 MB)
- 7 timed runs after one warmup per measure; budgets (ms): %{count: 500, facets: 500, p1: 100, p10: 100}

| scenario | measure | verdict | median ms | min to max | rows read | sorts | scans (worst query) |
|---|---|---|---:|---|---:|---:|---|
| grain/key-only | p1 | ok | 0.14 | 0.1 to 0.52 | 26 | 0 | IdxOnly:orders(26) |
| grain/key-only | p10 | ok | 0.12 | 0.11 to 0.12 | 26 | 0 | IdxOnly:orders(26) |
| grain/key-only | count | ok | 13.5 | 12.7 to 14.2 | 1000k | 0 | Seq:orders(1000k) |
| grain/grain-attrs | p1 | ok | 0.13 | 0.1 to 0.32 | 26 | 0 | Index:orders(26) |
| grain/grain-attrs | p10 | ok | 0.15 | 0.14 to 0.26 | 26 | 0 | Index:orders(26) |
| grain/grain-attrs | count | ok | 14.6 | 13.6 to 15.9 | 1000k | 0 | Seq:orders(1000k) |
| filter/status | p1 | ok | 0.24 | 0.15 to 0.49 | 196 | 0 | Index:orders(196) |
| filter/status | p10 | ok | 0.18 | 0.17 to 0.32 | 258 | 0 | Index:orders(258) |
| filter/status | count | ok | 24.6 | 22.0 to 26.0 | 1000k | 0 | Seq:orders(1000k) |
| filter/status | facets | ok | 36.2 | 35.7 to 36.4 | 1000k | 2 | Seq:orders(1000k) |
| filter/tier | p1 | ok | 2.27 | 0.95 to 4.18 | 327 | 0 | IdxOnly:orders(109) Index:customers(109) Index:orders(109) |
| filter/tier | p10 | ok | 1.95 | 1.69 to 2.04 | 2.1k | 0 | IdxOnly:orders(119) Index:customers(976) Index:orders(977) |
| filter/tier | count | ok | 130 | 123 to 140 | 2.3M | 0 | Seq:customers(300k) Seq:orders(2.0M) |
| filter/tier | facets | ok | 240 | 223 to 249 | 2.3M | 2 | Seq:customers(300k) Seq:orders(2.0M) |
| filter/carrier | p1 | ok | 0.42 | 0.36 to 0.73 | 167 | 0 | IdxOnly:orders(90) Index:shipments(77) |
| filter/carrier | p10 | ok | 0.54 | 0.41 to 0.63 | 808 | 0 | IdxOnly:orders(76) Index:shipments(732) |
| filter/carrier | count | ok | 97.6 | 94.5 to 101 | 1.8M | 0 | Seq:orders(1000k) Seq:shipments(800k) |
| filter/carrier | facets | ok | 145 | 143 to 149 | 1.8M | 2 | Seq:orders(1000k) Seq:shipments(800k) |
| filter/region | p1 | ok | 0.63 | 0.41 to 1.69 | 167 | 0 | IdxOnly:orders(72) Index:shipments(62) Index:warehouses(33) |
| filter/region | p10 | ok | 0.45 | 0.44 to 0.53 | 1.1k | 0 | IdxOnly:orders(85) Index:shipments(951) Index:warehouses(38) |
| filter/region | count | ok | 83.2 | 81.9 to 93.0 | 1.8M | 0 | Seq:orders(1000k) Seq:shipments(800k) Seq:warehouses(150) |
| filter/region | facets | ok | 171 | 161 to 181 | 1.8M | 2 | Seq:orders(1000k) Seq:shipments(800k) Seq:warehouses(150) |
| filter/rating | p1 | ok | 0.27 | 0.23 to 0.62 | 286 | 0 | IdxOnly:orders(213) Index:reviews(73) |
| filter/rating | p10 | ok | 0.28 | 0.26 to 0.4 | 888 | 0 | IdxOnly:orders(182) Index:reviews(706) |
| filter/rating | count | ok | 62.5 | 60.8 to 73.6 | 1.3M | 0 | Seq:orders(1000k) Seq:reviews(300k) |
| filter/placed | p1 | ok | 0.17 | 0.11 to 0.36 | 236 | 0 | Index:orders(236) |
| filter/placed | p10 | ok | 0.13 | 0.13 to 0.15 | 258 | 0 | Index:orders(258) |
| filter/placed | count | ok | 21.4 | 20.8 to 21.8 | 1000k | 0 | Seq:orders(1000k) |
| filter/paid | p1 | OVER | 722 | 713 to 741 | 6.4M | 1 | Seq:orders(1000k) Seq:payments(4.5M) Subquery:(860k) |
| filter/paid | p10 | OVER | 694 | 672 to 706 | 6.4M | 1 | Seq:orders(1000k) Seq:payments(4.5M) Subquery:(860k) |
| filter/paid | count | OVER | 700 | 682 to 738 | 6.4M | 0 | Seq:orders(1000k) Seq:payments(4.5M) Subquery:(860k) |
| filter/has_returns | p1 | ok | 2.65 | 2.52 to 3.52 | 51k | 1 | IdxOnly:orders(550) Seq:returns(50k) |
| filter/has_returns | p10 | ok | 2.33 | 2.25 to 2.43 | 51k | 1 | IdxOnly:orders(834) Seq:returns(50k) |
| filter/has_returns | count | ok | 58.3 | 57.1 to 59.7 | 1.1M | 0 | Seq:orders(1000k) Seq:returns(150k) |
| attributes/1-plain-provider | p1 | ok | 0.33 | 0.25 to 0.52 | 48 | 0 | IdxOnly:orders(26) Index:shipments(22) |
| attributes/1-plain-provider | p10 | ok | 0.3 | 0.25 to 0.41 | 232 | 0 | IdxOnly:orders(26) Index:shipments(206) |
| attributes/1-plain-provider | count | ok | 20.6 | 20.3 to 21.5 | 1000k | 0 | Seq:orders(1000k) |
| attributes/1-aggregate-provider | p1 | OVER | 202 | 198 to 204 | 3.0M | 1 | IdxOnly:orders(26) Seq:order_items(3.0M) |
| attributes/1-aggregate-provider | p10 | OVER | 202 | 199 to 206 | 3.0M | 1 | IdxOnly:orders(26) Seq:order_items(3.0M) |
| attributes/1-aggregate-provider | count | ok | 21.5 | 20.7 to 22.3 | 1000k | 0 | Seq:orders(1000k) |
| attributes/4-providers | p1 | OVER | 195 | 191 to 202 | 3.0M | 1 | IdxOnly:orders(26) Index:customers(26) Index:orders(26) Index:reviews(9) Index:shipments(22) Seq:order_items(3.0M) |
| attributes/4-providers | p10 | OVER | 197 | 195 to 199 | 3.0M | 1 | IdxOnly:orders(26) Index:customers(251) Index:orders(251) Index:reviews(85) Index:shipments(206) Seq:order_items(3.0M) |
| attributes/4-providers | count | ok | 20.9 | 20.5 to 22.0 | 1000k | 0 | Seq:orders(1000k) |
| attributes/8-providers | p1 | OVER | 905 | 869 to 935 | 6.1M | 4 | IdxOnly:orders(26) Index:customers(26) Index:orders(26) Index:reviews(9) Index:shipments(44) Index:warehouses(19) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:payments(1.5M) Seq:returns(50k) |
| attributes/8-providers | p10 | OVER | 881 | 868 to 929 | 6.1M | 4 | IdxOnly:orders(26) Index:customers(251) Index:orders(251) Index:reviews(85) Index:shipments(412) Index:warehouses(50) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:payments(1.5M) Seq:returns(50k) |
| attributes/8-providers | count | ok | 21.1 | 19.9 to 21.6 | 1000k | 0 | Seq:orders(1000k) |
| attributes/all-15 | p1 | OVER | 470 | 452 to 475 | 6.1M | 4 | Index:customers(26) Index:orders(52) Index:reviews(9) Index:shipments(44) Index:warehouses(19) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:payments(1.5M) Seq:returns(50k) |
| attributes/all-15 | p10 | OVER | 480 | 470 to 491 | 6.1M | 4 | Index:customers(251) Index:orders(277) Index:reviews(85) Index:shipments(412) Index:warehouses(50) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:payments(1.5M) Seq:returns(50k) |
| attributes/all-15 | count | ok | 21.7 | 21.1 to 22.1 | 1000k | 0 | Seq:orders(1000k) |
| sort/grain-indexed | p1 | ok | 37.0 | 36.7 to 39.1 | 1000k | 1 | Seq:orders(1000k) |
| sort/grain-indexed | p10 | ok | 41.7 | 40.9 to 42.2 | 1000k | 1 | Seq:orders(1000k) |
| sort/grain-indexed | count | ok | 20.6 | 19.8 to 21.7 | 1000k | 0 | Seq:orders(1000k) |
| sort/plain-provider | p1 | OVER | 155 | 148 to 157 | 1.8M | 1 | Seq:orders(1000k) Seq:shipments(800k) |
| sort/plain-provider | p10 | OVER | 162 | 158 to 171 | 1.8M | 1 | Seq:orders(1000k) Seq:shipments(800k) |
| sort/plain-provider | count | ok | 19.6 | 19.5 to 19.8 | 1000k | 0 | Seq:orders(1000k) |
| sort/lookup-provider | p1 | OVER | 260 | 250 to 263 | 2.3M | 1 | Seq:customers(300k) Seq:orders(2.0M) |
| sort/lookup-provider | p10 | OVER | 241 | 239 to 248 | 2.3M | 1 | Seq:customers(300k) Seq:orders(2.0M) |
| sort/lookup-provider | count | ok | 20.8 | 19.7 to 21.5 | 1000k | 0 | Seq:orders(1000k) |
| sort/aggregate-provider | p1 | OVER | 1261 | 1190 to 1299 | 13.0M | 1 | Seq:order_items(9.0M) Seq:orders(1000k) Subquery:(3.0M) |
| sort/aggregate-provider | p10 | OVER | 1192 | 1133 to 1221 | 13.0M | 1 | Seq:order_items(9.0M) Seq:orders(1000k) Subquery:(3.0M) |
| sort/aggregate-provider | count | ok | 17.7 | 17.4 to 18.7 | 1000k | 0 | Seq:orders(1000k) |
| sort/multi-key | p1 | OVER | 1395 | 1327 to 1507 | 14.3M | 1 | Seq:customers(300k) Seq:order_items(9.0M) Seq:orders(2.0M) Subquery:(3.0M) |
| sort/multi-key | p10 | OVER | 1410 | 1347 to 1454 | 14.3M | 1 | Seq:customers(300k) Seq:order_items(9.0M) Seq:orders(2.0M) Subquery:(3.0M) |
| sort/multi-key | count | ok | 20.7 | 19.4 to 21.5 | 1000k | 0 | Seq:orders(1000k) |
| kitchen_sink/all-of-it | p1 | OVER | 3142 | 3142 to 3142 | 14.0M | 1 | Index:orders(76k) Index:reviews(0) Index:shipments(38k) Index:warehouses(38k) Seq:customers(300k) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:orders(1.0M) Seq:payments(4.5M) Seq:returns(100k) Seq:shipments(800k) Subquery:(2.7M) |
| kitchen_sink/all-of-it | p10 | OVER | 3324 | 3324 to 3324 | 14.0M | 1 | Index:orders(76k) Index:reviews(0) Index:shipments(38k) Index:warehouses(38k) Seq:customers(300k) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:orders(1.0M) Seq:payments(4.5M) Seq:returns(100k) Seq:shipments(800k) Subquery:(2.7M) |
| kitchen_sink/all-of-it | count | OVER | 751 | 610 to 760 | 2.5M | 0 | Index:customers(3.7k) Index:orders(24k) Seq:payments(1.5M) Seq:returns(150k) Seq:shipments(800k) |
| kitchen_sink/all-of-it | facets | OVER | 3376 | 3376 to 3376 | 27.0M | 8 | Index:customers(3.7k) Index:orders(21k) Index:shipments(3.7k) Index:warehouses(3.7k) Seq:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) Subquery:(2.6M) |
| kitchen_sink/grain-sort | p1 | OVER | 3352 | 3352 to 3352 | 14.0M | 1 | Index:orders(76k) Index:reviews(0) Index:shipments(38k) Index:warehouses(38k) Seq:customers(300k) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:orders(1.0M) Seq:payments(4.5M) Seq:returns(100k) Seq:shipments(800k) Subquery:(2.7M) |
| kitchen_sink/grain-sort | p10 | OVER | 3648 | 3648 to 3648 | 13.0M | 1 | Index:customers(67k) Index:orders(67k) Index:reviews(0) Index:shipments(34k) Index:warehouses(34k) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:orders(1.0M) Seq:payments(4.5M) Seq:returns(100k) Subquery:(2.7M) |
| kitchen_sink/grain-sort | count | OVER | 750 | 696 to 760 | 2.5M | 0 | Index:customers(3.7k) Index:orders(24k) Seq:payments(1.5M) Seq:returns(150k) Seq:shipments(800k) |
| kitchen_sink/grain-sort | facets | OVER | 3476 | 3476 to 3476 | 27.0M | 8 | Index:customers(3.7k) Index:orders(21k) Index:shipments(3.7k) Index:warehouses(3.7k) Seq:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) Subquery:(2.6M) |
| multigrain/page | p1 | ok | 88.8 | 83.9 to 95.8 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/page | p10 | OVER | 100 | 93.8 to 108 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/page | count | ok | 51.8 | 49.9 to 54.0 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |
| multigrain/filtered | p1 | ok | 51.7 | 49.3 to 53.3 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/filtered | p10 | ok | 50.1 | 47.8 to 54.2 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/filtered | count | ok | 50.5 | 45.4 to 56.9 | 1.5M | 0 | Seq:orders(1000k) Seq:refunds(500k) |
| multigrain/sort-status | p1 | ok | 91.4 | 88.6 to 98.2 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/sort-status | p10 | OVER | 116 | 111 to 122 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/sort-status | count | ok | 57.8 | 52.8 to 64.4 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |
| multigrain/one-member | p1 | ok | 34.2 | 33.8 to 35.0 | 500k | 2 | Seq:refunds(500k) Subquery:(26) |
| multigrain/one-member | p10 | ok | 38.9 | 37.7 to 40.6 | 500k | 2 | Seq:refunds(500k) Subquery:(26) |
| multigrain/one-member | count | ok | 16.7 | 16.1 to 17.7 | 500k | 0 | Seq:refunds(500k) |
| multigrain/type-facet | p1 | ok | 69.9 | 66.8 to 72.6 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/type-facet | p10 | ok | 82.4 | 72.5 to 85.4 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/type-facet | count | ok | 50.3 | 49.0 to 51.5 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |
| multigrain/type-facet | facets | ok | 51.8 | 50.6 to 53.7 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |

88 measures, 29 over budget or timed out.
