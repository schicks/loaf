# loaf benchmark

- orders: 1000000, Postgres 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1), shared_buffers=128MB, work_mem=4MB, effective_cache_size=4GB
- indexes: pk
- tables: orders 1.0M (74 MB), customers 100k (7880 kB), order_items 3.0M (214 MB), payments 1.5M (119 MB), shipments 800k (57 MB), reviews 300k (19 MB), returns 50k (4224 kB), order_tags 1.5M (64 MB), warehouses 50 (32 kB), refunds 500k (44 MB)
- 7 timed runs after one warmup per measure; budgets (ms): %{count: 500, facets: 500, p1: 100, p10: 100}

| scenario | measure | verdict | median ms | min to max | rows read | sorts | scans (worst query) |
|---|---|---|---:|---|---:|---:|---|
| grain/key-only | p1 | ok | 0.16 | 0.14 to 0.53 | 26 | 0 | IdxOnly:orders(26) |
| grain/key-only | p10 | ok | 0.13 | 0.11 to 0.15 | 26 | 0 | IdxOnly:orders(26) |
| grain/key-only | count | ok | 13.4 | 13.4 to 14.4 | 1000k | 0 | Seq:orders(1000k) |
| grain/grain-attrs | p1 | ok | 0.16 | 0.14 to 0.4 | 26 | 0 | Index:orders(26) |
| grain/grain-attrs | p10 | ok | 0.15 | 0.13 to 0.22 | 26 | 0 | Index:orders(26) |
| grain/grain-attrs | count | ok | 13.3 | 13.2 to 13.5 | 1000k | 0 | Seq:orders(1000k) |
| filter/status | p1 | ok | 0.17 | 0.14 to 0.59 | 196 | 0 | Index:orders(196) |
| filter/status | p10 | ok | 0.2 | 0.17 to 0.68 | 258 | 0 | Index:orders(258) |
| filter/status | count | ok | 22.8 | 22.5 to 23.5 | 1000k | 0 | Seq:orders(1000k) |
| filter/status | facets | ok | 34.6 | 34.1 to 35.2 | 1000k | 2 | Seq:orders(1000k) |
| filter/tier | p1 | ok | 1.79 | 0.87 to 2.65 | 327 | 0 | IdxOnly:orders(109) Index:customers(109) Index:orders(109) |
| filter/tier | p10 | ok | 2.16 | 2.1 to 2.3 | 2.1k | 0 | IdxOnly:orders(119) Index:customers(976) Index:orders(977) |
| filter/tier | count | ok | 130 | 126 to 137 | 2.3M | 0 | Seq:customers(300k) Seq:orders(2.0M) |
| filter/tier | facets | ok | 239 | 237 to 243 | 2.3M | 2 | Seq:customers(300k) Seq:orders(2.0M) |
| filter/carrier | p1 | ok | 0.33 | 0.26 to 0.68 | 167 | 0 | IdxOnly:orders(90) Index:shipments(77) |
| filter/carrier | p10 | ok | 0.3 | 0.29 to 0.33 | 808 | 0 | IdxOnly:orders(76) Index:shipments(732) |
| filter/carrier | count | ok | 93.9 | 92.1 to 96.5 | 1.8M | 0 | Seq:orders(1000k) Seq:shipments(800k) |
| filter/carrier | facets | ok | 145 | 143 to 147 | 1.8M | 2 | Seq:orders(1000k) Seq:shipments(800k) |
| filter/region | p1 | ok | 0.46 | 0.36 to 0.8 | 167 | 0 | IdxOnly:orders(72) Index:shipments(62) Index:warehouses(33) |
| filter/region | p10 | ok | 0.52 | 0.49 to 0.57 | 1.1k | 0 | IdxOnly:orders(85) Index:shipments(951) Index:warehouses(50) |
| filter/region | count | ok | 94.0 | 89.5 to 96.8 | 1.8M | 0 | Seq:orders(1000k) Seq:shipments(800k) Seq:warehouses(150) |
| filter/region | facets | ok | 162 | 159 to 169 | 1.8M | 2 | Seq:orders(1000k) Seq:shipments(800k) Seq:warehouses(150) |
| filter/rating | p1 | ok | 0.31 | 0.28 to 0.67 | 286 | 0 | IdxOnly:orders(213) Index:reviews(73) |
| filter/rating | p10 | ok | 0.32 | 0.31 to 0.41 | 888 | 0 | IdxOnly:orders(182) Index:reviews(706) |
| filter/rating | count | ok | 68.3 | 67.7 to 69.2 | 1.3M | 0 | Seq:orders(1000k) Seq:reviews(300k) |
| filter/placed | p1 | ok | 0.18 | 0.15 to 0.41 | 236 | 0 | Index:orders(236) |
| filter/placed | p10 | ok | 0.16 | 0.16 to 0.18 | 258 | 0 | Index:orders(258) |
| filter/placed | count | ok | 19.5 | 19.1 to 20.1 | 1000k | 0 | Seq:orders(1000k) |
| filter/paid | p1 | OVER | 655 | 642 to 658 | 6.4M | 1 | Seq:orders(1000k) Seq:payments(4.5M) Subquery:(860k) |
| filter/paid | p10 | OVER | 637 | 633 to 749 | 6.4M | 1 | Seq:orders(1000k) Seq:payments(4.5M) Subquery:(860k) |
| filter/paid | count | OVER | 632 | 625 to 634 | 6.4M | 0 | Seq:orders(1000k) Seq:payments(4.5M) Subquery:(860k) |
| filter/has_returns | p1 | ok | 2.29 | 2.2 to 3.23 | 51k | 1 | IdxOnly:orders(550) Seq:returns(50k) |
| filter/has_returns | p10 | ok | 2.15 | 2.1 to 2.31 | 51k | 1 | IdxOnly:orders(834) Seq:returns(50k) |
| filter/has_returns | count | ok | 46.2 | 44.9 to 47.4 | 1.1M | 0 | Seq:orders(1000k) Seq:returns(150k) |
| attributes/1-plain-provider | p1 | ok | 0.3 | 0.27 to 0.58 | 48 | 0 | IdxOnly:orders(26) Index:shipments(22) |
| attributes/1-plain-provider | p10 | ok | 0.26 | 0.25 to 0.46 | 232 | 0 | IdxOnly:orders(26) Index:shipments(206) |
| attributes/1-plain-provider | count | ok | 18.0 | 17.5 to 29.9 | 1000k | 0 | Seq:orders(1000k) |
| attributes/1-aggregate-provider | p1 | OVER | 178 | 177 to 179 | 3.0M | 1 | IdxOnly:orders(26) Seq:order_items(3.0M) |
| attributes/1-aggregate-provider | p10 | OVER | 177 | 175 to 179 | 3.0M | 1 | IdxOnly:orders(26) Seq:order_items(3.0M) |
| attributes/1-aggregate-provider | count | ok | 18.0 | 17.5 to 19.2 | 1000k | 0 | Seq:orders(1000k) |
| attributes/4-providers | p1 | OVER | 175 | 171 to 178 | 3.0M | 1 | IdxOnly:orders(26) Index:customers(26) Index:orders(26) Index:reviews(9) Index:shipments(22) Seq:order_items(3.0M) |
| attributes/4-providers | p10 | OVER | 179 | 175 to 182 | 3.0M | 1 | IdxOnly:orders(26) Index:customers(251) Index:orders(251) Index:reviews(85) Index:shipments(206) Seq:order_items(3.0M) |
| attributes/4-providers | count | ok | 18.0 | 17.6 to 18.6 | 1000k | 0 | Seq:orders(1000k) |
| attributes/8-providers | p1 | OVER | 856 | 838 to 894 | 6.1M | 4 | IdxOnly:orders(26) Index:customers(26) Index:orders(26) Index:reviews(9) Index:shipments(44) Index:warehouses(19) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:payments(1.5M) Seq:returns(50k) |
| attributes/8-providers | p10 | OVER | 892 | 849 to 925 | 6.1M | 4 | IdxOnly:orders(26) Index:customers(251) Index:orders(251) Index:reviews(85) Index:shipments(412) Index:warehouses(50) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:payments(1.5M) Seq:returns(50k) |
| attributes/8-providers | count | ok | 20.8 | 19.9 to 21.1 | 1000k | 0 | Seq:orders(1000k) |
| attributes/all-15 | p1 | OVER | 453 | 436 to 469 | 6.1M | 4 | Index:customers(26) Index:orders(52) Index:reviews(9) Index:shipments(44) Index:warehouses(19) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:payments(1.5M) Seq:returns(50k) |
| attributes/all-15 | p10 | OVER | 449 | 436 to 453 | 6.1M | 4 | Index:customers(251) Index:orders(277) Index:reviews(85) Index:shipments(412) Index:warehouses(50) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:payments(1.5M) Seq:returns(50k) |
| attributes/all-15 | count | ok | 19.9 | 19.2 to 20.6 | 1000k | 0 | Seq:orders(1000k) |
| sort/grain-indexed | p1 | ok | 34.1 | 33.1 to 35.3 | 1000k | 1 | Seq:orders(1000k) |
| sort/grain-indexed | p10 | ok | 38.8 | 37.9 to 39.6 | 1000k | 1 | Seq:orders(1000k) |
| sort/grain-indexed | count | ok | 19.1 | 18.4 to 19.3 | 1000k | 0 | Seq:orders(1000k) |
| sort/plain-provider | p1 | OVER | 159 | 155 to 160 | 1.8M | 1 | Seq:orders(1000k) Seq:shipments(800k) |
| sort/plain-provider | p10 | OVER | 159 | 156 to 165 | 1.8M | 1 | Seq:orders(1000k) Seq:shipments(800k) |
| sort/plain-provider | count | ok | 18.1 | 17.8 to 18.4 | 1000k | 0 | Seq:orders(1000k) |
| sort/lookup-provider | p1 | OVER | 256 | 255 to 264 | 2.3M | 1 | Seq:customers(300k) Seq:orders(2.0M) |
| sort/lookup-provider | p10 | OVER | 271 | 266 to 276 | 2.3M | 1 | Seq:customers(300k) Seq:orders(2.0M) |
| sort/lookup-provider | count | ok | 18.1 | 17.8 to 18.6 | 1000k | 0 | Seq:orders(1000k) |
| sort/aggregate-provider | p1 | OVER | 1197 | 1126 to 1217 | 13.0M | 1 | Seq:order_items(9.0M) Seq:orders(1000k) Subquery:(3.0M) |
| sort/aggregate-provider | p10 | OVER | 1251 | 1237 to 1286 | 13.0M | 1 | Seq:order_items(9.0M) Seq:orders(1000k) Subquery:(3.0M) |
| sort/aggregate-provider | count | ok | 18.8 | 18.2 to 19.5 | 1000k | 0 | Seq:orders(1000k) |
| sort/multi-key | p1 | OVER | 1372 | 1333 to 1477 | 14.3M | 1 | Seq:customers(300k) Seq:order_items(9.0M) Seq:orders(2.0M) Subquery:(3.0M) |
| sort/multi-key | p10 | OVER | 1402 | 1349 to 1426 | 14.3M | 1 | Seq:customers(300k) Seq:order_items(9.0M) Seq:orders(2.0M) Subquery:(3.0M) |
| sort/multi-key | count | ok | 17.9 | 17.7 to 18.3 | 1000k | 0 | Seq:orders(1000k) |
| kitchen_sink/all-of-it | p1 | OVER | 2777 | 2777 to 2777 | 14.0M | 1 | Index:orders(76k) Index:reviews(0) Index:shipments(38k) Index:warehouses(38k) Seq:customers(300k) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:orders(1.0M) Seq:payments(4.5M) Seq:returns(100k) Seq:shipments(800k) Subquery:(2.7M) |
| kitchen_sink/all-of-it | p10 | OVER | 3290 | 3290 to 3290 | 14.0M | 1 | Index:orders(76k) Index:reviews(0) Index:shipments(38k) Index:warehouses(38k) Seq:customers(300k) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:orders(1.0M) Seq:payments(4.5M) Seq:returns(100k) Seq:shipments(800k) Subquery:(2.7M) |
| kitchen_sink/all-of-it | count | OVER | 646 | 584 to 714 | 2.5M | 0 | Index:customers(3.7k) Index:orders(24k) Seq:payments(1.5M) Seq:returns(150k) Seq:shipments(800k) |
| kitchen_sink/all-of-it | facets | OVER | 3209 | 3209 to 3209 | 27.0M | 8 | Index:customers(3.7k) Index:orders(21k) Index:shipments(3.7k) Index:warehouses(3.7k) Seq:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) Subquery:(2.6M) |
| kitchen_sink/grain-sort | p1 | OVER | 2924 | 2924 to 2924 | 14.0M | 1 | Index:orders(76k) Index:reviews(0) Index:shipments(38k) Index:warehouses(38k) Seq:customers(300k) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:orders(1.0M) Seq:payments(4.5M) Seq:returns(100k) Seq:shipments(800k) Subquery:(2.7M) |
| kitchen_sink/grain-sort | p10 | OVER | 3067 | 3067 to 3067 | 13.0M | 1 | Index:customers(67k) Index:orders(67k) Index:reviews(0) Index:shipments(34k) Index:warehouses(34k) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:orders(1.0M) Seq:payments(4.5M) Seq:returns(100k) Subquery:(2.7M) |
| kitchen_sink/grain-sort | count | OVER | 720 | 596 to 733 | 2.5M | 0 | Index:customers(3.7k) Index:orders(24k) Seq:payments(1.5M) Seq:returns(150k) Seq:shipments(800k) |
| kitchen_sink/grain-sort | facets | OVER | 3159 | 3159 to 3159 | 27.0M | 8 | Index:customers(3.7k) Index:orders(21k) Index:shipments(3.7k) Index:warehouses(3.7k) Seq:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) Subquery:(2.6M) |
| multigrain/page | p1 | ok | 100.0 | 98.4 to 103 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/page | p10 | OVER | 109 | 108 to 115 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/page | count | ok | 45.3 | 44.3 to 46.0 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |
| multigrain/filtered | p1 | ok | 49.3 | 48.1 to 51.1 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/filtered | p10 | ok | 48.7 | 48.0 to 50.3 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/filtered | count | ok | 47.8 | 47.6 to 53.8 | 1.5M | 0 | Seq:orders(1000k) Seq:refunds(500k) |
| multigrain/sort-status | p1 | OVER | 106 | 103 to 112 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/sort-status | p10 | OVER | 127 | 125 to 131 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/sort-status | count | ok | 47.3 | 47.1 to 48.5 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |
| multigrain/one-member | p1 | ok | 39.7 | 39.1 to 40.8 | 500k | 2 | Seq:refunds(500k) Subquery:(26) |
| multigrain/one-member | p10 | ok | 43.4 | 43.2 to 46.7 | 500k | 2 | Seq:refunds(500k) Subquery:(26) |
| multigrain/one-member | count | ok | 15.8 | 15.5 to 16.2 | 500k | 0 | Seq:refunds(500k) |
| multigrain/type-facet | p1 | ok | 82.0 | 81.0 to 89.2 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/type-facet | p10 | ok | 93.5 | 88.5 to 103 | 1.5M | 3 | Seq:orders(1000k) Seq:refunds(500k) Subquery:(52) |
| multigrain/type-facet | count | ok | 45.4 | 44.5 to 45.8 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |
| multigrain/type-facet | facets | ok | 45.9 | 45.0 to 46.7 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |

88 measures, 30 over budget or timed out.
