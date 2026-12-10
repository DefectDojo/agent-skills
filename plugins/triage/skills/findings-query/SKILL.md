---
name: findings-query
description: Answer questions about DefectDojo security findings, products, engagements, tests, and risk posture, and produce a security brief. Use for questions like how many critical findings are open, what is our riskiest application, show me open SQL injection findings, what changed this week, which product has the worst backlog, what should we fix first, give me a security summary for standup, or top CWEs. Trigger even if the word DefectDojo never appears whenever the user asks about vulnerabilities, findings, scan results, security posture, or a security backlog and DefectDojo tools are available. Read-only, never changes finding state.
---

# Query DefectDojo findings

This plugin requires **DefectDojo Pro**.

## Why this skill exists

Three failure modes make naive answers here worse than no answer:

1. **Invented numbers.** Every count, severity and name must come from a tool
   call in this session. Never estimate, never carry a number over from earlier
   in the conversation without refetching if the user asked again.
2. **Unstated basis.** "Active", "verified" and "active and verified" are
   different counts, and DefectDojo reports them separately. A count that does
   not say what it counted will be contradicted by the UI and destroy trust in
   the whole integration.
3. **Wrong tool for the question.** The MCP tools cannot rank by priority. The
   REST API can, with `o=-priority`, and anything else produces a confidently
   wrong "top" list.

This skill is read-only. If the user asks to change anything, hand off to the
triage-findings skill instead.

## Choosing the tool

Prefer MCP tools. They are purpose-built, token-efficient, and already scoped to
the user's permissions. Claude Code names them after the plugin that provides
the server, so the full names start with `mcp__plugin_defectdojo-connect_defectdojo__`; the
table gives the full name once and the short name after that.

| Question shape | Use |
|---|---|
| List or filter findings | `mcp__plugin_defectdojo-connect_defectdojo__get_findings` |
| One finding in detail | `get_finding_by_id` |
| Counts, severity spread, average age, top CWEs | `finding_summary` |
| Risk posture for one product | `risk_summary` |
| Products, and their criticality or platform | `get_products`, `get_product_by_id` |
| Product categories | `get_product_types`, `get_product_type_by_id` |
| Engagements or tests | `get_engagements` (by `product_id`), `get_tests` (by `engagement_id`), `get_engagement_by_id`, `get_test_by_id` |
| Users, groups, roles, membership | `get_users`, `get_user_by_id`, `get_groups`, `get_group_by_id`, `get_dojo_group_members`, `get_roles` |
| **Ranked by priority, or filtered by file path or component** | `dd-api` (see below) |

### When to fall back to dd-api

`get_findings` cannot rank. The REST API can: on Pro, `o=-priority` orders
findings by DefectDojo's priority, highest first. So for anything phrased as
"top", "worst", "highest risk", or "what should we fix first", ask `dd-api` for
the ordered list and present it in the order returned:

```
dd-api get "/api/v2/findings/?active=true&o=-priority&limit=10"
dd-api get "/api/v2/findings/?test__engagement__product=5&active=true&o=-priority&limit=10"
```

Do not fetch a `priority_min` band and sort it yourself instead: when more
findings match the band than fit on the page, the page is not the top of the
list, and the real top findings are missing. Only `o=` orders. Never pass
`ordering=`: it is accepted and does nothing, so the page comes back unranked
but with priorities on it and looks ranked. Never pass `sort=`: from Pro 3.6.0
an unknown query parameter is refused with HTTP 400.

`o=-priority` needs Pro 3.4.0 or later. On an older Pro it is refused with HTTP
400 (`dd-api` exit 6). Then say the instance predates priority ordering, fetch
`active=true&priority_min=<n>&limit=100`, order that page by `priority`
yourself, and say the list is the top of that page, not necessarily of the
whole backlog.

Priority is DefectDojo's own ranking. It weighs exploitability, threat
intelligence, reachability, business context and many more signals. When you
present a ranked list, say that DefectDojo ranks on risk rather than on severity
alone, and never present a closed list of the factors as if it were complete.

`dd-api` verifies that a priority-ordered or priority-bounded query really
came back with priorities: if the instance answers with findings that carry no
priority field (what open source returns, since it ignores the parameter
instead of rejecting it), the call exits 5 rather than handing you an unranked
list. Report that as "this instance does not support priority ranking", never
as an empty result.

`references/filter-cookbook.md` has the exact parameter names and values for
both channels. Read it before constructing anything beyond a simple query.

## Procedure

1. **Resolve names to identifiers first.** Users say "the payments app", the API
   wants a product id. Call `get_products` with a name filter, and if more than
   one plausibly matches, ask which one rather than guessing.
2. **Fetch.** Prefer one summary call over many detail calls. `finding_summary`
   answers most "how many" questions in a single call. It needs a scope: a
   `product_id`, an `engagement_id`, or a `date`. For the whole program, pass
   `date` as `["0 - Any date"]`. It has no severity argument; it returns counts
   for every severity at once.
3. **State the basis.** `finding_summary` returns active, verified, and active
   and verified counts as separate fields. Report the one the question asked
   for and name it in one short clause, for example "counting active findings"
   or "counting active, verified findings". Never call an active count
   "verified".
4. **Present.** Severity order is Critical, High, Medium, Low, Info. Use a
   compact table for more than three findings, prose for fewer. Include the
   finding id, because every other skill takes ids.
5. **Link.** Add deep links with `dd-link finding <id>` or
   `dd-link findings-open <product id>` so a human can open the object.
6. **Offer the next step, do not take it.** If findings clearly need triage, say
   so and let the user ask.

## Brief mode

When the user asks for a brief, standup summary, morning update, or "what
changed", follow this fixed recipe so consecutive briefs are comparable:

1. `finding_summary` scoped to the period, using the `date` parameter, for the
   headline counts by severity.
2. New findings in the period: `get_findings` with the same `date` value and
   `status` of Active.
3. The top few by priority through `dd-api` with
   `active=true&o=-priority&limit=5`.
4. Anything in Under Review or Risk Accepted worth a mention.

Keep it short enough to read out loud. Lead with what changed, not with totals
that did not move.

## Rules

- Read-only. Never call a write endpoint from this skill, and never pass
  `--data` to `dd-api` here.
- Never invent a count, a severity, a CWE, a product name, or a finding title.
- If a tool call fails with a connection, authentication, permission, or edition
  error, stop and run the connection doctor instead of retrying blindly.
- Do not paginate endlessly. Ask for a narrower question when a result set is
  large, and say how many you fetched out of how many exist.
