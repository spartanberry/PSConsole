# PSConsole contributor instructions

Work in the public `spartanberry/PSConsole` checkout. Before editing, verify the
Git root, remote, branch and working tree. Preserve unrelated changes.

## Issue workflow

Read the issue, its acceptance criteria, comments and linked work. Replace
`<issue-number>` with the GitHub issue number. For example, `Explore #7`
examines issue #7. A linked PR may have a different number.

- `Explore #<issue-number>` or “Let's look at issue #7” — Inspect the relevant code.
  Explain current behavior, options and tradeoffs. Leave files and GitHub unchanged.
- `Plan #<issue-number>` — Propose scope, dependencies, implementation steps and tests.
  Flag decisions that need input. Keep the plan in chat unless asked to post it.
- `Build #<issue-number>` — Start from current `origin/main` in a dedicated Git worktree
  on a branch such as `feature/2-ui-redesign`. Resume existing work for the
  same issue when appropriate. Implement, test and commit the scoped changes.
  Prepare a PR description. Push and open the PR when authorized.
- `Review #<issue-number>` — Compare the linked PR with its base and the acceptance
  criteria. Check for regressions, permission changes and missing tests.
  Report findings by severity with file references and reproduction steps.
  Leave the code and GitHub review state unchanged unless asked.
- `Ship #<issue-number>` — Confirm which PR resolves the issue. Check the latest revision,
  required checks, approvals and unresolved blockers. Merge the approved PR
  through GitHub and verify the issue state. Report any blockers. Treat release
  publication and deployment as separate requests.

Use these commands as shorthand. Follow the user's explicit scope for each task.
Never push directly to `main`. For parallel tasks, use separate worktrees.

## Public repository boundaries

- Keep tenant-specific configuration and private repositories outside this
  project. Use synthetic examples and fixtures, including in screenshots.
- Exclude credentials, certificates, runtime data, logs and exports from
  commits, PRs and packages. Inspect the staged diff and release contents.
  Build packages from reviewed tracked files in this repository.
- Keep the service account read-only. Require per-request operator credentials
  for privileged directory changes. Never persist or log those credentials.
- Enforce permissions on the server. Validate targets, require confirmation
  for write actions and audit outcomes without recording secrets.

## Implementation and verification

Read [the developer guide](docs/DEVELOPER-GUIDE.md) for runspaces, restart
requirements, roles and view encoding. Consult [the admin guide](docs/ADMIN-GUIDE.md)
for installation, service hosting and configuration.

- Keep PowerShell compatible with Windows PowerShell 5.1. Parse changed scripts
  before restarting a test service. A PowerShell 7 parse check alone cannot
  establish Windows compatibility.
- Trace routes in `app/Start-PSConsole.ps1`, helpers in `app/lib/` and views in
  `app/web/views/`. For UI changes, check both admin and helpdesk workflows,
  including denied requests. Use an isolated test environment for write actions.
- Run `git diff --check` before staging and `git diff --cached --check` afterward.
  Match each acceptance criterion to evidence or explain what remains untested.
- Include scope, verification results, risks and rollback steps in the PR.
  Use `Closes #<issue-number>` only when the PR completes the issue. For
  partial work, use `Refs #<issue-number>`. Keep parent issues open until
  their acceptance criteria are met.
- Embed captioned screenshots in every PR description. For UI changes, show
  the same task before and after. For other changes, capture a relevant test
  result, command output or rendered documentation. Use synthetic data only.
  Inspect images for private details and verify the embedded images load.
