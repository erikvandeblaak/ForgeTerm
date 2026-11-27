# Code signing policy

Free code signing provided by [SignPath.io](https://about.signpath.io), certificate by [SignPath Foundation](https://signpath.org)

> **Status:** pending (SignPath Foundation). Releases up to and including 0.2.1 are **not** code-signed. This
> page describes how signed releases are produced once the SignPath Foundation has approved the project.

## What is signed

Only files built from this repository by the GitHub Actions workflow
[`.github/workflows/release.yml`](.github/workflows/release.yml) on GitHub-hosted runners:

| File | Contents |
|---|---|
| `forgeterm.exe` | the terminal (also inside `ForgeTerm-<version>-windows-x64.zip` and the installer) |
| `ForgeTerm-<version>-setup-x64.exe` | per-user NSIS installer |

The zip archive itself is not signed (zip files cannot carry an Authenticode signature); the `forgeterm.exe`
inside it is. The uninstaller that NSIS generates inside the installer is not signed separately, and neither
are the NSIS helper libraries bundled unchanged inside the installer (`System.dll`, `nsDialogs.dll`). Linux
packages are not code-signed.

Every signing request is checked by SignPath against the GitHub build that produced it (origin verification)
and must be approved manually for each release. The SignPath artifact configurations are kept in
[`packaging/signpath/`](packaging/signpath/). Before a release is signed, the workflow runs all tests.

## Team and roles

| Role | Member |
|---|---|
| Committer and reviewer | [Erik van de Blaak](https://github.com/erikvandeblaak) |
| Approver (signing requests) | [Erik van de Blaak](https://github.com/erikvandeblaak) |

Contributions from people outside the team arrive as pull requests and are reviewed before merge.
Every team member must use multi-factor authentication for GitHub and SignPath.

## Privacy policy

This program will not transfer any information to other networked systems unless specifically requested by
the user or the person installing or operating it.

ForgeTerm itself contains no network code: no account, no telemetry, no update checks. Network traffic only
happens through programs the user starts in the terminal (for example `ssh`, `git` or an AI agent CLI), under
the user's control. Two other cases are also started by the user: a Ctrl+click on a web link (or Help › Website)
opens it in the default browser, and the Docker commands in the command palette run the user's own `docker`
CLI, which talks to whatever engine that CLI is configured for (`DOCKER_HOST`). ForgeTerm never sends prompts to an AI agent on its own.

## Verifying a download

Every release file comes with a `.sha256` file. On Windows you can check the signature in the file properties
(tab *Digital Signatures*) or with PowerShell:

```powershell
Get-AuthenticodeSignature .\ForgeTerm-0.2.2-setup-x64.exe | Format-List Status, SignerCertificate
```

## Reporting

Report a problem with a signed file, or a suspected misuse of the certificate, as described in
[SECURITY.md](SECURITY.md).
