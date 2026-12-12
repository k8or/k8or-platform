# Contributing

Contributions are welcome: Domain Pack examples, workflow templates, MCP tool servers, and test results from your own labs.

1. Open an issue first for anything larger than a small fix.
2. Follow the [module format](modules/README.md) and script conventions.
3. Pin every version in `versions.lock`.
4. Pull requests run the same lint checks as our own changes.
5. Never commit secrets, keys or confidential pack content.

## How we work

- **Deploy from the branch, merge what works.** Every change is deployed and tested from its own branch. Fixes land on that branch until the change works end to end; only then is it merged into `main`, through a pull request that fills in every section of the [pull request template](.github/pull_request_template.md), including the real test output.
- **One deploy branch at a time.** With one live environment, two branches would overwrite each other. If a deployed branch is abandoned, deploy `main` again so the environment matches Git.
- **What is merged is what is running.** If anything changes after the test, test again before merging.
- **The docs are part of the change.** Anyone who clones the repo and follows the docs must get a working result, needing only their own accounts and keys. Each phase is tested from a fresh clone with the [release checklist](docs/release-checklist.md) before it is tagged.

By contributing you agree that your contribution is licensed under the Apache License 2.0.
