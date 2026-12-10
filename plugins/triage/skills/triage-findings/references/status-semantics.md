# Finding status semantics

What each state means, when it is correct, and how to set it. Choosing the wrong
one misleads auditors and confuses DefectDojo's deduplication on the next scan.

## The states

| State | Means | Use when |
|---|---|---|
| Active | Open and counted in the backlog | Default for a real, unresolved finding |
| Verified | A human confirmed it is real | Someone actually reviewed it, not merely that a command succeeded |
| Mitigated (closed) | The underlying issue was fixed | The vulnerability is genuinely resolved |
| False positive | The scanner was wrong | The reported issue does not exist as described |
| Out of scope | Real, but not in scope for this assessment | Test fixtures, vendored code, a deliberately excluded path |
| Risk accepted | Real, understood, accepted by an owner | There is an actual acceptance decision, ideally with an owner and an expiry |
| Under review | Being triaged | Parked pending a decision |
| Duplicate | The same issue as another finding | Another finding is the original |

False positive and out of scope are frequently confused. False positive means
the scanner was wrong. Out of scope means the scanner was right and you do not
care in this context. Auditors read them very differently.

Risk accepted is not a synonym for "we are not fixing it". It is a recorded
decision. If nobody has made that decision, the finding is not risk accepted.

## Setting each state

Two custom actions exist. Everything else is a field update.

```
dd-api close-finding <id> --note "Fixed in 1.4.2, verified against the patched build"
dd-api verify-finding <id>
```

Field updates through PATCH:

```
# False positive (verified must be cleared too, or the PATCH is a 400)
dd-api patch /api/v2/findings/<id>/ --data '{"false_p": true, "active": false, "verified": false}'

# Out of scope
dd-api patch /api/v2/findings/<id>/ --data '{"out_of_scope": true, "active": false}'

# Under review
dd-api patch /api/v2/findings/<id>/ --data '{"under_review": true}'

# Reopen, from any closed state
dd-api patch /api/v2/findings/<id>/ --data '{"active": true, "is_mitigated": false, "false_p": false, "out_of_scope": false, "risk_accepted": false, "duplicate": false}'
```

Set `active` to false alongside `false_p` or `out_of_scope`. Leaving it true
keeps the finding in the open backlog, which is almost never intended and is a
common source of "I marked it and it is still there".

DefectDojo refuses some flag combinations with HTTP 400, which is why the
payloads above set more than one flag:

- a false positive cannot be verified, so marking one clears `verified`;
- a duplicate cannot be active or verified, and a risk accepted finding cannot
  be active, so reopening clears `duplicate` and `risk_accepted` as well as
  `false_p` and `out_of_scope`. Clearing `risk_accepted` also takes the finding
  out of its risk acceptance.

Make the change first and write the note once it has succeeded, so a refused
change leaves no note claiming it happened.

## Notes

```
dd-api note <id> "text"
```

Every state change gets one. Write what a colleague would need six months later:
what was decided, on what evidence, and by whom. Mentioning that the change came
through Claude Code is useful provenance.

## Tags

```
dd-api post /api/v2/findings/<id>/tags/ --data '{"tags": ["reviewed-2026-q3"]}'
dd-api patch /api/v2/findings/<id>/remove_tags/ --data '{"tags": ["needs-triage"]}'
```

Tags are additive on POST. To replace the whole set, patch the finding's `tags`
field directly.

## Risk acceptance

Use a risk acceptance object. It carries an owner, a reason and an expiry,
which is what an audit will expect. One request accepts many findings, **as long
as they are all in the same engagement**:

```
dd-api post /api/v2/risk_acceptance/ --data '{
  "name": "Payments dev-only dependencies",
  "owner": <DefectDojo user id of the risk owner>,
  "accepted_by": "Jane Doe, payments engineering lead",
  "decision_details": "Dev-only dependencies, not shipped to production.",
  "expiration_date": "2027-03-31",
  "accepted_findings": [4712, 4713, 4714]
}'
```

`name`, `owner` and `accepted_findings` are required. Leave `expiration_date`
out to get the instance's default window; send `null` only when the owner has
decided the acceptance never expires. A finding can be in only one acceptance,
so one that is already risk accepted is refused. The accepted findings become
inactive and risk accepted. The product must allow full risk acceptance, which
it does by default.

**One acceptance per engagement.** DefectDojo refuses a new acceptance whose
findings span engagements, with HTTP 403 "You are not permitted to add
findings from multiple engagements". For findings across a product, group them
by engagement first: list the product's engagements with `get_engagements`
(`product_id`), then each engagement's candidates with
`dd-api get "/api/v2/findings/?test__engagement=<engagement id>&..."`. Then
create one acceptance per engagement, with the same name, owner, reason and
expiry. Show the grouping in the change table.

Two 403 refusals here are about the request, not the user's role, even though
`dd-api` reports them as permission denied: "You are not permitted to add
findings from multiple engagements" (split by engagement) and "Full risk
acceptance is not enabled for this product" (a product setting an
administrator can change). `dd-api` prints DefectDojo's message; read it before
telling the user they lack a role.

Related endpoints on an individual acceptance: `expire/`, `reinstate/` and
`download_proof/`.

**Simple acceptance** is a field on the finding:

```
dd-api patch /api/v2/findings/<id>/ --data '{"risk_accepted": true, "active": false}'
```

It is off by default: unless the product enables simple risk acceptance, the
PATCH is refused with HTTP 400 "Simple risk acceptance is disabled for this
product, use the UI to accept this finding." On Pro it can also be refused by
the risk acceptance policy. Use the risk acceptance object instead.

**Do not use `/api/v2/findings/accept_risks/` to accept particular findings.**
It takes a list of `{"vulnerability_id", "justification", "accepted_by"}` and
accepts every open finding with that vulnerability id in **every** engagement
the user can edit. Use it only when the user explicitly asks to accept a CVE
everywhere, and say that scope in the change table.

## Duplicates

DefectDojo tracks duplicate clusters itself. Prefer its own operations over
closing duplicates by hand:

```
dd-api get /api/v2/findings/<id>/duplicate/
dd-api post /api/v2/findings/<id>/duplicate/reset/
```

Merging copies data from source findings onto one destination finding in the
same product. `post_merge_action` is required, and it must be `inactive`:

```
dd-api post /api/v2/findings/merge/ --data '{
  "destination_finding_id": 4711,
  "source_finding_ids": [4712, 4713],
  "post_merge_action": "inactive",
  "add_endpoints": true,
  "append_description": true,
  "append_references": true
}'
```

`deleted` permanently deletes the source findings. This skill never deletes
findings, so never send it, even if asked; say that deletion is outside what
this skill does.

Marking a duplicate as a false positive is wrong. The finding is real, it is
simply already recorded elsewhere.

## One request per finding

Closing, false positive, out of scope, under review and reopen are one request
per finding. Changing fifty findings that way means fifty requests. Tell the
user before starting a large run, and report progress as you go. A risk
acceptance object takes many findings from one engagement in one request, and
a merge takes many findings from one product.

## What survives the next scan

Closing a finding does not change the code. If the next scan still detects the
issue, DefectDojo may reactivate it. That is the system working correctly, but
it surprises people, so say it when closing something that was not actually
fixed.
