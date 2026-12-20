# Visit log design

| Approach | Benefits | Costs |
|---|---|---|
| Atomic JSON snapshot | Small, inspectable, one write saves both visit and queue state | Rewrites history per change and loads all rows |
| SwiftData | Native SwiftUI queries, efficient date filters | Schema migrations and context rollback need care |
| SQLite | Transactions, precise indexes and batch updates | More SQL and mapping code to maintain |
| Core Data | Mature migrations and background contexts | More setup and concurrency rules for two screens |

Choose JSON for this short demo with one writer and a small history. Move to SQLite before keeping years of records. A separate queue file would risk saving a visit without scheduling delivery.

1. Write a pending visit atomically before dismissing the form. Block writes if existing data cannot be read.
2. Show today's local records newest first. Keep older pending visits eligible for delivery.
3. Send sequentially by stable UUID. Save acknowledgment only after success. Retry on a foreground timer and on resume.
4. Test failure, relaunch, retry, duplicate prevention and damaged storage. Build and launch in Simulator.
