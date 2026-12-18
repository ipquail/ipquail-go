# Gitea Actions

Gitea is authoritative for source, CI, releases and packaging. GitHub
(`ipquail/ipquail-go`) is a passive code mirror and the public distribution
endpoint: it has no workflows or Dependabot, and everything published there is
pushed by the Gitea release workflow.

## Runner

Enable repository Actions and provide a `debian-13` runner with root (it
installs Debian packages), a Docker daemon, and access to download the pinned
actions from GitHub plus the Go, Node.js and GoReleaser versions this repository
selects (`go.mod`, `.nvmrc`, workflow `version:` inputs). Job-level `permissions` may not be enforced by older Gitea versions. CI concurrency
cancellation needs Gitea 1.26 or later; older versions ignore it.

## CI (`workflows/ci.yml`)

Runs on branch pushes and pull requests, cancelling superseded runs, with
read-only permissions and no persisted checkout credentials. One job builds the
web assets and then runs `make verify` (gofmt, `go mod tidy -diff`),
`go build ./...`, `make vet`, `make race`, `make govulncheck` (pinned
govulncheck, not a module dependency), `make release-tags-check` and `make github-release-check` (offline tests of tag
selection and of the GitHub publication script), `goreleaser check`, a `linux/amd64`
container build and `scripts/container-smoke.sh`.

## Release (`workflows/release.yml`)

Pushing a `vMAJOR.MINOR.PATCH[-prerelease]` tag whose commit is reachable from
`main` runs these jobs:

1. `release`: validates (`make verify vet race govulncheck`), then GoReleaser
   builds the linux/amd64 archive and `checksums.txt` (SHA-256) and publishes
   the Gitea release (`.goreleaser.yaml`, `force_token: gitea`).
2. `github-release` (`scripts/publish-github-release.sh`): downloads the Gitea
   release assets and verifies them against `checksums.txt` (which also proves
   the Gitea release is complete), uploads them to a **draft** GitHub release,
   downloads what GitHub holds and compares names and SHA-256, then publishes
   the draft. Every API response is checked: a failed request, a malformed
   record or an invalid id stops the script before anything is uploaded or
   published. The id of a draft it creates comes from the create response (the
   releases list can lag behind a new draft); an existing draft is found in the
   list. It never rebuilds anything. The
   GitHub tag, if it exists (lightweight or annotated), must resolve to the
   commit the Gitea tag points to; on a mismatch the job fails. It never creates
   or moves a tag itself except by publishing the draft at that commit.
3. `image`: builds one `linux/amd64` image (verified with `docker image
   inspect`), runs the smoke test, then pushes it to the Gitea registry and
   `ghcr.io/ipquail/ipquail-go`. Every release gets `X.Y.Z`. A stable release
   also gets `X.Y`, `X` and `latest`, but only where it is the highest stable
   release in that minor line, major line, or overall, judged from the
   repository's `vX.Y.Z` tags. Prereleases get `X.Y.Z` only.

The workflow never writes to a branch. The jobs after `release` are independent:
if one fails, the Gitea release already exists. Fix the cause and re-run the
failed job only.

### Tag selection

Several release tags may point at one commit, for example `v1.6.1-rc.1` and
`v1.6.1` when the final tag is cut from the commit that was already tested as a
release candidate. GoReleaser would otherwise pick one of them itself (it chose
the `-rc.1` tag and failed on that release's existing assets). The workflow
therefore sets `GORELEASER_CURRENT_TAG` to the triggering tag, and the
`github-release` and `image` jobs use the same `github.ref_name`. For a stable
release it also sets `GORELEASER_PREVIOUS_TAG` to the highest earlier stable tag,
so the changelog does not start at a prerelease of the same version. A prerelease
keeps GoReleaser's default previous tag. Neither variable replaces or overwrites
release assets.

A workflow run uses the workflow file from the **tagged commit**. A fix to
`release.yml` therefore does not apply to a tag that already exists on an older
commit, and re-running that tag's run executes the old workflow. Tags are never
moved or recreated by automation; cut a new patch tag from a commit that contains
the fix.

Check the selection logic with `make release-tags-check` (git only, offline,
fast). `TEST_GORELEASER=1 make release-tags-check` also runs GoReleaser locally
against a throwaway repository with an rc and a final tag on one commit; nothing
is published.

### Recovering a failed, unpublished release tag (one-time exception)

Context: `v1.6.1` was pushed on a commit that contained the old workflow, and its
run (#31) failed in GoReleaser before publishing anything. Tags of published
releases are never moved. This exception applies only to a tag whose release
failed **before any release, asset or image was published**. Do not use it
otherwise. If the tag is left in place, a later `v1.6.2` would take the
unreleased `v1.6.1` as its previous stable tag, so recreating `v1.6.1` is
preferred. The operator runs every step below; automation does not.

1. **Land the fix.** Commit and push the repaired workflow to `main`, and wait
   for CI to pass on that commit. Record its SHA as `FIX`.
2. **Confirm nothing was published for `v1.6.1`.** Every item must be absent; if
   any exists, stop (use a new patch version instead).
   - Gitea release, including drafts (needs a token that can read releases):
     `curl -fsS -H "Authorization: token $T" "$GITEA/api/v1/repos/ipquail/ipquail-go/releases?limit=50" | jq '.[]|select(.tag_name=="v1.6.1")'`
     prints nothing, and the Releases page (drafts too) shows no `v1.6.1`.
   - GitHub release, including drafts:
     `gh api --paginate repos/ipquail/ipquail-go/releases --jq '.[]|select(.tag_name=="v1.6.1")'` prints nothing.
   - Binary assets: `ipquail-go_1.6.1_linux_amd64.tar.gz` and `checksums.txt`
     are not attached anywhere above, and the GitHub release does not exist.
   - Container images: no `1.6.1` tag in the Gitea registry package
     `ipquail-go` or on `ghcr.io/ipquail/ipquail-go`
     (`docker manifest inspect ghcr.io/ipquail/ipquail-go:1.6.1` and the same
     for the Gitea registry host both fail). Also check that `latest`, `1.6` and
     `1` still reference the `v1.6.0` image, since the run failed before `image`.
   - The `v1.6.1` run (#31) shows `release` failed and `github-release` and
     `image` skipped.
3. **Confirm the tag is the failed one.** `git ls-remote gitea 'refs/tags/v1.6.1*'`
   and the same for `github` both show the tag peeling to `bf4834031e3875badd3bdaf3701d1aa0a109a6e7`.
   Also check that `v1.6.1-rc.1` and its release stay untouched; they are not part
   of this procedure.
4. **Delete the tag on Gitea first** (authoritative), by the UI or
   `git push gitea :refs/tags/v1.6.1`. Gitea mirrors tags to GitHub
   automatically; wait for the mirror to sync.
5. **Verify the tag is gone from both remotes before continuing:**
   `git ls-remote --tags gitea 'refs/tags/v1.6.1'` and
   `git ls-remote --tags github 'refs/tags/v1.6.1'` must both print nothing
   (`v1.6.1-rc.1` will still list; the pattern above does not match it).
   If GitHub still has it after the mirror has synced, delete it there too with
   `git push github :refs/tags/v1.6.1`, and check again. Do not continue while
   either remote has it. Then delete it in local clones: `git tag -d v1.6.1`.
6. **Recreate on the fixed commit.** `git fetch gitea && git merge-base
   --is-ancestor FIX gitea/main`, then `git tag -a v1.6.1 -m v1.6.1 FIX` and
   `git push gitea refs/tags/v1.6.1`. The new tag is on a different commit than
   `v1.6.1-rc.1`, so the release candidate no longer shares it. Before pushing,
   `scripts/previous-stable-tag.sh v1.6.1` should print `v1.6.0`.
7. **Watch run #32 or its successor.** The log must show
   `using tags previous=v1.6.0 current=v1.6.1`. Then confirm the Gitea release,
   the GitHub release (SHA-256 matching), and image tags `1.6.1`, `1.6`, `1` and
   `latest` on both registries.

Whenever a failure happens after anything was published, do not move the tag:
fix forward with a new patch version.

### Finishing an interrupted GitHub publication (v1.6.1)

Context: the release run for `v1.6.1` published the Gitea release and the images, but
`github-release` failed. It left an empty GitHub **draft** release (id
`488240482`, no assets). The old inline script did not find the draft right after
creating it (most likely the releases list had not caught up), so it called
`GET repos/ipquail/ipquail-go/releases/` with an empty id, got HTTP 404, and
then parsed the error body as asset records. Do **not** re-run the job: it runs
the workflow from the tagged commit, which has the old script. The tag, the Gitea
release and the images stay as they are. Nothing is rebuilt.

1. Commit and push the repaired scripts to `main`; wait for CI to pass; check
   out that commit. (The `v1.6.1` tag does not contain `scripts/publish-github-release.sh`;
   that is fine, since the script takes the tag and commit as input.)
2. Read-only checks, all of which must hold:
   - `curl -fsS https://git.hextet.net/api/v1/repos/ipquail/ipquail-go/releases/tags/v1.6.1 | jq '.draft, [.assets[].name]'`
     shows `false` and the two assets `checksums.txt` and `ipquail-go_1.6.1_linux_amd64.tar.gz`.
   - `git ls-remote github 'refs/tags/v1.6.1*'` peels to `66818ec6796b6ee233b19af13626c0ce740e437d`.
   - `gh api --paginate repos/ipquail/ipquail-go/releases --jq '.[]|select(.tag_name=="v1.6.1")|[.id,.draft,(.assets|length)]'`
     prints exactly one record, `488240482 true 0`. If it is published or has other
     assets, stop and examine it first.
3. Run it (your `gh` login needs `repo` scope on `ipquail/ipquail-go`; the Gitea
   repository is public, so no Gitea token is needed):

   ```sh
   TAG=v1.6.1 COMMIT=66818ec6796b6ee233b19af13626c0ce740e437d \
   GITEA_API=https://git.hextet.net/api/v1 GITEA_REPO=ipquail/ipquail-go \
   scripts/publish-github-release.sh
   ```

   It resumes the existing draft, uploads the verified Gitea assets, compares the
   hashes GitHub holds, re-checks the tag commit and publishes. It stops without
   publishing on any failed request or mismatch, and it is safe to run again.
4. Verify: the GitHub release is published (not a draft, not a prerelease) with
   `checksums.txt` `a42bc65f…34144d` and the archive `bbce6b03…f206cc1`; the GitHub tag
   still points at `66818ec…`; GHCR already shows `1.6.1`, `1.6`, `1` and `latest`
   (the image job succeeded, so it needs no re-run).

### Retries

- **GitHub release:** a re-run resumes an unpublished draft (re-uploading with
  `--clobber`) or re-verifies an already published release by SHA-256 against the
  Gitea assets. It fails, rather than reporting success, if assets are missing,
  extra or different, or if the GitHub tag points at another commit. After a
  content mismatch, delete the GitHub release (not the tag) and re-run; after a
  tag mismatch, resolve the tag manually, since automation never moves tags.
- **Gitea release:** GoReleaser fails if an asset already exists, so a re-run
  after a partial upload fails loudly. Delete the incomplete Gitea release (not
  the tag) and re-run the workflow. The `github-release` job also refuses to
  copy a release whose archive or `checksums.txt` is missing.
- **Images:** a re-run rebuilds the image from the same commit and pushes it
  again. The rebuilt image is functionally equivalent but not guaranteed to be
  byte-identical (for example, the creation timestamp label differs), and it
  replaces the existing `X.Y.Z` tag. The alias rule above stops an older
  release's re-run from moving `X.Y`, `X` or `latest` backwards. Pin deployments
  by digest if you need an immutable reference.

### Web asset references

`ipquail/public/index.html` names the installed Bootstrap and jQuery versions.
When Renovate updates `package.json`/`package-lock.json`, the update pull request
must also include the result of `npm ci && npm run build`. CI (`make web-check`)
and the release job fail if `index.html` is stale, so this is caught on the pull
request instead of by a post-release commit to `main`.

## Secrets

Configure these repository (or organization) Actions secrets; values are never
stored in the repository:

| Secret | Used for |
| --- | --- |
| (built in) `GITEA_TOKEN` | Provided by Gitea per job; nothing to configure. The `release` job needs repository contents write (create the release and upload assets); other jobs only read. It never pushes to a branch, so no branch-protection bypass is needed. |
| `REGISTRY_USERNAME`, `REGISTRY_TOKEN` | Gitea container registry: an account and personal access token with package write access for the owner. The job token cannot publish packages. |
| `GH_RELEASE_TOKEN` | GitHub token (fine-grained, `Contents: write` on `ipquail/ipquail-go`) for the GitHub release. |
| `GHCR_USERNAME`, `GHCR_TOKEN` | GitHub account and personal access token (classic, `write:packages`) for `ghcr.io/ipquail/ipquail-go`. |

Gitea must permit `.tar.gz` and `.txt` release attachments. Restrict release tag
creation and protect `main` in Gitea. The workflows' repository-level settings
(`GITHUB_MIRROR_REPO`, `GHCR_IMAGE` in `release.yml`) name the GitHub targets.

## Dependencies

Renovate (`renovate.json`) updates Go, the Dockerfile builder, workflow actions,
npm and the annotated tool versions. It runs from a separately operated Renovate
instance; this repository only holds its configuration.
