# TD06 — Deployment and Rollback Observations

## Execution environment

- Observed at (UTC): 2026-12-15 17:55:36 UTC
- Docker version: 29.10.1
- Repository: mehpreet25/docker-devops-foundations
- Branch: coursework

## Candidate release

- Candidate image:
  ghcr.io/mehpreet25/delivery-api@sha256:ce4f49130c07f2b1c9deac810ed3101daa52f72447a211cb106c34dfc3f26307
- Candidate source SHA:
  0c814f684614f519a8c5b704301ae46b97f1caaf
- Previous image:
  ghcr.io/mehpreet25/delivery-api@sha256:6b6d473097f641bd1fe7b84d0438572b235fc5d898ac09166bcd17941711a0f3

## CI evidence

- Workflow run: 49566194859
- URL: https://github.com/mehpreet25/docker-devops-foundations/actions/runs/49566194859
- Result: CI completed successfully; candidate image was published.
- Candidate OCI index contains amd64 and arm64 manifests.
- Trivy version: 0.77.0

## Evidence integrity

SHA256SUMS verification completed successfully.

- digest.txt:
  15b36a2c1afd1e93c7cdfe1f8ebd0a0a2764a1e8daeae1422381bffd3dae00c6
- source.txt:
  2550be74cae71e2f260396d125d295a8be8e37a917b0c0184ac300432d0932b8
- sbom.cdx.json:
  eaa5c6370683e17905ab11158b90579b3745ddfa96af906e1d5e3e4af68c7bcd
- vulnerabilities.json:
  a3cb29cd6ea26920f33b875f45d7224fe8e4b986702dea256779ce965f443f48

All four files returned OK from:
shasum -a 256 -c SHA256SUMS

## Vulnerability review

- Critical: 0
- High: 63
- Medium: 152
- Low: 99
- Unknown: 23
- Distinct HIGH CVE identifiers: 19
- HIGH CVEs with fixed versions listed: 8
- HIGH CVEs without fixed versions listed: 11

The final-image scan and frozen base-image scan contained the same 19 distinct HIGH CVE identifiers. This comparison does not establish that every package version or finding is identical.

Pinned base image:
python:3.12-slim@sha256:44ff437bba879d4941b710a369a8f19266aea34b29002807f0c487fabc9eec9b

The semester manifest pins the base image. Changing its digest requires instructor approval.

## Review decision

- Review type: SELF_REVIEW
- Reviewer: Developer (self-review)
- Decision: HOLD
- Timing: PRE_DEPLOYMENT

The candidate was held because HIGH findings remain unresolved and no formal risk acceptance or independent approval is recorded. This self-review is not an independent approval.

See SELF-REVIEW-0c814f6.txt for the detailed review record.

## Deployment status

- Pre-deployment self-review decision: HOLD (historical review record).
- Separate self-risk-acceptance record: SELF_APPROVED; see SELF-RISK-ACCEPTANCE-0c814f6.txt. This is self-acceptance, not independent or instructor approval.
- Candidate image D: ghcr.io/mehpreet25/delivery-api@sha256:ce4f49130c07f2b1c9deac810ed3101daa52f72447a211cb106c34dfc3f26307
- Candidate source SHA: 0c814f684614f519a8c5b704301ae46b97f1caaf
- CI run: https://github.com/mehpreet25/docker-devops-foundations/actions/runs/49566194859
- Previous image P: ghcr.io/mehpreet25/delivery-api@sha256:6b6d473097f641bd1fe7b84d0438572b235fc5d898ac09166bcd17941711a0f3
- P source SHA: 06935eca58792c46740a351a1722688a9b3aeba5
- Candidate deployment: PASS — D deployed and verified by scripts/deploy.sh.
- Candidate runtime regression suite: PASS.
- Final active image: P, healthy.
- Final release state: current_image=P; previous_image=D.
- Pending operation marker: absent.

## Intentional regression and rollback

- Regression injection: PASS — the smoke check rejected the deliberately mismatched expected Git SHA.
- Expected SHA: 06935eca58792c46740a351a1722688a9b3aeba5 (P).
- Observed SHA: 0c814f684614f519a8c5b704301ae46b97f1caaf (D).
- Regression-before-rollback exit code: 1, as expected.
- Rollback script: PASS — scripts/rollback.sh restored P.
- Post-rollback smoke test: PASS.
- Post-rollback regression test: PASS.
- API, PostgreSQL and proxy health: PASS.
- TD03 persistence, network isolation, named volume mounts and host port exposure: PASS.
- Final active image verification: PASS — P is active and healthy.
- Final verification timestamp: 2026-12-15T19:01:48Z.

Evidence files:
- regression-before-rollback.txt
- rollback.txt
- after-rollback-smoke.txt
- regression-after-rollback.txt
- rolled-back-release.txt

The intentional regression was a release-identity SHA mismatch. It did not intentionally modify PostgreSQL data. The rollback restored the previous API image; it does not reverse database schema or data changes.

## Conclusion

Candidate D was deployed and passed its runtime checks. A controlled release-identity regression was then injected and detected as expected. The rollback script successfully restored P, and post-rollback smoke and regression checks passed.

The final runtime state is P, healthy, with no pending operation. The original pre-deployment HOLD remains a historical review decision; the self-risk-acceptance record is not independent or instructor approval. Whether that approval process satisfies the course requirements remains a separate question.

## Supplementary live verification — 2026-12-15

The following checks were performed after the rollback evidence above was recorded.

### Active rollback verification

- Active image: P — `ghcr.io/mehpreet25/delivery-api@sha256:6b6d473097f641bd1fe7b84d0438572b235fc5d898ac09166bcd17941711a0f3`.
- Running API image matches the saved `current_image`: PASS.
- API container health: healthy.
- Active image OCI source revision: `06935eca58792c46740a351a1722688a9b3aeba5`.
- Saved release state records P as current and D as previous.

### Additional runtime checks

- Live smoke test: PASS.
- Live regression suite: PASS.
- Runtime contract verification: PASS.
- API runtime security and resource limits: PASS.
- Proxy runtime security, resource limits and loopback-only publication: PASS.
- PostgreSQL runtime resource limits, persistent writable data volume and read-only secret mount: PASS.
- Network isolation, persistence and host port exposure: PASS.

### CI artifact verification

- CI run: `47344190533`.
- CI conclusion: success.
- CI head SHA: `06935eca58792c46740a351a1722688a9b3aeba5`.
- Checksum-verified artifact source SHA: `06935eca58792c46740a351a1722688a9b3aeba5`.
- CI artifact checksum verification: PASS for `digest.txt`, `source.txt`, `sbom.cdx.json` and `vulnerabilities.json`.
- Recorded CI image digest matches active rollback image P.

### Outstanding record discrepancies

- `APPROVAL.md` remains `decision=PENDING`, with reviewer and decision timestamp also pending. No independent or instructor approval is claimed.
- `previous-release.txt` records image `29fbfe8...`, whereas the live rollback state records P (`6b6d473...`) as current and D (`ce4f491...`) as previous. The historical file has not been changed.
- `release-source.txt` records `8af3b95e65efe7acde7ce2a777c6aac66189d807`, which differs from the verified CI artifact source SHA (`06935eca58792c46740a351a1722688a9b3aeba5`). The historical record has not been changed.

### Supplementary conclusion

The active rollback image, live smoke test, regression suite, runtime contract and checksum-verified CI artifacts were independently rechecked and passed. The CI run and its artifact source identity agree. Approval remains pending, and the historical previous-release and release-source records retain the discrepancies documented above. These outstanding records are not represented as passed or silently corrected.
