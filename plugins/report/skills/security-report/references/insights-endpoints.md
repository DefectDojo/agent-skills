# Insights endpoints

DefectDojo Pro exposes several insight collections that back the reporting
views. They are read-only and each is a set of GET actions.

Discover the exact actions and their parameters on the instance you are talking
to rather than assuming, because they vary by version:

```
dd-api get "/api/v2/oa3/schema/?format=json" | grep -o '"/api/v2/[a-z_]*insights[^"]*"' | sort -u
```

That is authoritative for the instance. The notes below describe what each
collection is for, as of Pro 3.6.0.

## Parameters

Every action takes the same filter, read from the query string:

| Parameter | Values |
|---|---|
| `date_range` | `7`, `14`, `30`, `90`, `180` or `360`: findings dated within that many days before today |
| `products` | product ids; repeat the key for several. An id the user cannot view is a 400 |
| `product_types` | product type ids; ignored when `products` is given |
| `tags` | finding tags; a finding matches if it has any of them |
| `test_types` | test type ids |
| `include_child_products` | `true` to also count the rollup children of the ids in `products`; no effect without `products` |
| `test_categories` | test categories |
| `granularity` | on the `*_over_time` actions: `auto`, `day`, `week` or `month`, while the instance's SLA trends dashboard flag is on. `day` needs a `date_range` of 90 or less |

These are the 3.6.0 parameters; the instance's schema (above) is authoritative
for its version. Nothing else is refused: an unknown key (for example
`product`, `start_date`, `end_date`, `quarter`) is dropped silently and the
result covers the whole instance. An unlisted `date_range` value counts the
past 90 days. Omitting `date_range` counts every finding up to today, which is
not the same as 90 days. There are no calendar periods: a "quarter" is at best
the rolling past 90 days.

The counts include unverified findings. The instance's verified-status setting
does not apply to them.

## The collections

| Collection | Answers | Actions include |
|---|---|---|
| `executive_insights` | Top-level posture for leadership, including aging | `summary`, `status_over_time`, `severity_over_time`, `findings_fixed`, `average_time_to_remediation`, `active_age_by_severity`, `active_age_by_risk`, `mitigated_over_time` |
| `priority_insights` | Where risk concentrates by priority, with aging and SLA by risk category | `summary`, `average_risk_over_time`, `products_by_risk_category`, `priority_distribution`, `active_age_by_risk_category`, `mitigated_within_sla_by_risk`, `mitigated_outside_of_sla_by_risk` |
| `program_insights` | Return on the program: noise reduction, efficiency and cost savings | `findings_fixed`, `products_tested`, `tests_performed`, `efficiency_increase`, `noise_reduction_by_category`, `cumulative_cost_savings` |
| `remediation_insights` | Fix throughput, time to remediate, and SLA | `summary`, `open_over_time`, `average_time_to_remediation`, `past_sla_by_product`, `past_sla_by_product_type`, `risk_accepted_over_time` |
| `tool_insights` | Which scanners report what | `tools_in_use_count`, `false_positive_by_tool`, `top_ten_tools_by_severity`, `severity_by_tool_over_time` |

Aging is in executive and priority insights. SLA is in remediation and priority
insights. `findings_fixed` is in executive and program insights, not in
remediation. `tool_insights` has no measure of overlap between scanners; do not
claim one.

Each action is a GET under its collection, for example
`/api/v2/remediation_insights/average_time_to_remediation/?date_range=90`.

## Mean time to remediate

Measured from each finding's date to its mitigation date, over findings
discovered inside the window. A finding mitigated on or before its own date is
dropped. Findings that are reported and superseded quickly, such as dependency
version bumps, pull the average down. State the basis whenever you report it.

## Choosing by audience

| Audience | Primary | Supporting |
|---|---|---|
| Board or executive | `executive_insights` | `remediation_insights` for throughput and SLA |
| Engineering leadership | `remediation_insights` | `priority_insights`, per-product `risk_summary` |
| Audit or compliance | `remediation_insights` and `priority_insights` for SLA | `tool_insights` for which scanners are in use |
| Program value | `program_insights` | `executive_insights` |

## Per-product color

The MCP tools fill in specifics the insight collections do not:

- `mcp__plugin_defectdojo-connect_defectdojo__risk_summary` with a `product_id`: posture
  for one product.
- `mcp__plugin_defectdojo-connect_defectdojo__finding_summary` with `product_id`,
  `engagement_id` or `date` (it needs at least one): counts by severity, with
  active, verified, and active and verified as separate fields, average age,
  top CWEs.

## Native report generation

When the output has to be an artifact from the security tool of record rather
than a document written in the conversation:

```
dd-api post /api/v2/generated_reports/quick_report/ --data '{
  "name": "Payments API open criticals",
  "file_format": "pdf",
  "test__engagement__product": 5,
  "active": true,
  "severity": "Critical"
}'
dd-api get /api/v2/generated_reports/<id>/
dd-api download /api/v2/generated_reports/<id>/download/ --output report.pdf
```

The body is a findings filter, using the findings API's parameter names, plus
`name` and `file_format` (`pdf` or `html`, default `html`). An empty body, or
one with keys that are not findings filters, renders **every finding the user
can see**.

Generation is asynchronous. The create call returns immediately with a
`status`. Poll the detail endpoint while it is `pending` or `processing`. On
`completed`, download; on `failed`, stop and report the failure. Do not hand
over a download link before `completed`.

Download with `dd-api download`, which writes the bytes straight to a file.
`dd-api get` passes the body through the shell, which drops a PDF's NUL bytes
and leaves a file that will not open.

Related collections for customized output: `report_templates`, `report_blocks`,
`report_themes`.

## Trends

A trend needs two fetched points. The `*_over_time` actions return a series
for the window; read both ends of it. If you have only the current period,
report the current state and say the comparison was not available. Do not derive a
direction from a single number, and do not describe movement you did not
measure.

## Talking about prioritization

DefectDojo ranks on risk, weighing exploitability, threat intelligence,
reachability, business context and many more signals. Name a few and say there
are more rather than presenting a closed list, and never equate severity with
risk in a report: a critical severity finding that is unreachable can matter
less than a high severity one on an internet-facing path.
