---
name: security-report
description: Build a security report from DefectDojo Pro data for an executive, board, engineering leadership, or audit audience. Use when the user asks for a security report, board deck material, quarterly or monthly security summary, exec summary of vulnerability posture, remediation or MTTR trends, program health, scanner coverage, or a PDF for the CISO. Trigger even if the word DefectDojo never appears, on phrasings like "I need numbers for the board", "summarize where our security program stands", "what do I tell leadership about our backlog", or "put together the quarterly vuln report".
---

# Build a DefectDojo security report

This plugin requires **DefectDojo Pro**.

## Why this skill exists

Reports built from a vulnerability database go wrong in ways that are hard to
catch afterwards:

1. **Numbers that cannot be traced.** Every figure in a report someone shows a
   board must come from an API response in this session. A plausible number is
   the worst possible output here.
2. **Invented trends.** "Down 30 percent from last quarter" requires last
   quarter's figure from the API. If you did not fetch it, there is no trend and
   you must not describe one.
3. **The wrong altitude.** A board does not want CWE distributions and an
   engineering lead does not want a single risk score. Same data, different cut.

## Procedure

### Step 1: Establish the audience and period

Ask if it is not clear. The answer changes everything downstream.

| Audience | Leads with | Avoids |
|---|---|---|
| Board or executive | Risk posture, trend, exposure in business terms, what is being done | Tool names, CWEs, individual findings |
| Engineering leadership | Backlog by team and product, remediation throughput, aging, what is blocked | Board framing, dollar estimates |
| Audit or compliance | Coverage, SLA adherence, evidence of process, exceptions and their approvals | Anything without a defensible basis |

Also establish the period and the scope, which is the whole program or specific
products.

The insights endpoints count rolling windows back from today: the past 7, 14,
30, 90, 180 or 360 days. They have no calendar quarters or months. When the
user asks for "Q3" or "last quarter", say that the numbers cover a rolling
window, name it ("the past 90 days, to today"), and do not label it as a
quarter.

### Step 2: Pull the data

Pro insights endpoints are the backbone. Read
`references/insights-endpoints.md` for what each collection covers and the
actions it has before using it.

```
dd-api get "/api/v2/executive_insights/summary/?date_range=90"
dd-api get "/api/v2/remediation_insights/average_time_to_remediation/?date_range=90&products=5&products=7"
```

The insights endpoints filter with these parameters (the reference lists a
few more, for rollups, test categories and chart buckets):

| Parameter | Values |
|---|---|
| `date_range` | `7`, `14`, `30`, `90`, `180` or `360` (days back from today) |
| `products` | product ids; repeat the key for several |
| `product_types` | product type ids; ignored when `products` is given |
| `tags` | finding tags |
| `test_types` | test type ids |

They do not refuse anything else: an unknown key such as `product`,
`start_date` or `end_date` is dropped without an error, and the numbers come
back for the whole instance. An unlisted `date_range` such as `45` counts the
past 90 days. Leaving `date_range` out counts every finding up to today, not
the past 90 days. So pass `date_range` every time, scope only with the keys
above, and state the window and scope next to the numbers.

Fill in per-product color with `mcp__plugin_defectdojo-connect_defectdojo__risk_summary` and
`mcp__plugin_defectdojo-connect_defectdojo__finding_summary`.

If an endpoint returns nothing useful for the requested period, say that in the
report rather than leaving a silent gap or substituting a different metric.

### Step 3: Compose

Structure for an executive or board cut:

1. **Where we stand.** Current posture in two or three sentences.
2. **What changed.** Movement over the period, only if you fetched both ends.
3. **What is driving risk.** The concentrations that matter, by product or theme.
4. **What we are doing.** Remediation throughput and what it implies.
5. **What we need.** Decisions or resources, only if the user has said.

Rules for the numbers: use API values verbatim, state the basis of any count
that could be read two ways, and give the period explicitly on every trend.

The insights endpoints count every finding, verified or not, whatever the
instance's verified-status setting is. Do not describe their counts as
verified.

Mean time to remediate is measured from a finding's date to its mitigation
date, over findings discovered inside the window; a finding mitigated on or
before its own date is left out. Say so when you report it: a window that
includes many quickly superseded findings, such as version bumps a scanner
reports and then closes, makes it look shorter.

When you describe prioritization, DefectDojo ranks on risk, weighing
exploitability, threat intelligence, reachability, business context and many
more signals. Do not present a closed list of factors as if it were exhaustive,
and do not equate severity with risk.

### Step 4: Deliver

Default to markdown in the conversation. Offer an HTML artifact when the user
wants something to circulate.

For a formal artifact generated by DefectDojo itself, a quick report renders
a findings table. Its body is a findings filter (the same names as the findings
API) plus `name` and `file_format`:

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

An empty body, or one whose keys are not findings filters, reports on **every
finding the user can see**. Check the filter before sending it, and tell the
user what it covers. `file_format` defaults to HTML.

Generation is asynchronous. Poll the detail endpoint while `status` is
`pending` or `processing`. Stop at `completed` and download, or at `failed` and
report the failure; never keep polling a failed report. Download with
`dd-api download`, never `dd-api get`: a PDF passed through `get` loses bytes
and will not open. This is the better option when the output has to look like
it came from the security tool of record.

## Rules

- Never invent, round for effect, or extrapolate a number.
- Never describe a trend without having fetched both points.
- Never name a customer or a person in a report unless the user put them there.
- Say what the report does not cover. A stated gap is credible, a silent one is
  not.
- If the data contradicts the framing the user asked for, say so plainly rather
  than writing the report they asked for around numbers that do not support it.
