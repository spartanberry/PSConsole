# Workspace walkthrough

Use a synthetic admin with two available scripts, one pending onboarding record and one audit event. The baseline uses the dashboard and layout from e205382. These are workflow comparisons, not timed usability results.

| Task | Baseline | Updated |
| --- | --- | --- |
| Check expiring passwords | Open Run Scripts, narrow by filename, select the script, enter Days=7, run and scan the table. | Press Ctrl or Cmd + K, search for expiration, select the script, enter 7 in Days and choose Run. Sort by days left or filter by name. A pinned script opens directly from the dashboard. |
| Check onboarding | Follow the queue link, inspect cloud status, review manual groups and license. | Open Pending onboarding or search for Onboarding. Inspect the same columns. The count and link require create-user. |
| Look up an audit event | Open Audit, set From and To, apply the filter and inspect the event. | Open Audit under Admin or search for Audit, then use the same date filter. Helpdesk has no audit destination. |

![Original dashboard](images/workspace-before.png)
![Updated dashboard](images/workspace-after.png)
![Runner with synthetic results](images/workspace-runner.png)

## Behavior and limits

The library uses the authorized catalog. A normal selection uses the open query parameter. Only allowlisted Operations reports with no URL parameters beyond the script selection auto-run. Other script links open for explicit review and Run. Guided labels use simple Key=Value run examples. Examples are hints and blank values leave script defaults in effect. Use raw mode for other parameters. CSV and email use the filtered rows in display order.

The browser keeps pinned filenames, group visibility, rail and density under a digest of the operator name. Theme remains browser-wide. No parameters, result rows or recipient addresses are saved as preferences. Both helpdesk checks share one background request and can take up to the combined remote timeouts.

## Verification

From the repository root, run the following with PowerShell, Chrome and playwright-core available to Node. Use a temporary directory outside the checkout.

```powershell
$dir = New-Item -Type Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString()))
./tests/workspace.ps1 -OutputDir $dir.FullName
node tests/workspace.cjs $dir.FullName
```

The PowerShell harness renders the bundled Pode templates with mocked dependencies and checks admin, helpdesk and run-disabled helpdesk requests. Chrome intercepts requests and uses synthetic results. It checks the shortcut, rail, drawer at 375 px, pinning, explicit Run, Operations links, sorting, filtering, density and CSV. No directory, upload or mail operation runs.

Before rollout, parse on Windows PowerShell 5.1, deploy the UI assets with the views and restart an isolated service. Check login and direct denied requests, configured add-ons, live widget latency, email and admin upload. Validate keyboard and contrast across remaining screens. Dedicated onboarding and audit redesigns are deferred. Revert the slice and restart to roll back. No store migration is needed.
