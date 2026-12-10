# CI snippets

Reimport, not import, in every one of these. See the import-scans skill for why.

## GitHub Actions

Add after the step that produces scanner output. `if: always()` matters: without
it, a scan step that exits non-zero because it found something stops the results
from ever reaching DefectDojo.

```yaml
      - name: Upload results to DefectDojo
        if: always()
        env:
          DD_URL: ${{ vars.DD_URL }}
          DD_API_TOKEN: ${{ secrets.DD_API_TOKEN }}
          DD_PRODUCT_TYPE: ${{ vars.DD_PRODUCT_TYPE }}
          DD_PRODUCT: ${{ github.event.repository.name }}
          DD_BRANCH: ${{ github.head_ref || github.ref_name }}
          DD_COMMIT: ${{ github.sha }}
          DD_BUILD: ${{ github.run_id }}
        run: |
          curl -sS --fail-with-body -X POST "$DD_URL/api/v2/reimport-scan/" \
            -H "Authorization: Token $DD_API_TOKEN" \
            -F "scan_type=Semgrep JSON Report" \
            -F "file=@semgrep.json" \
            --form-string "product_type_name=$DD_PRODUCT_TYPE" \
            --form-string "product_name=$DD_PRODUCT" \
            -F "engagement_name=CI" \
            -F "auto_create_context=true" \
            -F "background_import=true" \
            --form-string "branch_tag=$DD_BRANCH" \
            --form-string "commit_hash=$DD_COMMIT" \
            --form-string "build_id=$DD_BUILD"
```

Every `${{ }}` value goes through `env:` and reaches the script as a shell
variable. Never write `${{ github.head_ref }}` (or any other value a pull
request author controls) directly into `run:`: GitHub pastes it into the
script before the shell runs, so a branch named to contain a command runs that
command in the step that holds `DD_API_TOKEN`. `--form-string` sends the value
as-is; with `-F`, curl would read a value starting with `@` or `<` as a file to
upload.

Set the secret with `gh secret set DD_API_TOKEN`, and `DD_URL` and
`DD_PRODUCT_TYPE` as repository variables since they are not sensitive.

On a pull request, `github.ref_name` is `<number>/merge`, not the branch name;
`github.head_ref` is the pull request's branch, and is empty on a push, which
is why the snippet falls back to `ref_name`. On a pull request `github.sha` is
the temporary merge commit; use `github.event.pull_request.head.sha` if you
want the branch's own commit.

## GitLab CI

```yaml
upload-to-defectdojo:
  stage: test
  when: always
  needs:
    - job: semgrep          # the job that writes semgrep.json
      artifacts: true
  script:
    - |
      curl -sS --fail-with-body -X POST "$DD_URL/api/v2/reimport-scan/" \
        -H "Authorization: Token $DD_API_TOKEN" \
        -F "scan_type=Semgrep JSON Report" \
        -F "file=@semgrep.json" \
        -F "product_type_name=$DD_PRODUCT_TYPE" \
        -F "product_name=$CI_PROJECT_NAME" \
        -F "engagement_name=CI" \
        -F "auto_create_context=true" \
        -F "background_import=true" \
        --form-string "branch_tag=$CI_COMMIT_REF_NAME" \
        -F "commit_hash=$CI_COMMIT_SHA" \
        -F "build_id=$CI_PIPELINE_ID"
```

Each GitLab job runs in a fresh workspace, so this job sees `semgrep.json`
only if the scan job saves it as an artifact and this job names that job in
`needs:`. In the scan job:

```yaml
  artifacts:
    when: always
    paths:
      - semgrep.json
```

`DD_API_TOKEN` goes in the project's CI/CD variables, masked and protected.
`DD_URL` and `DD_PRODUCT_TYPE` go there too, as plain variables.

## Jenkins

```groovy
environment {
  DD_URL          = 'https://your-instance.example.com'
  DD_PRODUCT_TYPE = 'Web'
  DD_PRODUCT      = 'payments-api'
}

stage('Upload to DefectDojo') {
  steps {
    withCredentials([string(credentialsId: 'defectdojo-api-token', variable: 'DD_API_TOKEN')]) {
      sh '''
        curl -sS --fail-with-body -X POST "$DD_URL/api/v2/reimport-scan/" \
          -H "Authorization: Token $DD_API_TOKEN" \
          -F "scan_type=Semgrep JSON Report" \
          -F "file=@semgrep.json" \
          -F "product_type_name=$DD_PRODUCT_TYPE" \
          -F "product_name=$DD_PRODUCT" \
          -F "engagement_name=CI" \
          -F "auto_create_context=true" \
          -F "background_import=true" \
          --form-string "branch_tag=$BRANCH_NAME" \
          -F "commit_hash=$GIT_COMMIT" \
          -F "build_id=$BUILD_NUMBER"
      '''
    }
  }
}
```

The `environment` block goes at the top of the pipeline (or the stage).
`DD_URL` is not set by Jenkins, so the snippet defines it. The product name is
fixed rather than taken from `$JOB_NAME`: in a multibranch pipeline `JOB_NAME`
includes the branch, which would create a new product for every branch.

## Notes that apply everywhere

**Name the product type.** `product_type_name` is required whenever the
product does not exist yet: without it, the first run against a new product
fails with HTTP 400 "Product ... does not exist and no product_type_name
provided".

**Use a service account.** A dedicated DefectDojo user whose token belongs to
the pipeline, not to a person. A personal token carries one individual's
permissions, so the pipeline breaks when their access changes and nobody
connects the two events.

**`background_import=true` in CI.** The pipeline should not wait for DefectDojo
to finish processing. The upload returns as soon as the file is accepted and
parsed.

**`--fail-with-body`** makes curl exit non-zero on an HTTP error while still
printing the response, so a failed upload fails the step visibly instead of
passing silently. On curl older than 7.76 use `--fail` and accept the loss of
the body.

**Never echo the token.** No `set -x` in a block that references it, and never
interpolate it into a log line.

**Product naming.** Deriving the product name from the repository name is
convenient but creates a new product for every repository. If the organization
already has a naming convention in DefectDojo, follow it instead.

## Verifying

1. Push a branch and let one build run.
2. Confirm the upload step succeeded in the build log.
3. Open the engagement in DefectDojo. The first run creates the test; later
   runs reimport into that same test rather than adding a new one, so check the
   test's import history for this build's branch and commit.

Running the same import once locally first, through the import-scans skill,
proves the credentials and creates the context before CI depends on it.
