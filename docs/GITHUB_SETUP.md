# GitHub setup

Suggested repository name:

```text
proc-guard
```

Suggested description:

```text
A lightweight Ubuntu 24.04 process guard that detects sustained CPU+RAM abuse and emergency low-memory pressure, with dry-run safety, systemd integration, and Docker-aware logging.
```

Suggested topics:

```text
ubuntu linux systemd monitoring oom memory cpu docker python server sysadmin devops
```

## First push

After extracting the release archive:

```bash
cd proc-guard
git init
git add .
git commit -m "Initial release: proc-guard v1.0.2"
git branch -M main
git remote add origin git@github.com:YOUR_USER/proc-guard.git
git push -u origin main
```

Replace `YOUR_USER` with your GitHub user or organization.

## GitHub settings worth enabling

- Issues
- GitHub Actions
- Private vulnerability reporting, if available for the repository
- Branch protection for `main` if multiple people will contribute

The included CI workflow runs Python and Bash syntax checks, ShellCheck, configuration validation, regression tests, and the dry-run smoke test on Ubuntu 24.04.

## Create the first release

After the initial push and CI passes:

```bash
git tag -a v1.0.2 -m "proc-guard v1.0.2"
git push origin v1.0.2
```

Then create a GitHub Release for `v1.0.2` and summarize the entries in `CHANGELOG.md`.
