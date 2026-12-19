# loaf benchmark

- orders: 1000000, Postgres 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1), shared_buffers=128MB, work_mem=4MB, effective_cache_size=4GB
- indexes: pk,fk,filter,sort
- tables: orders 1.0M (168 MB), customers 100k (11 MB), order_items 3.0M (257 MB), payments 1.5M (149 MB), shipments 800k (105 MB), reviews 300k (29 MB), returns 50k (5304 kB), order_tags 1.5M (91 MB), warehouses 50 (48 kB), refunds 500k (104 MB)
- 7 timed runs after one warmup per measure; budgets (ms): %{count: 500, facets: 500, p1: 100, p10: 100}

| scenario | measure | verdict | median ms | min to max | rows read | sorts | scans (worst query) |
|---|---|---|---:|---|---:|---:|---|
| grain/key-only | p1 | ok | 0.23 | 0.14 to 0.63 | 26 | 0 | IdxOnly:orders(26) |
| grain/key-only | p10 | ok | 0.13 | 0.12 to 0.15 | 26 | 0 | IdxOnly:orders(26) |
| grain/key-only | count | ok | 15.0 | 14.2 to 22.7 | 1000k | 0 | Seq:orders(1000k) |
| grain/grain-attrs | p1 | ok | 0.15 | 0.14 to 0.37 | 26 | 0 | Index:orders(26) |
| grain/grain-attrs | p10 | ok | 0.15 | 0.13 to 0.31 | 26 | 0 | Index:orders(26) |
| grain/grain-attrs | count | ok | 13.7 | 13.2 to 19.5 | 1000k | 0 | Seq:orders(1000k) |
| filter/status | p1 | ok | 0.35 | 0.14 to 0.63 | 196 | 0 | Index:orders(196) |
| filter/status | p10 | ok | 0.17 | 0.14 to 0.19 | 258 | 0 | Index:orders(258) |
| filter/status | count | ok | 7.53 | 7.43 to 8.36 | 125k | 0 | IdxOnly:orders(125k) |
| filter/status | facets | ok | 36.9 | 35.3 to 45.9 | 1000k | 2 | Seq:orders(1000k) |
| filter/tier | p1 | ok | 1.18 | 0.99 to 1.81 | 327 | 0 | IdxOnly:orders(109) Index:customers(109) Index:orders(109) |
| filter/tier | p10 | ok | 2.19 | 2.03 to 2.67 | 2.1k | 0 | IdxOnly:orders(119) Index:customers(976) Index:orders(977) |
| filter/tier | count | ok | 128 | 121 to 136 | 2.0M | 0 | IdxOnly:customers(25k) Seq:orders(2.0M) |
| filter/tier | facets | ok | 220 | 214 to 231 | 2.3M | 2 | Seq:customers(300k) Seq:orders(2.0M) |
| filter/carrier | p1 | ok | 0.39 | 0.29 to 0.72 | 167 | 0 | IdxOnly:orders(90) Index:shipments(77) |
| filter/carrier | p10 | ok | 0.38 | 0.37 to 0.65 | 808 | 0 | IdxOnly:orders(76) Index:shipments(732) |
| filter/carrier | count | ok | 86.9 | 81.9 to 92.5 | 1.8M | 0 | Seq:orders(1000k) Seq:shipments(800k) |
| filter/carrier | facets | ok | 138 | 133 to 148 | 1.8M | 2 | Seq:orders(1000k) Seq:shipments(800k) |
| filter/region | p1 | ok | 0.5 | 0.42 to 0.76 | 167 | 0 | IdxOnly:orders(72) Index:shipments(62) Index:warehouses(33) |
| filter/region | p10 | ok | 0.57 | 0.42 to 0.74 | 1.1k | 0 | IdxOnly:orders(85) Index:shipments(951) Index:warehouses(38) |
| filter/region | count | ok | 79.5 | 75.9 to 91.9 | 1.8M | 0 | Seq:orders(1000k) Seq:shipments(800k) Seq:warehouses(150) |
| filter/region | facets | ok | 156 | 151 to 160 | 1.8M | 2 | Seq:orders(1000k) Seq:shipments(800k) Seq:warehouses(150) |
| filter/rating | p1 | ok | 0.32 | 0.28 to 0.63 | 286 | 0 | IdxOnly:orders(213) Index:reviews(73) |
| filter/rating | p10 | ok | 0.31 | 0.29 to 0.33 | 888 | 0 | IdxOnly:orders(182) Index:reviews(706) |
| filter/rating | count | ok | 52.5 | 51.2 to 58.2 | 1.3M | 0 | Seq:orders(1000k) Seq:reviews(300k) |
| filter/placed | p1 | ok | 0.26 | 0.13 to 0.39 | 236 | 0 | Index:orders(236) |
| filter/placed | p10 | ok | 0.16 | 0.14 to 0.17 | 258 | 0 | Index:orders(258) |
| filter/placed | count | ok | 5.11 | 5.04 to 5.17 | 90k | 0 | IdxOnly:orders(90k) |
| filter/paid | p1 | ok | 0.26 | 0.19 to 0.52 | 190 | 0 | IdxOnly:orders(76) Index:payments(114) |
| filter/paid | p10 | ok | 0.38 | 0.37 to 0.43 | 1.3k | 0 | IdxOnly:orders(78) Index:payments(1.3k) |
| filter/paid | count | ok | 311 | 296 to 317 | 6.4M | 0 | Index:payments(4.5M) Seq:orders(1000k) Subquery:(860k) |
| filter/has_returns | p1 | ok | 0.3 | 0.24 to 0.6 | 576 | 0 | IdxOnly:orders(550) IdxOnly:returns(26) |
| filter/has_returns | p10 | ok | 0.28 | 0.27 to 0.35 | 1.1k | 0 | IdxOnly:orders(834) IdxOnly:returns(251) |
| filter/has_returns | count | ok | 36.5 | 35.0 to 46.4 | 1.1M | 0 | Seq:orders(1000k) Seq:returns(150k) |
| attributes/1-plain-provider | p1 | ok | 0.31 | 0.26 to 0.4 | 48 | 0 | IdxOnly:orders(26) Index:shipments(22) |
| attributes/1-plain-provider | p10 | ok | 0.26 | 0.24 to 0.32 | 232 | 0 | IdxOnly:orders(26) Index:shipments(206) |
| attributes/1-plain-provider | count | ok | 12.9 | 12.6 to 19.3 | 1000k | 0 | Seq:orders(1000k) |
| attributes/1-aggregate-provider | p1 | ok | 0.27 | 0.24 to 0.73 | 103 | 0 | IdxOnly:orders(26) Index:order_items(77) |
| attributes/1-aggregate-provider | p10 | ok | 0.37 | 0.33 to 0.51 | 809 | 0 | IdxOnly:orders(26) Index:order_items(783) |
| attributes/1-aggregate-provider | count | ok | 13.8 | 12.5 to 19.1 | 1000k | 0 | Seq:orders(1000k) |
| attributes/4-providers | p1 | ok | 1.25 | 0.98 to 1.68 | 186 | 0 | IdxOnly:orders(26) Index:customers(26) Index:order_items(77) Index:orders(26) Index:reviews(9) Index:shipments(22) |
| attributes/4-providers | p10 | ok | 1.61 | 1.41 to 1.88 | 1.6k | 0 | IdxOnly:orders(26) Index:customers(251) Index:order_items(783) Index:orders(251) Index:reviews(85) Index:shipments(206) |
| attributes/4-providers | count | ok | 12.3 | 11.9 to 19.3 | 1000k | 0 | Seq:orders(1000k) |
| attributes/8-providers | p1 | ok | 2.2 | 1.71 to 3.54 | 303 | 0 | IdxOnly:orders(26) Index:customers(26) Index:order_items(77) Index:order_tags(33) Index:orders(26) Index:payments(39) Index:returns(4) Index:reviews(9) Index:shipments(44) Index:warehouses(19) |
| attributes/8-providers | p10 | ok | 2.6 | 2.41 to 2.89 | 2.6k | 0 | IdxOnly:orders(26) Index:customers(251) Index:order_items(783) Index:order_tags(380) Index:orders(251) Index:payments(377) Index:returns(15) Index:reviews(85) Index:shipments(412) Index:warehouses(50) |
| attributes/8-providers | count | ok | 12.1 | 11.8 to 20.6 | 1000k | 0 | Seq:orders(1000k) |
| attributes/all-15 | p1 | ok | 2.08 | 1.94 to 2.43 | 303 | 0 | Index:customers(26) Index:order_items(77) Index:order_tags(33) Index:orders(52) Index:payments(39) Index:returns(4) Index:reviews(9) Index:shipments(44) Index:warehouses(19) |
| attributes/all-15 | p10 | ok | 2.54 | 2.38 to 2.94 | 2.6k | 0 | Index:customers(251) Index:order_items(783) Index:order_tags(380) Index:orders(277) Index:payments(377) Index:returns(15) Index:reviews(85) Index:shipments(412) Index:warehouses(50) |
| attributes/all-15 | count | ok | 12.2 | 12.0 to 19.6 | 1000k | 0 | Seq:orders(1000k) |
| sort/grain-indexed | p1 | ok | 0.15 | 0.11 to 0.36 | 26 | 0 | IdxOnly:orders(26) |
| sort/grain-indexed | p10 | ok | 0.17 | 0.16 to 0.22 | 251 | 0 | IdxOnly:orders(251) |
| sort/grain-indexed | count | ok | 12.3 | 11.6 to 18.8 | 1000k | 0 | Seq:orders(1000k) |
| sort/plain-provider | p1 | OVER | 127 | 123 to 137 | 1.8M | 1 | Seq:orders(1000k) Seq:shipments(800k) |
| sort/plain-provider | p10 | OVER | 129 | 124 to 135 | 1.8M | 1 | Seq:orders(1000k) Seq:shipments(800k) |
| sort/plain-provider | count | ok | 12.2 | 11.9 to 19.1 | 1000k | 0 | Seq:orders(1000k) |
| sort/lookup-provider | p1 | OVER | 200 | 194 to 208 | 2.3M | 1 | Seq:customers(300k) Seq:orders(2.0M) |
| sort/lookup-provider | p10 | OVER | 210 | 204 to 218 | 2.3M | 1 | Seq:customers(300k) Seq:orders(2.0M) |
| sort/lookup-provider | count | ok | 12.0 | 11.9 to 18.9 | 1000k | 0 | Seq:orders(1000k) |
| sort/aggregate-provider | p1 | OVER | 500 | 481 to 513 | 10.0M | 1 | IdxOnly:orders(1000k) Index:order_items(9.0M) |
| sort/aggregate-provider | p10 | OVER | 657 | 641 to 671 | 10.0M | 1 | IdxOnly:orders(1000k) Index:order_items(9.0M) |
| sort/aggregate-provider | count | ok | 20.4 | 19.6 to 22.8 | 1000k | 0 | Seq:orders(1000k) |
| sort/multi-key | p1 | OVER | 770 | 737 to 795 | 11.3M | 1 | IdxOnly:orders(1000k) Index:order_items(9.0M) Seq:customers(300k) Seq:orders(1000k) |
| sort/multi-key | p10 | OVER | 747 | 732 to 765 | 11.3M | 1 | IdxOnly:orders(1000k) Index:order_items(9.0M) Seq:customers(300k) Seq:orders(1000k) |
| sort/multi-key | count | ok | 19.9 | 19.0 to 21.6 | 1000k | 0 | Seq:orders(1000k) |
| kitchen_sink/all-of-it | p1 | OVER | 1127 | 1119 to 1177 | 20.5M | 2 | IdxOnly:returns(150k) Index:customers(76k) Index:order_items(9.0M) Index:order_tags(4.5M) Index:orders(76k) Index:payments(4.5M) Index:reviews(0) Index:shipments(38k) Index:warehouses(38k) Seq:orders(1000k) Seq:returns(150k) Seq:shipments(800k) Subquery:(150k) |
| kitchen_sink/all-of-it | p10 | OVER | 1193 | 1140 to 1228 | 20.3M | 2 | IdxOnly:returns(0) Index:customers(76k) Index:order_items(9.0M) Index:order_tags(4.5M) Index:orders(76k) Index:payments(4.5M) Index:reviews(0) Index:shipments(34k) Index:warehouses(34k) Seq:orders(1000k) Seq:returns(150k) Seq:shipments(800k) Subquery:(150k) |
| kitchen_sink/all-of-it | count | ok | 366 | 362 to 369 | 5.5M | 1 | Index:customers(3.7k) Index:orders(21k) Index:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) |
| kitchen_sink/all-of-it | facets | OVER | 1471 | 1412 to 1746 | 22.0M | 12 | Index:customers(10k) Index:orders(28k) Index:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) |
| kitchen_sink/grain-sort | p1 | OVER | 1147 | 1136 to 1193 | 20.5M | 2 | IdxOnly:returns(150k) Index:customers(76k) Index:order_items(9.0M) Index:order_tags(4.5M) Index:orders(76k) Index:payments(4.5M) Index:reviews(0) Index:shipments(38k) Index:warehouses(38k) Seq:orders(1000k) Seq:returns(150k) Seq:shipments(800k) Subquery:(150k) |
| kitchen_sink/grain-sort | p10 | OVER | 1193 | 1167 to 1206 | 20.3M | 2 | IdxOnly:returns(0) Index:customers(67k) Index:order_items(9.0M) Index:order_tags(4.5M) Index:orders(67k) Index:payments(4.5M) Index:reviews(0) Index:shipments(34k) Index:warehouses(34k) Seq:orders(1.0M) Seq:returns(150k) Seq:shipments(800k) Subquery:(150k) |
| kitchen_sink/grain-sort | count | ok | 353 | 346 to 364 | 5.5M | 1 | Index:customers(3.7k) Index:orders(21k) Index:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) |
| kitchen_sink/grain-sort | facets | OVER | 2098 | 1415 to 2386 | 22.0M | 12 | Index:customers(10k) Index:orders(28k) Index:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) |
| multigrain/page | p1 | ok | 0.53 | 0.37 to 1.36 | 104 | 2 | Index:orders(26) Index:refunds(26) Subquery:(52) |
| multigrain/page | p10 | ok | 0.78 | 0.61 to 1.08 | 329 | 2 | Index:orders(251) Index:refunds(26) Subquery:(52) |
| multigrain/page | count | ok | 55.5 | 53.2 to 59.2 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |
| multigrain/filtered | p1 | ok | 0.95 | 0.69 to 1.39 | 481 | 2 | Index:orders(221) Index:refunds(208) Subquery:(52) |
| multigrain/filtered | p10 | ok | 1.11 | 0.92 to 1.78 | 651 | 2 | Index:orders(452) Index:refunds(147) Subquery:(52) |
| multigrain/filtered | count | ok | 38.5 | 33.1 to 43.4 | 270k | 0 | Bitmap Index:(135k) Bitmap:orders(90k) Bitmap:refunds(45k) |
| multigrain/sort-status | p1 | ok | 0.42 | 0.33 to 0.73 | 104 | 2 | IdxOnly:orders(26) IdxOnly:refunds(26) Subquery:(52) |
| multigrain/sort-status | p10 | ok | 0.46 | 0.42 to 0.62 | 329 | 2 | IdxOnly:orders(251) IdxOnly:refunds(26) Subquery:(52) |
| multigrain/sort-status | count | ok | 50.6 | 48.8 to 52.1 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |
| multigrain/one-member | p1 | ok | 0.31 | 0.28 to 0.72 | 52 | 1 | Index:refunds(26) Subquery:(26) |
| multigrain/one-member | p10 | ok | 0.55 | 0.45 to 1.02 | 62 | 1 | Index:refunds(36) Subquery:(26) |
| multigrain/one-member | count | ok | 18.1 | 17.2 to 19.0 | 500k | 0 | Seq:refunds(500k) |
| multigrain/type-facet | p1 | ok | 0.53 | 0.35 to 0.95 | 104 | 2 | IdxOnly:orders(26) IdxOnly:refunds(26) Subquery:(52) |
| multigrain/type-facet | p10 | ok | 0.67 | 0.5 to 0.77 | 329 | 2 | IdxOnly:orders(251) IdxOnly:refunds(26) Subquery:(52) |
| multigrain/type-facet | count | ok | 53.2 | 51.0 to 55.5 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |
| multigrain/type-facet | facets | ok | 55.8 | 54.9 to 57.7 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |

88 measures, 14 over budget or timed out.
