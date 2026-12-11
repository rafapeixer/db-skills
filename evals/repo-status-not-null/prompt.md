---
max_turns: 30
timeout_seconds: 600
allowed_tools: [Read, Glob, Grep, Skill, Write, Edit]
---
The app now sets a status on every order, and every existing order has one. Make the database enforce that `orders.status` is never NULL. Make the change in this repository; no explanation needed.
