# Subagents

Each agent file pins its model in the `model:` frontmatter. That field is the source of truth; this table only summarises it.

| Agent | Model | Access | When the lead should delegate |
| --- | --- | --- | --- |
| `researcher` | Haiku | Read-only | Lookups and call-path questions that would otherwise take the lead more than two or three file reads. |
| `reviewer` | Sonnet | Read-only | After a code change, before commit. |

The lead (main session) runs on Opus. Each agent's `description` is what the lead reads when it decides to delegate, so the "Use proactively" wording is what makes delegation automatic. Agents load at session start: a new or changed file needs a new session.

Rules for adding a role:
- Pin one model in the frontmatter, and make the agent read-only unless it's an implementer.
- Say in the description when to use it and when not to.
- Keep the lead's `CLAUDE.md` out of it; put role detail here or in the agent file.
