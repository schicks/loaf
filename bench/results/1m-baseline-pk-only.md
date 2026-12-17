# query-tables benchmark

- orders: 1000000, Postgres 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1), shared_buffers=128MB, work_mem=4MB, effective_cache_size=4GB
- indexes: pk
- tables: orders 1.0M (74 MB), customers 100k (7848 kB), order_items 3.0M (214 MB), payments 1.5M (119 MB), shipments 800k (57 MB), reviews 300k (19 MB), returns 50k (4192 kB), order_tags 1.5M (64 MB), warehouses 50 (32 kB)
- 7 timed runs after one warmup per measure; budgets (ms): %{count: 500, facets: 500, p1: 100, p10: 100}

| scenario | measure | verdict | median ms | min to max | rows read | sorts | scans (worst query) |
|---|---|---|---:|---|---:|---:|---|
| grain/key-only | p1 | ok | 0.32 | 0.27 to 0.58 | 26 | 0 | IdxOnly:orders(26) |
| grain/key-only | p10 | ok | 0.37 | 0.26 to 0.5 | 26 | 0 | IdxOnly:orders(26) |
| grain/key-only | count | ok | 21.4 | 21.1 to 31.4 | 1000k | 0 | Seq:orders(1000k) |
| grain/grain-attrs | p1 | ok | 0.22 | 0.16 to 0.43 | 26 | 0 | Index:orders(26) |
| grain/grain-attrs | p10 | ok | 0.15 | 0.14 to 0.25 | 26 | 0 | Index:orders(26) |
| grain/grain-attrs | count | ok | 21.7 | 20.9 to 34.2 | 1000k | 0 | Seq:orders(1000k) |
| filter/status | p1 | ok | 0.41 | 0.22 to 0.73 | 196 | 0 | Index:orders(196) |
| filter/status | p10 | ok | 0.28 | 0.23 to 0.32 | 258 | 0 | Index:orders(258) |
| filter/status | count | ok | 34.9 | 33.7 to 48.9 | 1000k | 0 | Seq:orders(1000k) |
| filter/status | facets | ok | 53.3 | 52.3 to 65.0 | 1000k | 2 | Seq:orders(1000k) |
| filter/tier | p1 | ok | 1.94 | 1.17 to 3.13 | 327 | 0 | IdxOnly:orders(109) Index:customers(109) Index:orders(109) |
| filter/tier | p10 | ok | 2.65 | 2.51 to 3.48 | 2.1k | 0 | IdxOnly:orders(119) Index:customers(976) Index:orders(977) |
| filter/tier | count | ok | 147 | 144 to 157 | 2.3M | 0 | Seq:customers(300k) Seq:orders(2.0M) |
| filter/tier | facets | ok | 285 | 275 to 305 | 2.3M | 2 | Seq:customers(300k) Seq:orders(2.0M) |
| filter/carrier | p1 | ok | 0.55 | 0.41 to 0.93 | 167 | 0 | IdxOnly:orders(90) Index:shipments(77) |
| filter/carrier | p10 | ok | 0.47 | 0.38 to 0.68 | 808 | 0 | IdxOnly:orders(76) Index:shipments(732) |
| filter/carrier | count | ok | 110 | 107 to 127 | 1.8M | 0 | Seq:orders(1000k) Seq:shipments(800k) |
| filter/carrier | facets | ok | 189 | 186 to 204 | 1.8M | 2 | Seq:orders(1000k) Seq:shipments(800k) |
| filter/region | p1 | ok | 0.67 | 0.59 to 1.16 | 167 | 0 | IdxOnly:orders(72) Index:shipments(62) Index:warehouses(33) |
| filter/region | p10 | ok | 0.82 | 0.78 to 0.98 | 1.1k | 0 | IdxOnly:orders(85) Index:shipments(951) Index:warehouses(38) |
| filter/region | count | ok | 107 | 104 to 121 | 1.8M | 0 | Seq:orders(1000k) Seq:shipments(800k) Seq:warehouses(150) |
| filter/region | facets | ok | 212 | 210 to 222 | 1.8M | 2 | Seq:orders(1000k) Seq:shipments(800k) Seq:warehouses(150) |
| filter/rating | p1 | ok | 0.52 | 0.41 to 0.81 | 286 | 0 | IdxOnly:orders(213) Index:reviews(73) |
| filter/rating | p10 | ok | 0.64 | 0.48 to 0.92 | 888 | 0 | IdxOnly:orders(182) Index:reviews(706) |
| filter/rating | count | ok | 72.0 | 69.4 to 81.4 | 1.3M | 0 | Seq:orders(1000k) Seq:reviews(300k) |
| filter/placed | p1 | ok | 0.37 | 0.2 to 0.8 | 236 | 0 | Index:orders(236) |
| filter/placed | p10 | ok | 0.34 | 0.18 to 0.53 | 258 | 0 | Index:orders(258) |
| filter/placed | count | ok | 29.3 | 28.1 to 39.8 | 1000k | 0 | Seq:orders(1000k) |
| filter/paid | p1 | OVER | 825 | 816 to 852 | 6.4M | 1 | Seq:orders(1000k) Seq:payments(4.5M) Subquery:(860k) |
| filter/paid | p10 | OVER | 824 | 815 to 865 | 6.4M | 1 | Seq:orders(1000k) Seq:payments(4.5M) Subquery:(860k) |
| filter/paid | count | OVER | 807 | 791 to 819 | 6.4M | 0 | Seq:orders(1000k) Seq:payments(4.5M) Subquery:(860k) |
| filter/has_returns | p1 | ok | 3.54 | 3.26 to 4.06 | 51k | 1 | IdxOnly:orders(550) Seq:returns(50k) |
| filter/has_returns | p10 | ok | 3.38 | 3.29 to 3.8 | 51k | 1 | IdxOnly:orders(834) Seq:returns(50k) |
| filter/has_returns | count | ok | 63.1 | 55.4 to 78.3 | 1.1M | 0 | Seq:orders(1000k) Seq:returns(150k) |
| attributes/1-plain-provider | p1 | ok | 0.37 | 0.31 to 0.71 | 48 | 0 | IdxOnly:orders(26) Index:shipments(22) |
| attributes/1-plain-provider | p10 | ok | 0.34 | 0.26 to 0.46 | 232 | 0 | IdxOnly:orders(26) Index:shipments(206) |
| attributes/1-plain-provider | count | ok | 27.2 | 26.5 to 27.8 | 1000k | 0 | Seq:orders(1000k) |
| attributes/1-aggregate-provider | p1 | OVER | 253 | 250 to 258 | 3.0M | 1 | IdxOnly:orders(26) Seq:order_items(3.0M) |
| attributes/1-aggregate-provider | p10 | OVER | 254 | 252 to 262 | 3.0M | 1 | IdxOnly:orders(26) Seq:order_items(3.0M) |
| attributes/1-aggregate-provider | count | ok | 26.7 | 25.8 to 27.1 | 1000k | 0 | Seq:orders(1000k) |
| attributes/4-providers | p1 | OVER | 249 | 245 to 253 | 3.0M | 1 | IdxOnly:orders(26) Index:customers(26) Index:orders(26) Index:reviews(9) Index:shipments(22) Seq:order_items(3.0M) |
| attributes/4-providers | p10 | OVER | 250 | 248 to 256 | 3.0M | 1 | IdxOnly:orders(26) Index:customers(251) Index:orders(251) Index:reviews(85) Index:shipments(206) Seq:order_items(3.0M) |
| attributes/4-providers | count | ok | 25.9 | 25.2 to 27.4 | 1000k | 0 | Seq:orders(1000k) |
| attributes/8-providers | p1 | OVER | 1213 | 1190 to 1272 | 6.1M | 4 | IdxOnly:orders(26) Index:customers(26) Index:orders(26) Index:reviews(9) Index:shipments(44) Index:warehouses(19) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:payments(1.5M) Seq:returns(50k) |
| attributes/8-providers | p10 | OVER | 1216 | 1205 to 1225 | 6.1M | 4 | IdxOnly:orders(26) Index:customers(251) Index:orders(251) Index:reviews(85) Index:shipments(412) Index:warehouses(50) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:payments(1.5M) Seq:returns(50k) |
| attributes/8-providers | count | ok | 27.1 | 26.2 to 28.2 | 1000k | 0 | Seq:orders(1000k) |
| attributes/all-15 | p1 | OVER | 616 | 604 to 647 | 6.1M | 4 | Index:customers(26) Index:orders(52) Index:reviews(9) Index:shipments(44) Index:warehouses(19) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:payments(1.5M) Seq:returns(50k) |
| attributes/all-15 | p10 | OVER | 622 | 604 to 641 | 6.1M | 4 | Index:customers(251) Index:orders(277) Index:reviews(85) Index:shipments(412) Index:warehouses(50) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:payments(1.5M) Seq:returns(50k) |
| attributes/all-15 | count | ok | 26.3 | 26.0 to 27.4 | 1000k | 0 | Seq:orders(1000k) |
| sort/grain-indexed | p1 | ok | 50.7 | 49.4 to 51.1 | 1000k | 1 | Seq:orders(1000k) |
| sort/grain-indexed | p10 | ok | 54.8 | 53.7 to 55.4 | 1000k | 1 | Seq:orders(1000k) |
| sort/grain-indexed | count | ok | 24.6 | 24.0 to 27.8 | 1000k | 0 | Seq:orders(1000k) |
| sort/plain-provider | p1 | OVER | 175 | 172 to 176 | 1.8M | 1 | Seq:orders(1000k) Seq:shipments(800k) |
| sort/plain-provider | p10 | OVER | 181 | 179 to 182 | 1.8M | 1 | Seq:orders(1000k) Seq:shipments(800k) |
| sort/plain-provider | count | ok | 24.2 | 23.7 to 25.0 | 1000k | 0 | Seq:orders(1000k) |
| sort/lookup-provider | p1 | OVER | 278 | 273 to 290 | 2.3M | 1 | Seq:customers(300k) Seq:orders(2.0M) |
| sort/lookup-provider | p10 | OVER | 294 | 291 to 310 | 2.3M | 1 | Seq:customers(300k) Seq:orders(2.0M) |
| sort/lookup-provider | count | ok | 25.2 | 23.6 to 25.7 | 1000k | 0 | Seq:orders(1000k) |
| sort/aggregate-provider | p1 | OVER | 1502 | 1485 to 1527 | 13.0M | 1 | Seq:order_items(9.0M) Seq:orders(1000k) Subquery:(3.0M) |
| sort/aggregate-provider | p10 | OVER | 1518 | 1494 to 1559 | 13.0M | 1 | Seq:order_items(9.0M) Seq:orders(1000k) Subquery:(3.0M) |
| sort/aggregate-provider | count | ok | 27.3 | 26.0 to 28.1 | 1000k | 0 | Seq:orders(1000k) |
| sort/multi-key | p1 | OVER | 1770 | 1720 to 1842 | 14.3M | 1 | Seq:customers(300k) Seq:order_items(9.0M) Seq:orders(2.0M) Subquery:(3.0M) |
| sort/multi-key | p10 | OVER | 1793 | 1735 to 1904 | 14.3M | 1 | Seq:customers(300k) Seq:order_items(9.0M) Seq:orders(2.0M) Subquery:(3.0M) |
| sort/multi-key | count | ok | 27.1 | 25.2 to 37.0 | 1000k | 0 | Seq:orders(1000k) |
| kitchen_sink/all-of-it | p1 | OVER | 3940 | 3940 to 3940 | 14.0M | 1 | Index:orders(76k) Index:reviews(0) Index:shipments(38k) Index:warehouses(38k) Seq:customers(300k) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:orders(1.0M) Seq:payments(4.5M) Seq:returns(100k) Seq:shipments(800k) Subquery:(2.7M) |
| kitchen_sink/all-of-it | p10 | OVER | 4039 | 4039 to 4039 | 14.0M | 1 | Index:orders(76k) Index:reviews(0) Index:shipments(38k) Index:warehouses(38k) Seq:customers(300k) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:orders(1.0M) Seq:payments(4.5M) Seq:returns(100k) Seq:shipments(800k) Subquery:(2.7M) |
| kitchen_sink/all-of-it | count | OVER | 969 | 947 to 1080 | 8.1M | 0 | Index:customers(3.7k) Index:orders(21k) Seq:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) Subquery:(2.6M) |
| kitchen_sink/all-of-it | facets | OVER | 3945 | 3945 to 3945 | 27.0M | 8 | Index:customers(10k) Index:orders(28k) Seq:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) Subquery:(2.6M) |
| kitchen_sink/grain-sort | p1 | OVER | 4101 | 4101 to 4101 | 14.0M | 1 | Index:orders(76k) Index:reviews(0) Index:shipments(38k) Index:warehouses(38k) Seq:customers(300k) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:orders(1.0M) Seq:payments(4.5M) Seq:returns(100k) Seq:shipments(800k) Subquery:(2.7M) |
| kitchen_sink/grain-sort | p10 | OVER | 4006 | 4006 to 4006 | 13.0M | 1 | Index:customers(67k) Index:orders(67k) Index:reviews(0) Index:shipments(34k) Index:warehouses(34k) Seq:order_items(3.0M) Seq:order_tags(1.5M) Seq:orders(1.0M) Seq:payments(4.5M) Seq:returns(100k) Subquery:(2.7M) |
| kitchen_sink/grain-sort | count | OVER | 959 | 939 to 978 | 8.1M | 0 | Index:customers(3.7k) Index:orders(21k) Seq:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) Subquery:(2.6M) |
| kitchen_sink/grain-sort | facets | OVER | 3807 | 3807 to 3807 | 27.0M | 8 | Index:customers(3.7k) Index:orders(21k) Index:shipments(3.7k) Index:warehouses(3.7k) Seq:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) Subquery:(2.6M) |

72 measures, 27 over budget or timed out.
