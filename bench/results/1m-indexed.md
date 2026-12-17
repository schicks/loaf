# query-tables benchmark

- orders: 1000000, Postgres 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1), shared_buffers=128MB, work_mem=4MB, effective_cache_size=4GB
- indexes: pk,fk,filter,sort
- tables: orders 1.0M (168 MB), customers 100k (11 MB), order_items 3.0M (257 MB), payments 1.5M (149 MB), shipments 800k (105 MB), reviews 300k (29 MB), returns 50k (5336 kB), order_tags 1.5M (91 MB), warehouses 50 (48 kB)
- 7 timed runs after one warmup per measure; budgets (ms): %{count: 500, facets: 500, p1: 100, p10: 100}

| scenario | measure | verdict | median ms | min to max | rows read | sorts | scans (worst query) |
|---|---|---|---:|---|---:|---:|---|
| grain/key-only | p1 | ok | 0.18 | 0.14 to 0.67 | 26 | 0 | IdxOnly:orders(26) |
| grain/key-only | p10 | ok | 0.15 | 0.14 to 0.2 | 26 | 0 | IdxOnly:orders(26) |
| grain/key-only | count | ok | 19.0 | 18.3 to 19.3 | 1000k | 0 | Seq:orders(1000k) |
| grain/grain-attrs | p1 | ok | 0.26 | 0.17 to 0.55 | 26 | 0 | Index:orders(26) |
| grain/grain-attrs | p10 | ok | 0.24 | 0.17 to 0.39 | 26 | 0 | Index:orders(26) |
| grain/grain-attrs | count | ok | 18.9 | 18.5 to 19.5 | 1000k | 0 | Seq:orders(1000k) |
| filter/status | p1 | ok | 0.28 | 0.2 to 0.71 | 196 | 0 | Index:orders(196) |
| filter/status | p10 | ok | 0.24 | 0.2 to 0.28 | 258 | 0 | Index:orders(258) |
| filter/status | count | ok | 11.8 | 11.5 to 12.9 | 125k | 0 | IdxOnly:orders(125k) |
| filter/status | facets | ok | 52.1 | 52.0 to 52.8 | 1000k | 2 | Seq:orders(1000k) |
| filter/tier | p1 | ok | 1.55 | 1.31 to 2.0 | 327 | 0 | IdxOnly:orders(109) Index:customers(109) Index:orders(109) |
| filter/tier | p10 | ok | 2.95 | 2.75 to 4.05 | 2.1k | 0 | IdxOnly:orders(119) Index:customers(976) Index:orders(977) |
| filter/tier | count | ok | 141 | 138 to 143 | 2.0M | 0 | IdxOnly:customers(25k) Seq:orders(2.0M) |
| filter/tier | facets | ok | 287 | 274 to 302 | 2.3M | 2 | Seq:customers(300k) Seq:orders(2.0M) |
| filter/carrier | p1 | ok | 0.81 | 0.69 to 0.99 | 167 | 0 | IdxOnly:orders(90) Index:shipments(77) |
| filter/carrier | p10 | ok | 0.73 | 0.67 to 0.94 | 808 | 0 | IdxOnly:orders(76) Index:shipments(732) |
| filter/carrier | count | ok | 94.8 | 92.9 to 98.5 | 1.3M | 0 | IdxOnly:shipments(267k) Seq:orders(1000k) |
| filter/carrier | facets | ok | 188 | 186 to 191 | 1.8M | 2 | Seq:orders(1000k) Seq:shipments(800k) |
| filter/region | p1 | ok | 0.81 | 0.69 to 1.17 | 167 | 0 | IdxOnly:orders(72) Index:shipments(62) Index:warehouses(33) |
| filter/region | p10 | ok | 0.84 | 0.75 to 0.97 | 1.1k | 0 | IdxOnly:orders(85) Index:shipments(951) Index:warehouses(50) |
| filter/region | count | ok | 109 | 108 to 113 | 1.8M | 0 | Seq:orders(1000k) Seq:shipments(800k) Seq:warehouses(150) |
| filter/region | facets | ok | 224 | 216 to 230 | 1.8M | 2 | Seq:orders(1000k) Seq:shipments(800k) Seq:warehouses(150) |
| filter/rating | p1 | ok | 0.63 | 0.39 to 0.98 | 286 | 0 | IdxOnly:orders(213) Index:reviews(73) |
| filter/rating | p10 | ok | 0.44 | 0.37 to 0.54 | 888 | 0 | IdxOnly:orders(182) Index:reviews(706) |
| filter/rating | count | ok | 69.4 | 67.4 to 71.2 | 1.1M | 0 | IdxOnly:reviews(113k) Seq:orders(1000k) |
| filter/placed | p1 | ok | 0.42 | 0.33 to 0.76 | 236 | 0 | Index:orders(236) |
| filter/placed | p10 | ok | 0.18 | 0.17 to 0.2 | 258 | 0 | Index:orders(258) |
| filter/placed | count | ok | 8.17 | 7.98 to 8.84 | 90k | 0 | IdxOnly:orders(90k) |
| filter/paid | p1 | ok | 0.51 | 0.33 to 1.08 | 190 | 0 | IdxOnly:orders(76) Index:payments(114) |
| filter/paid | p10 | ok | 0.84 | 0.76 to 1.05 | 1.3k | 0 | IdxOnly:orders(78) Index:payments(1.3k) |
| filter/paid | count | ok | 452 | 445 to 459 | 6.4M | 0 | Index:payments(4.5M) Seq:orders(1000k) Subquery:(860k) |
| filter/has_returns | p1 | ok | 0.67 | 0.48 to 1.37 | 576 | 0 | IdxOnly:orders(550) IdxOnly:returns(26) |
| filter/has_returns | p10 | ok | 0.52 | 0.42 to 0.54 | 1.1k | 0 | IdxOnly:orders(834) IdxOnly:returns(251) |
| filter/has_returns | count | ok | 52.5 | 48.5 to 58.3 | 1.0M | 0 | IdxOnly:returns(50k) Seq:orders(1000k) |
| attributes/1-plain-provider | p1 | ok | 0.61 | 0.38 to 0.77 | 48 | 0 | IdxOnly:orders(26) Index:shipments(22) |
| attributes/1-plain-provider | p10 | ok | 0.39 | 0.36 to 0.6 | 232 | 0 | IdxOnly:orders(26) Index:shipments(206) |
| attributes/1-plain-provider | count | ok | 19.5 | 19.3 to 20.4 | 1000k | 0 | Seq:orders(1000k) |
| attributes/1-aggregate-provider | p1 | ok | 0.53 | 0.32 to 1.01 | 103 | 0 | IdxOnly:orders(26) Index:order_items(77) |
| attributes/1-aggregate-provider | p10 | ok | 0.48 | 0.4 to 0.71 | 809 | 0 | IdxOnly:orders(26) Index:order_items(783) |
| attributes/1-aggregate-provider | count | ok | 18.8 | 18.3 to 19.4 | 1000k | 0 | Seq:orders(1000k) |
| attributes/4-providers | p1 | ok | 1.72 | 1.58 to 2.24 | 186 | 0 | IdxOnly:orders(26) Index:customers(26) Index:order_items(77) Index:orders(26) Index:reviews(9) Index:shipments(22) |
| attributes/4-providers | p10 | ok | 2.39 | 2.19 to 2.72 | 1.6k | 0 | IdxOnly:orders(26) Index:customers(251) Index:order_items(783) Index:orders(251) Index:reviews(85) Index:shipments(206) |
| attributes/4-providers | count | ok | 18.6 | 18.2 to 19.4 | 1000k | 0 | Seq:orders(1000k) |
| attributes/8-providers | p1 | ok | 2.85 | 2.75 to 4.07 | 303 | 0 | IdxOnly:orders(26) Index:customers(26) Index:order_items(77) Index:order_tags(33) Index:orders(26) Index:payments(39) Index:returns(4) Index:reviews(9) Index:shipments(44) Index:warehouses(19) |
| attributes/8-providers | p10 | ok | 3.99 | 3.69 to 5.87 | 2.6k | 0 | IdxOnly:orders(26) Index:customers(251) Index:order_items(783) Index:order_tags(380) Index:orders(251) Index:payments(377) Index:returns(15) Index:reviews(85) Index:shipments(412) Index:warehouses(50) |
| attributes/8-providers | count | ok | 18.3 | 18.1 to 19.9 | 1000k | 0 | Seq:orders(1000k) |
| attributes/all-15 | p1 | ok | 2.79 | 2.69 to 3.43 | 303 | 0 | Index:customers(26) Index:order_items(77) Index:order_tags(33) Index:orders(52) Index:payments(39) Index:returns(4) Index:reviews(9) Index:shipments(44) Index:warehouses(19) |
| attributes/all-15 | p10 | ok | 3.72 | 3.65 to 4.48 | 2.6k | 0 | Index:customers(251) Index:order_items(783) Index:order_tags(380) Index:orders(277) Index:payments(377) Index:returns(15) Index:reviews(85) Index:shipments(412) Index:warehouses(50) |
| attributes/all-15 | count | ok | 18.2 | 17.7 to 18.5 | 1000k | 0 | Seq:orders(1000k) |
| sort/grain-indexed | p1 | ok | 0.16 | 0.13 to 0.39 | 26 | 0 | IdxOnly:orders(26) |
| sort/grain-indexed | p10 | ok | 0.2 | 0.18 to 0.22 | 251 | 0 | IdxOnly:orders(251) |
| sort/grain-indexed | count | ok | 17.5 | 17.0 to 18.9 | 1000k | 0 | Seq:orders(1000k) |
| sort/plain-provider | p1 | OVER | 169 | 168 to 174 | 1.8M | 1 | Seq:orders(1000k) Seq:shipments(800k) |
| sort/plain-provider | p10 | OVER | 176 | 173 to 184 | 1.8M | 1 | Seq:orders(1000k) Seq:shipments(800k) |
| sort/plain-provider | count | ok | 17.1 | 16.9 to 17.7 | 1000k | 0 | Seq:orders(1000k) |
| sort/lookup-provider | p1 | OVER | 271 | 266 to 283 | 2.3M | 1 | Seq:customers(300k) Seq:orders(2.0M) |
| sort/lookup-provider | p10 | OVER | 297 | 291 to 305 | 2.3M | 1 | Seq:customers(300k) Seq:orders(2.0M) |
| sort/lookup-provider | count | ok | 16.9 | 16.7 to 17.4 | 1000k | 0 | Seq:orders(1000k) |
| sort/aggregate-provider | p1 | OVER | 784 | 765 to 802 | 10.0M | 1 | IdxOnly:orders(1000k) Index:order_items(9.0M) |
| sort/aggregate-provider | p10 | OVER | 941 | 935 to 971 | 10.0M | 1 | IdxOnly:orders(1000k) Index:order_items(9.0M) |
| sort/aggregate-provider | count | ok | 28.6 | 27.7 to 28.8 | 1000k | 0 | Seq:orders(1000k) |
| sort/multi-key | p1 | OVER | 1023 | 1004 to 1039 | 11.3M | 1 | IdxOnly:orders(1000k) Index:order_items(9.0M) Seq:customers(300k) Seq:orders(1000k) |
| sort/multi-key | p10 | OVER | 1153 | 1136 to 1192 | 11.3M | 1 | IdxOnly:orders(1000k) Index:order_items(9.0M) Seq:customers(300k) Seq:orders(1000k) |
| sort/multi-key | count | ok | 28.4 | 27.3 to 29.0 | 1000k | 0 | Seq:orders(1000k) |
| kitchen_sink/all-of-it | p1 | OVER | 1533 | 1519 to 1556 | 20.5M | 2 | IdxOnly:returns(150k) Index:customers(76k) Index:order_items(9.0M) Index:order_tags(4.5M) Index:orders(76k) Index:payments(4.5M) Index:reviews(0) Index:shipments(38k) Index:warehouses(38k) Seq:orders(1000k) Seq:returns(150k) Seq:shipments(800k) Subquery:(150k) |
| kitchen_sink/all-of-it | p10 | OVER | 1543 | 1524 to 1607 | 20.3M | 2 | IdxOnly:returns(0) Index:customers(76k) Index:order_items(9.0M) Index:order_tags(4.5M) Index:orders(76k) Index:payments(4.5M) Index:reviews(0) Index:shipments(34k) Index:warehouses(34k) Seq:orders(1000k) Seq:returns(150k) Seq:shipments(800k) Subquery:(150k) |
| kitchen_sink/all-of-it | count | OVER | 533 | 527 to 543 | 5.5M | 1 | Index:customers(3.7k) Index:orders(21k) Index:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) |
| kitchen_sink/all-of-it | facets | OVER | 2184 | 2184 to 2184 | 22.0M | 12 | Index:customers(10k) Index:orders(28k) Index:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) |
| kitchen_sink/grain-sort | p1 | OVER | 1527 | 1508 to 1542 | 20.5M | 2 | IdxOnly:returns(150k) Index:customers(76k) Index:order_items(9.0M) Index:order_tags(4.5M) Index:orders(76k) Index:payments(4.5M) Index:reviews(0) Index:shipments(38k) Index:warehouses(38k) Seq:orders(1000k) Seq:returns(150k) Seq:shipments(800k) Subquery:(150k) |
| kitchen_sink/grain-sort | p10 | OVER | 1627 | 1596 to 1680 | 20.3M | 2 | IdxOnly:returns(0) Index:customers(67k) Index:order_items(9.0M) Index:order_tags(4.5M) Index:orders(67k) Index:payments(4.5M) Index:reviews(0) Index:shipments(34k) Index:warehouses(34k) Seq:orders(1.0M) Seq:returns(150k) Seq:shipments(800k) Subquery:(150k) |
| kitchen_sink/grain-sort | count | OVER | 528 | 522 to 549 | 5.5M | 1 | Index:customers(3.7k) Index:orders(21k) Index:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) |
| kitchen_sink/grain-sort | facets | OVER | 2169 | 2169 to 2169 | 22.0M | 12 | Index:customers(10k) Index:orders(28k) Index:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) |

72 measures, 16 over budget or timed out.
