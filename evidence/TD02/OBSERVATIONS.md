# TD02 — Observations and TD3 Handoff

## 1. Immutable image release

- Registry image: ghcr.io/mehpreet25/delivery-api
- Immutable reference:
  ghcr.io/mehpreet25/delivery-api@sha256:29fbfe8b630dce7f5f7941ae5f97039a1a68c1c5fda3bdba7d6b0d93833ec17e
- Image build Git SHA:
  1437d5fa6c9c590622b36d86a58cdaf2abb614e7
- Current repository commit:
  afdd3da9370fcecbdb9c4a192e22eab9776f9e3d

## 2. Verification results

- The tested image was tagged with its full Git SHA and pushed to GHCR.
- The registry digest was resolved from the pushed image.
- The image was pulled using the immutable digest reference.
- The container was run using the digest reference.
- GET /version returned HTTP 200.
- The returned Git SHA was:
  1437d5fa6c9c590622b36d86a58cdaf2abb614e7
- The returned Git SHA matched the saved image build revision.
- The application version returned was 0.2.0.
- The container ran as non-root user app (UID 10001).
- The host port was bound to 127.0.0.1:8080.

## 3. Evidence retained

The following files are preserved in evidence/TD02/:

- build-first.txt
- build-second.txt
- push.txt
- pull-digest.txt
- version-digest.json
- digest-container.log

The immutable registry reference is recorded in release.env.

## 4. Cleanup

The temporary container labelled td=td02 and named td02-api was removed.
The tested local image and evidence files were retained.

## 5. Blocked gates

None. Step 4 registry publication and digest verification succeeded.

## 6. TD3 handoff

The tested delivery-api image is available locally and in GHCR.
TD3 can use the immutable registry reference recorded in release.env
when attaching the API to PostgreSQL.
