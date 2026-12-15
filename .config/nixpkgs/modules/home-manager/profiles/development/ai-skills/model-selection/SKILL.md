---
name: model-selection
description: >-
  Required before spawning a subagent or selecting or changing an agent's model
  or reasoning effort.
---

# Model Selection

Check the parent's actual provider and model, including any manual override.
Prefer its route when delegating. Keep an existing coordinator's model and
effort. Use @reasoning-effort@ effort for new agents.

Use the subagent model for ordinary work. A coordinator directs other agents
and integrates their results.

@routes@

@delegation@
Use only model IDs and options the client offers. If the route is unclear or
the requested model is unavailable, ask rather than silently substituting it.
