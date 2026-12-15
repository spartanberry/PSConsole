# PSConsole: a case study in controlled IT automation

## The problem

Helpdesk teams often need to repeat administrative workflows consistently without granting every operator unrestricted access to an administrative shell. PSConsole provides a self-hosted browser interface for curated PowerShell tasks and guided identity lifecycle workflows.

## Architecture and design

- Windows PowerShell 5.1 and the Pode web framework provide the application runtime.
- Role-based access controls govern access to the script catalog.
- Guided provisioning, decommissioning and cloud onboarding workflows support Active Directory and Microsoft Entra.
- Optional Microsoft Graph and Exchange Online integrations support cloud operations.
- A Windows service hosts the application over HTTPS.

## Security considerations

The documented design separates ordinary read access from privileged directory writes. Operators supply their own credentials for directory write operations; those credentials are not stored by the application. Cloud credentials have separate configuration, and local secrets use Windows DPAPI. The application also maintains an audit log.

These are design characteristics described in the project documentation, not an independent security audit or a compliance certification. Evaluate the permissions, threat model, logging, and operational controls for your own environment before deployment.

## Reproducible demonstration plan

Use an isolated lab with synthetic identities and non-production credentials.

1. Set up a test instance using the [getting started guide](../README.md).
2. Configure two roles with different access levels.
3. Demonstrate a permitted read-only script and test that the lower-privilege role cannot perform an unauthorized action.
4. Walk through a test identity lifecycle workflow and inspect the resulting audit events.
5. Record task completion, elapsed time, operator interventions and any permission failures.

The demonstration plan is proposed; no benchmark results are claimed.

## Lessons for agent-assisted IT operations

This project illustrates a useful boundary for future AI-assisted administration: keep execution constrained to explicit, auditable operations; separate read and write authority; and test negative permission cases before granting an agent access. A future agent integration should preserve these boundaries instead of relying on a model's judgment alone.

For implementation details, see the [README](../README.md) and [administrator guide](ADMIN-GUIDE.md).
