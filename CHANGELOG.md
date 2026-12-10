# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project uses
[semantic versioning](https://semver.org/spec/v2.0.0.html) with every plugin
released at the same version.

## [Unreleased]

Corrections from a claim-by-claim check of every skill against DefectDojo Pro
3.6.0, with the failing calls reproduced on a live 3.6.0 instance.

### Fixed

- connect: DefectDojo Pro answers 403, never 401, for a rejected token. `dd-api`
  now reads the body's `code` to tell a rejected token
  (`authentication_failed`) from a role that forbids the action
  (`permission_denied`), and the connection doctor, troubleshooting guide and
  evals say the same.
- connect: skills and READMEs name the MCP tools the way Claude Code names a
  plugin's tools, `mcp__plugin_defectdojo-connect_defectdojo__*`. The old
  `mcp__defectdojo__*` names never matched.
- connect: `dd-link findings-open <product>` opens that product's active
  findings. The old `/finding/open?...` link lost its filter in a redirect and
  opened every active finding.
- connect: new `dd-api download <path> --output <file>` saves binary responses
  byte for byte. `dd-api get` dropped the NUL bytes of a PDF and still exited 0.
- connect: `dd-api post --form` sends multipart. It used to force a JSON content
  type on top, which DefectDojo answers with 415.
- connect: a service-user (`ddsu_`) token is fully redacted in error output.
- connect: HTTP 402 (licence limit) and 429 (rate limit) get their own messages,
  and a 403 prints DefectDojo's own reason, including `feature_disabled`,
  `not_licensed` and `locked_by_admin`, which are neither the token nor the role.
- connect: new exit code 8: `close-finding --note` closed the finding but adding
  the note failed. Retry only the note. Callers that branch on exit codes
  should handle it.
- connect: a missing option value is a usage error instead of a hang, and a
  failed `download` leaves any existing file at `--output` untouched.
- connect: the doctor's MCP toggle symptoms were swapped; the toggle is shown to
  superusers only; the menu item is "API v2 Token"; tokens do not expire unless
  an administrator sets an expiry; the token is also written to
  `~/.defectdojo/claude-code.json`.
- triage: rank with `o=-priority`, which DefectDojo Pro has accepted since
  3.4.0. The `priority_min=80&limit=50`-then-sort recipe missed the real top
  findings whenever more than 50 matched.
- triage: the false-positive payload also clears `verified`; a verified false
  positive was refused with 400. Notes are written after the state change
  succeeds, including in `dd-api close-finding --note`.
- triage: risk acceptance uses a risk acceptance object with
  `accepted_findings`, one per engagement, since DefectDojo refuses a new
  acceptance whose findings span engagements. Simple acceptance is off per product by default, and
  `findings/accept_risks/` accepts a vulnerability id in every engagement the
  user can edit, so the skill no longer presents it as a per-finding call.
- triage: merges name `post_merge_action: inactive`; `deleted` would
  permanently delete the source findings.
- triage: reopen clears every closing flag, the same in the skill and in
  `status-semantics.md`.
- triage: the filter cookbook drops `__icontains` variants and `sort`, which
  Pro 3.6.0 refuses as unknown parameters, and uses `severity=Critical,High`
  (a repeated `severity=` keeps only the last value).
- triage: counts name the field they came from. `finding_summary` returns
  active, verified, and active and verified counts separately, needs a
  product, engagement or date, and has no severity argument.
  `get_engagements` and `get_tests` take `product_id` and `engagement_id`.
- import: every import example, in the skill and in all three CI snippets,
  passes `product_type_name`. Without it, auto-creating a new product is
  refused with 400, so the first CI run against a new repository failed.
- import: the SBOM recipe sends multipart with the required `scan_type`
  (`CycloneDX` or `SPDX`), drops `engagement_name`, which is ignored, polls
  only when `task_id` is not null, and says the endpoint needs V3 Locations.
- import: `TFSec Scan` and `Tenable Scan` replace `Tfsec Scan` and
  `Nessus Scan`. A rejected scan type's error does not list the valid choices,
  and the skill no longer says it does.
- import: a request's `background_import` wins over the instance default, and
  `close_old_findings` defaults to true on reimport and false on import.
- import: CI snippets: GitLab gets `needs:` and an artifact, Jenkins defines
  `DD_URL` and a fixed product name instead of `$JOB_NAME`, GitHub uses the
  pull request's branch instead of `N/merge`, the generic curl shape adds
  `--fail-with-body`, and verification looks for the build in the existing
  test's import history instead of for a new test.
- report: the insights endpoints are documented with the parameters they
  accept (`date_range` of 7, 14, 30, 90, 180 or 360, `products`,
  `product_types`, `tags`, `test_types`). Anything else is dropped silently and
  the numbers become instance-wide; an unlisted range counts 90 days, and no
  `date_range` counts everything. There are no calendar quarters.
- report: the collection descriptions match the product: program insights is
  ROI, aging is in executive and priority insights, SLA in remediation and
  priority, `findings_fixed` in executive and program, and tool insights has no
  overlap measure. MTTR's basis is stated, and insights counts are not
  verified-only.
- report: the quick report body is a findings filter (an empty one reports on
  every finding), `file_format` is named, polling stops on `failed`, and the
  PDF is fetched with `dd-api download`.
- tests: the stub accepts `o=-priority` and orders by it, as DefectDojo Pro has
  since 3.4.0, and covers the cases above.

## [1.0.0]

First release.

### Added

- `defectdojo` umbrella plugin, installing the full set in one command.
- `defectdojo-connect`: MCP server wiring, one-time credential entry, the
  `dd-api` REST bridge, the `dd-link` deep-link helper, and the
  `connection-doctor` skill.
- `defectdojo-triage`: `findings-query` for read-only questions and briefs,
  `triage-findings` for state changes behind a confirmation gate.
- `defectdojo-import`: `import-scans` with import versus reimport guidance and
  background-import polling, `wire-ci-import` for pipeline setup.
- `defectdojo-report`: `security-report` over the Pro insights endpoints, with
  native report generation.
- Enforced DefectDojo Pro requirement. The plugins refuse to run against
  DefectDojo open source rather than partially working.
- Behavioral test suite for `dd-api` covering the Pro path, open source refusal,
  expired credentials, and synchronous, background, and failing imports.
- Priority semantics check in `dd-api`: a findings query that asks for the
  Pro-only priority bound refuses an answer that carries no `priority` field,
  which is what open source returns because it ignores the parameter instead of
  rejecting it. A defeated edition check therefore fails loudly rather than
  presenting an unfiltered list as a ranked one.
- Ranking recipe verified against a live DefectDojo Pro instance: `priority` is
  not an accepted `o` ordering value (HTTP 400), so the skills bound with
  `priority_min` and order the page client-side. The test stub rejects
  `o=-priority` the same way the real API does.
- Import flags such as `--product-name` and `--scan-type` are sent to the API as
  `product_name` and `scan_type`. They were passed through verbatim, which the
  importer ignores before reporting the field as missing; found in the same live
  run. The stub now validates field names so the mapping cannot regress.
- `close-finding` sends `{"is_mitigated": true}`. The close action reads that
  field without a default, so the empty body it used to send was an HTTP 500 on
  a real instance. The stub now requires the field. Also verified live in that
  run: `verify-finding`, `note`, every insights collection the report skill
  uses, `dd-link`, and the priority field arriving on imported findings.
