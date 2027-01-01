# Contributing to Mothership

Small fixes and documentation improvements can go straight to a pull request. For a new service or a change that affects several screens, [open an issue](https://github.com/DylanM05/mothership/issues/new) first. Describe what you want to do on your phone and which service versions you use.

## Report a problem

Include the app and iOS versions, the steps to reproduce the problem, and what you expected. For connection problems, say whether you used local Wi-Fi, a VPN, or a remote address.

Remove credentials, server addresses, and personal data from examples and screenshots. Keep security reports private. If GitHub doesn't offer private reporting, ask for a private contact without posting details of the vulnerability.

## Prepare a change

1. Start a short-lived branch from the latest `main`. Use a name like `fix/queue-refresh` or `docs/remote-access`.
2. Keep one user-visible change or maintenance task in each pull request. Split independent changes so either can be reverted on its own.
3. Include the tests that exercise the change. Follow the [development standards](docs/development.md) for service integrations and network failures.
4. Update the relevant [wiki pages](docs/wiki/Home.md) in the same pull request when user-facing behaviour changes. Edit the Markdown in `docs/wiki/` so reviewers can check it against the code.
5. Review the full diff for unrelated edits, local settings, and sensitive data.

If a change depends on another open pull request, wait for that one to merge before branching from `main` again. Explain any exception in the pull request.

## Submit for review

Use a [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/) title for commits and the pull request. For service changes, include the service name as a scope, as in `fix(sonarr): show the new queue when library refresh fails`.

Explain the problem and how you verified the fix. Distinguish mock responses from live service tests. For UI changes, include a screenshot with sample data. List anything you couldn't verify.

Maintainers use the same pull request process. Review the diff, resolve feedback, and wait for required checks to pass. Squash merge by default, then delete the merged branch. Keep direct pushes and force pushes off `main`.

## Contribution terms

Submit only work you have the right to share. Contributions to the code and documentation use [GPL-3.0-only](LICENSE). Identify the source and licence of any third-party material so maintainers can check compatibility before merging.
