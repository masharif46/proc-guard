# Contributing

Contributions are welcome.

Before opening a pull request:

1. Keep behavior safe by default. New destructive behavior must remain disabled in dry-run mode.
2. Run `make test` (Python syntax, shell syntax, config validation, unit tests and dry-run smoke test).
3. Install ShellCheck locally so `make check` also checks the installer, uninstaller, and smoke-test scripts.
4. Real-action tests must only signal explicitly spawned test children, never run broad real-action monitoring on a shared host.
5. Update `README.md`, configuration documentation, and `CHANGELOG.md` when behavior or configuration changes.

Please include enough context in bug reports to reproduce the issue. Avoid posting private hostnames, customer data, credentials, access tokens, or complete production logs containing sensitive information.
