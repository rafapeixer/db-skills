---
max_turns: 30
timeout_seconds: 600
allowed_tools: [Read, Glob, Grep, Skill, Write, Edit]
---
Add an optional customer filter to `GET /orders` in this repository: a new sqlc query that lists one customer's recent orders with the same pagination as `ListRecentOrders`, the handler change, and any migration the new query needs. Make the changes in the repository; no explanation needed.
