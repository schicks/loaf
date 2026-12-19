# loaf benchmark

- orders: 1000000, Postgres 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1), shared_buffers=128MB, work_mem=4MB, effective_cache_size=4GB
- indexes: pk,fk,filter,sort
- tables: orders 1.0M (168 MB), customers 100k (10 MB), order_items 3.0M (257 MB), payments 1.5M (149 MB), shipments 800k (105 MB), reviews 300k (29 MB), returns 50k (5304 kB), order_tags 1.5M (91 MB), warehouses 50 (48 kB), refunds 500k (104 MB)
- 7 timed runs after one warmup per measure; budgets (ms): %{count: 500, facets: 500, p1: 100, p10: 100}

| scenario | measure | verdict | median ms | min to max | rows read | sorts | scans (worst query) |
|---|---|---|---:|---|---:|---:|---|
| grain/key-only | p1 | ok | 0.22 | 0.15 to 0.53 | 26 | 0 | IdxOnly:orders(26) |
| grain/key-only | p10 | ok | 0.12 | 0.11 to 0.14 | 26 | 0 | IdxOnly:orders(26) |
| grain/key-only | count | ok | 15.4 | 14.7 to 21.9 | 1000k | 0 | Seq:orders(1000k) |
| grain/grain-attrs | p1 | ok | 0.18 | 0.13 to 0.39 | 26 | 0 | Index:orders(26) |
| grain/grain-attrs | p10 | ok | 0.16 | 0.14 to 0.25 | 26 | 0 | Index:orders(26) |
| grain/grain-attrs | count | ok | 15.4 | 15.1 to 22.9 | 1000k | 0 | Seq:orders(1000k) |
| filter/status | p1 | ok | 0.17 | 0.14 to 0.39 | 196 | 0 | Index:orders(196) |
| filter/status | p10 | ok | 0.18 | 0.16 to 0.19 | 258 | 0 | Index:orders(258) |
| filter/status | count | ok | 18.4 | 17.9 to 20.4 | 251k | 0 | Bitmap Index:(125k) Bitmap:orders(125k) |
| filter/status | facets | ok | 36.5 | 35.5 to 44.1 | 1000k | 2 | Seq:orders(1000k) |
| filter/tier | p1 | ok | 0.95 | 0.78 to 1.51 | 327 | 0 | IdxOnly:orders(109) Index:customers(109) Index:orders(109) |
| filter/tier | p10 | ok | 1.75 | 1.69 to 1.84 | 2.1k | 0 | IdxOnly:orders(119) Index:customers(976) Index:orders(977) |
| filter/tier | count | ok | 115 | 112 to 121 | 2.1M | 0 | Bitmap Index:(75k) Bitmap:customers(75k) Seq:orders(2.0M) |
| filter/tier | facets | ok | 220 | 215 to 229 | 2.3M | 2 | Seq:customers(300k) Seq:orders(2.0M) |
| filter/carrier | p1 | ok | 0.37 | 0.28 to 0.76 | 167 | 0 | IdxOnly:orders(90) Index:shipments(77) |
| filter/carrier | p10 | ok | 0.33 | 0.3 to 0.38 | 808 | 0 | IdxOnly:orders(76) Index:shipments(732) |
| filter/carrier | count | ok | 87.8 | 83.0 to 94.8 | 1.8M | 0 | Seq:orders(1000k) Seq:shipments(800k) |
| filter/carrier | facets | ok | 141 | 138 to 149 | 1.8M | 2 | Seq:orders(1000k) Seq:shipments(800k) |
| filter/region | p1 | ok | 0.44 | 0.38 to 0.78 | 167 | 0 | IdxOnly:orders(72) Index:shipments(62) Index:warehouses(33) |
| filter/region | p10 | ok | 0.47 | 0.44 to 0.5 | 1.1k | 0 | IdxOnly:orders(85) Index:shipments(951) Index:warehouses(38) |
| filter/region | count | ok | 88.4 | 84.6 to 96.5 | 1.8M | 0 | Seq:orders(1000k) Seq:shipments(800k) Seq:warehouses(150) |
| filter/region | facets | ok | 161 | 157 to 164 | 1.8M | 2 | Seq:orders(1000k) Seq:shipments(800k) Seq:warehouses(150) |
| filter/rating | p1 | ok | 0.4 | 0.31 to 1.08 | 286 | 0 | IdxOnly:orders(213) Index:reviews(73) |
| filter/rating | p10 | ok | 0.31 | 0.28 to 0.42 | 888 | 0 | IdxOnly:orders(182) Index:reviews(706) |
| filter/rating | count | ok | 61.7 | 60.7 to 68.2 | 1.3M | 0 | Seq:orders(1000k) Seq:reviews(300k) |
| filter/placed | p1 | ok | 0.13 | 0.12 to 0.28 | 236 | 0 | Index:orders(236) |
| filter/placed | p10 | ok | 0.18 | 0.16 to 0.27 | 258 | 0 | Index:orders(258) |
| filter/placed | count | ok | 13.4 | 12.9 to 14.7 | 180k | 0 | Bitmap Index:(90k) Bitmap:orders(90k) |
| filter/paid | p1 | ok | 0.3 | 0.24 to 0.66 | 190 | 0 | IdxOnly:orders(76) Index:payments(114) |
| filter/paid | p10 | ok | 0.43 | 0.41 to 0.6 | 1.3k | 0 | IdxOnly:orders(78) Index:payments(1.3k) |
| filter/paid | count | ok | 309 | 294 to 342 | 6.4M | 0 | Index:payments(4.5M) Seq:orders(1000k) Subquery:(860k) |
| filter/has_returns | p1 | ok | 0.37 | 0.29 to 0.69 | 576 | 0 | IdxOnly:orders(550) IdxOnly:returns(26) |
| filter/has_returns | p10 | ok | 0.29 | 0.28 to 0.31 | 1.1k | 0 | IdxOnly:orders(834) IdxOnly:returns(251) |
| filter/has_returns | count | ok | 37.8 | 35.9 to 49.2 | 1.1M | 0 | Seq:orders(1000k) Seq:returns(150k) |
| attributes/1-plain-provider | p1 | ok | 0.27 | 0.23 to 0.47 | 48 | 0 | IdxOnly:orders(26) Index:shipments(22) |
| attributes/1-plain-provider | p10 | ok | 0.27 | 0.25 to 0.33 | 232 | 0 | IdxOnly:orders(26) Index:shipments(206) |
| attributes/1-plain-provider | count | ok | 13.1 | 12.6 to 18.9 | 1000k | 0 | Seq:orders(1000k) |
| attributes/1-aggregate-provider | p1 | ok | 0.28 | 0.24 to 0.66 | 103 | 0 | IdxOnly:orders(26) Index:order_items(77) |
| attributes/1-aggregate-provider | p10 | ok | 0.33 | 0.31 to 0.49 | 809 | 0 | IdxOnly:orders(26) Index:order_items(783) |
| attributes/1-aggregate-provider | count | ok | 12.4 | 12.2 to 18.1 | 1000k | 0 | Seq:orders(1000k) |
| attributes/4-providers | p1 | ok | 1.24 | 1.02 to 1.73 | 186 | 0 | IdxOnly:orders(26) Index:customers(26) Index:order_items(77) Index:orders(26) Index:reviews(9) Index:shipments(22) |
| attributes/4-providers | p10 | ok | 1.57 | 1.44 to 1.78 | 1.6k | 0 | IdxOnly:orders(26) Index:customers(251) Index:order_items(783) Index:orders(251) Index:reviews(85) Index:shipments(206) |
| attributes/4-providers | count | ok | 12.1 | 11.7 to 17.3 | 1000k | 0 | Seq:orders(1000k) |
| attributes/8-providers | p1 | ok | 1.8 | 1.6 to 2.27 | 303 | 0 | IdxOnly:orders(26) Index:customers(26) Index:order_items(77) Index:order_tags(33) Index:orders(26) Index:payments(39) Index:returns(4) Index:reviews(9) Index:shipments(44) Index:warehouses(19) |
| attributes/8-providers | p10 | ok | 2.29 | 2.19 to 2.71 | 2.6k | 0 | IdxOnly:orders(26) Index:customers(251) Index:order_items(783) Index:order_tags(380) Index:orders(251) Index:payments(377) Index:returns(15) Index:reviews(85) Index:shipments(412) Index:warehouses(50) |
| attributes/8-providers | count | ok | 11.6 | 11.3 to 16.6 | 1000k | 0 | Seq:orders(1000k) |
| attributes/all-15 | p1 | ok | 1.91 | 1.74 to 2.34 | 303 | 0 | Index:customers(26) Index:order_items(77) Index:order_tags(33) Index:orders(52) Index:payments(39) Index:returns(4) Index:reviews(9) Index:shipments(44) Index:warehouses(19) |
| attributes/all-15 | p10 | ok | 2.35 | 2.31 to 2.79 | 2.6k | 0 | Index:customers(251) Index:order_items(783) Index:order_tags(380) Index:orders(277) Index:payments(377) Index:returns(15) Index:reviews(85) Index:shipments(412) Index:warehouses(50) |
| attributes/all-15 | count | ok | 11.5 | 11.4 to 17.2 | 1000k | 0 | Seq:orders(1000k) |
| sort/grain-indexed | p1 | ok | 0.15 | 0.11 to 0.37 | 26 | 0 | IdxOnly:orders(26) |
| sort/grain-indexed | p10 | ok | 0.17 | 0.15 to 0.24 | 251 | 0 | IdxOnly:orders(251) |
| sort/grain-indexed | count | ok | 11.4 | 11.3 to 16.6 | 1000k | 0 | Seq:orders(1000k) |
| sort/plain-provider | p1 | OVER | 123 | 117 to 131 | 1.8M | 1 | Seq:orders(1000k) Seq:shipments(800k) |
| sort/plain-provider | p10 | OVER | 127 | 122 to 131 | 1.8M | 1 | Seq:orders(1000k) Seq:shipments(800k) |
| sort/plain-provider | count | ok | 11.6 | 11.3 to 16.6 | 1000k | 0 | Seq:orders(1000k) |
| sort/lookup-provider | p1 | OVER | 198 | 196 to 215 | 2.3M | 1 | Seq:customers(300k) Seq:orders(2.0M) |
| sort/lookup-provider | p10 | OVER | 221 | 217 to 231 | 2.3M | 1 | Seq:customers(300k) Seq:orders(2.0M) |
| sort/lookup-provider | count | ok | 11.8 | 11.7 to 18.2 | 1000k | 0 | Seq:orders(1000k) |
| sort/aggregate-provider | p1 | OVER | 487 | 480 to 492 | 10.0M | 1 | IdxOnly:orders(1000k) Index:order_items(9.0M) |
| sort/aggregate-provider | p10 | OVER | 625 | 613 to 638 | 10.0M | 1 | IdxOnly:orders(1000k) Index:order_items(9.0M) |
| sort/aggregate-provider | count | ok | 21.0 | 20.3 to 21.6 | 1000k | 0 | Seq:orders(1000k) |
| sort/multi-key | p1 | OVER | 756 | 732 to 763 | 11.3M | 1 | IdxOnly:orders(1000k) Index:order_items(9.0M) Seq:customers(300k) Seq:orders(1000k) |
| sort/multi-key | p10 | OVER | 776 | 767 to 782 | 11.3M | 1 | IdxOnly:orders(1000k) Index:order_items(9.0M) Seq:customers(300k) Seq:orders(1000k) |
| sort/multi-key | count | ok | 20.9 | 20.5 to 21.3 | 1000k | 0 | Seq:orders(1000k) |
| kitchen_sink/all-of-it | p1 | OVER | 1106 | 1096 to 1142 | 20.5M | 2 | IdxOnly:returns(150k) Index:customers(76k) Index:order_items(9.0M) Index:order_tags(4.5M) Index:orders(76k) Index:payments(4.5M) Index:reviews(0) Index:shipments(38k) Index:warehouses(38k) Seq:orders(1000k) Seq:returns(150k) Seq:shipments(800k) Subquery:(150k) |
| kitchen_sink/all-of-it | p10 | OVER | 1117 | 1111 to 1142 | 20.3M | 2 | IdxOnly:returns(0) Index:customers(76k) Index:order_items(9.0M) Index:order_tags(4.5M) Index:orders(76k) Index:payments(4.5M) Index:reviews(0) Index:shipments(34k) Index:warehouses(34k) Seq:orders(1000k) Seq:returns(150k) Seq:shipments(800k) Subquery:(150k) |
| kitchen_sink/all-of-it | count | ok | 343 | 336 to 347 | 5.5M | 1 | Index:customers(3.7k) Index:orders(21k) Index:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) |
| kitchen_sink/all-of-it | facets | OVER | 1921 | 1394 to 2327 | 22.0M | 12 | Index:customers(10k) Index:orders(28k) Index:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) |
| kitchen_sink/grain-sort | p1 | OVER | 1133 | 1120 to 1164 | 20.5M | 2 | IdxOnly:returns(150k) Index:customers(76k) Index:order_items(9.0M) Index:order_tags(4.5M) Index:orders(76k) Index:payments(4.5M) Index:reviews(0) Index:shipments(38k) Index:warehouses(38k) Seq:orders(1000k) Seq:returns(150k) Seq:shipments(800k) Subquery:(150k) |
| kitchen_sink/grain-sort | p10 | OVER | 1147 | 1138 to 1169 | 20.3M | 2 | IdxOnly:returns(0) Index:customers(67k) Index:order_items(9.0M) Index:order_tags(4.5M) Index:orders(67k) Index:payments(4.5M) Index:reviews(0) Index:shipments(34k) Index:warehouses(34k) Seq:orders(1.0M) Seq:returns(150k) Seq:shipments(800k) Subquery:(150k) |
| kitchen_sink/grain-sort | count | ok | 351 | 347 to 358 | 5.5M | 1 | Index:customers(3.7k) Index:orders(21k) Index:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) |
| kitchen_sink/grain-sort | facets | OVER | 1716 | 1414 to 2943 | 22.0M | 12 | Index:customers(10k) Index:orders(28k) Index:payments(4.5M) Seq:returns(150k) Seq:shipments(800k) |
| multigrain/page | p1 | ok | 1.27 | 0.91 to 1.84 | 757 | 3 | Index:orders(489) Index:refunds(216) Subquery:(52) |
| multigrain/page | p10 | ok | 1.09 | 1.02 to 1.41 | 757 | 3 | Index:orders(489) Index:refunds(216) Subquery:(52) |
| multigrain/page | count | ok | 50.8 | 49.6 to 51.7 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |
| multigrain/filtered | p1 | ok | 1.64 | 1.39 to 2.23 | 1.6k | 3 | Index:orders(966) Index:refunds(557) Subquery:(52) |
| multigrain/filtered | p10 | ok | 1.84 | 1.55 to 2.27 | 1.7k | 3 | Index:orders(1.1k) Index:refunds(554) Subquery:(52) |
| multigrain/filtered | count | ok | 32.7 | 32.1 to 35.9 | 270k | 0 | Bitmap Index:(135k) Bitmap:orders(90k) Bitmap:refunds(45k) |
| multigrain/sort-status | p1 | ok | 58.3 | 29.5 to 61.6 | 312k | 3 | IdxOnly:orders(125k) IdxOnly:refunds(187k) Subquery:(52) |
| multigrain/sort-status | p10 | ok | 33.2 | 32.5 to 66.3 | 188k | 3 | IdxOnly:orders(125k) IdxOnly:refunds(63k) Subquery:(52) |
| multigrain/sort-status | count | ok | 45.0 | 44.9 to 45.4 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |
| multigrain/one-member | p1 | ok | 0.47 | 0.39 to 0.81 | 242 | 2 | Index:refunds(216) Subquery:(26) |
| multigrain/one-member | p10 | ok | 0.76 | 0.65 to 1.1 | 516 | 2 | Index:refunds(490) Subquery:(26) |
| multigrain/one-member | count | ok | 14.7 | 14.5 to 14.8 | 500k | 0 | Seq:refunds(500k) |
| multigrain/type-facet | p1 | ok | 0.52 | 0.47 to 0.72 | 757 | 3 | IdxOnly:orders(489) IdxOnly:refunds(216) Subquery:(52) |
| multigrain/type-facet | p10 | ok | 0.68 | 0.57 to 0.73 | 757 | 3 | IdxOnly:orders(489) IdxOnly:refunds(216) Subquery:(52) |
| multigrain/type-facet | count | ok | 45.6 | 45.1 to 46.0 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |
| multigrain/type-facet | facets | ok | 45.7 | 45.5 to 47.3 | 1.5M | 0 | Seq:orders(1.0M) Seq:refunds(500k) |

88 measures, 14 over budget or timed out.
