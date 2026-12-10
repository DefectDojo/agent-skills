# Filter cookbook

Exact parameter names and values for both read channels. Values are
case-sensitive and must match precisely.

## MCP tools

### get_findings

| Parameter | Type | Values |
|---|---|---|
| `limit` | number | minimum 1, default 100 |
| `offset` | number | minimum 0 |
| `severity` | array of strings | `Critical`, `High`, `Medium`, `Low`, `Info` |
| `status` | array of strings | `Any`, `Active`, `Open`, `Verified`, `Out of Scope`, `False Positive`, `Inactive`, `Risk Accepted`, `Closed`, `Under Review` |
| `date` | array of strings | `0 - Any date`, `1 - Today`, `2 - Past 7 days`, `3 - Past 30 days`, `4 - Past 90 days`, `5 - Current month`, `6 - Current year`, `7 - Past year` |
| `product_id` | number | |
| `engagement_id` | number | |
| `test_id` | number | |

The `date` values include their numeric prefix. `"2 - Past 7 days"` is the whole
string, not `2` and not `"Past 7 days"`.

There is no sort parameter. For ranked output use the REST API.

Full tool names carry the plugin prefix:
`mcp__plugin_defectdojo-connect_defectdojo__get_findings`, and so on.

### get_products

| Parameter | Type | Values |
|---|---|---|
| `limit`, `offset` | number | |
| `name` | string | |
| `business_criticality` | array | `Very High`, `High`, `Medium`, `Low`, `Very Low` |
| `platform` | array | `API`, `Desktop`, `Internet of Things`, `Mobile`, `Web` |
| `lifecycle` | array | `Construction`, `Production`, `Retirement` |
| `external_audience` | string | `"true"` or `"false"`, as strings |
| `internet_accessible` | string | `"true"` or `"false"`, as strings |

The two booleans are strings by design. Passing real booleans fails.

### Summaries

- `finding_summary`: `engagement_id`, `product_id`, `date` (same values as
  above), `tags`. It needs at least one of them: called with none, it is
  refused. For counts across the whole program, pass `date: ["0 - Any date"]`.
  It has no `severity` argument. Returns counts by severity, with active,
  verified, and active and verified findings as separate fields, plus average
  priority and risk score, average age, and top CWEs.
- `risk_summary`: `product_id`. Returns posture for one product.

### Everything else

`get_finding_by_id` takes `finding_id`. `get_product_by_id`,
`get_product_type_by_id`, `get_engagement_by_id` and `get_test_by_id` take the
matching `*_id`. `get_user_by_id` takes `user_id`. `get_group_by_id` takes
`group_id`. `get_dojo_group_members` takes `group_id` and optionally `user_id`.
`get_engagements` takes `product_id` and `get_tests` takes `engagement_id`, to
list the children of one parent. `get_groups` takes `name`. `get_product_types`
and `get_roles` take only `limit` and `offset`. `get_users` also takes
`username`, `email`, `is_active` and `is_superuser`, the last two as the strings
`"true"` or `"false"`. Every list tool takes `limit` and `offset`.

## REST through dd-api

Use this channel when you need ranking by priority, priority bounds, ordering
by another field, or a filter the MCP tools do not expose.

From Pro 3.6.0 the findings endpoint refuses a query parameter it does not know
with HTTP 400 "Unknown query parameter". On earlier versions it ignored it and
returned every finding the user can see. Use only the names below.

### Ranking

```
dd-api get "/api/v2/findings/?active=true&o=-priority&limit=10"
```

`priority` is DefectDojo's computed risk ranking, a number where higher means
fix sooner. `o=-priority` orders by it, highest first (Pro 3.4.0 and later).
`priority_min` and `priority_max` bound it. All three are Pro-only.

`o` is also the ordering parameter for other fields (`-` prefix for
descending), for example `o=-created` or `o=numerical_severity`. `sort=` is not
a parameter and is refused with HTTP 400. Never use `ordering=`: it is
accepted and does nothing, so `ordering=-priority` returns an unranked page
that still carries priorities and looks ranked. Only `o=` orders.

### Common filters

| Parameter | Notes |
|---|---|
| `active`, `verified`, `false_p`, `duplicate`, `is_mitigated`, `out_of_scope`, `under_review`, `risk_accepted` | booleans as `true` or `false` |
| `severity` | one value, or several separated by commas: `severity=Critical,High`. Repeating the parameter keeps only the last value |
| `title`, `component_name`, `file_path`, `description` | already case-insensitive substring matches. There are no `__icontains` variants, and from 3.6.0 asking for one is a 400 |
| `test__engagement__product` | product id, the usual way to scope to one product |
| `test__engagement` | engagement id |
| `tags` | tag name |
| `vulnerability_id` | CVE or equivalent |
| `limit`, `offset` | pagination |

### Worked examples

Top ten by risk across the program:

```
dd-api get "/api/v2/findings/?active=true&o=-priority&limit=10"
```

Critical and high together:

```
dd-api get "/api/v2/findings/?severity=Critical,High&active=true&o=-priority"
```

Everything critical and unverified in one product:

```
dd-api get "/api/v2/findings/?test__engagement__product=5&severity=Critical&verified=false&active=true"
```

Findings that mention a component:

```
dd-api get "/api/v2/findings/?component_name=lodash&active=true"
```

High priority only, newest first (a supported ordering combined with the
Pro-only bound):

```
dd-api get "/api/v2/findings/?priority_min=80&active=true&o=-created"
```

## Counting basis

`finding_summary` does not filter on verified status. It returns active,
verified, and active and verified counts as separate fields, whatever the
instance's verified-status setting is. A REST count with `active=true` matches
its active count; add `verified=true` to match its active and verified count.

Always state the basis in the answer, and make it the field you reported. One
clause is enough: "counting active findings" or "counting active, verified
findings".
