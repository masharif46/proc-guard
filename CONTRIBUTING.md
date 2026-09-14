# Contributing

Contributions are welcome.

Before opening a pull request:

1. Keep behavior safe by default. New destructive behavior must remain disabled in dry-run mode.
2. Run shell syntax checks:

   ```bash
   bash -n bin/proc-guard
   bash -n scripts/*.sh
   ```

3. Run the isolated smoke test:

   ```bash
   ./scripts/smoke-test.sh
   ```

4. If ShellCheck is installed, run:

   ```bash
   shellcheck bin/proc-guard scripts/*.sh
   ```

5. Update `README.md`, configuration documentation, and `CHANGELOG.md` when behavior or configuration changes.

Please include enough context in bug reports to reproduce the issue. Avoid posting private hostnames, customer data, credentials, access tokens, or complete production logs containing sensitive information.
