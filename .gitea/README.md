# Gitea Actions

The workflows mirror the GitHub CI and release jobs. CI runs on branch pushes
and pull requests. A `v*` tag validates the project, publishes a Gitea release
with GoReleaser, updates web dependency references on the default branch, and
publishes multi-platform images to the Gitea container registry.
New CI runs cancel earlier runs for the same branch or pull request. This
requires Gitea 1.26 or later; older versions ignore workflow concurrency.

Enable repository Actions and provide a `debian-13` runner with permission to
install Debian packages and access to a Docker daemon. The container jobs install
the Docker CLI; the release job sets up Buildx and QEMU. The runner must be able
to download the pinned GitHub actions and the Go and Node versions specified by
this repository.

The release and branch-update jobs use the built-in `GITEA_TOKEN`; its effective
permissions must allow writing releases and pushing to the default branch,
including under any branch protection rules. Gitea's job token cannot publish
container packages, so configure these repository Actions secrets:

- `REGISTRY_USERNAME`: the username of an account allowed to publish packages
  for the repository owner.
- `REGISTRY_TOKEN`: that account's personal access token with package write
  permission.

The image is published as `<Gitea host>/<owner>/<repository>`, with the same
version and `latest` tags as the GitHub release. Gitea must permit `.tar.gz`
and `.txt` release attachments for the archive and checksums.

GitHub Dependabot's configuration is GitHub-specific. Gitea dependency update
pull requests require a separately configured service such as Renovate; copying
`.github/dependabot.yml` here does not enable them.
