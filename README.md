# Installation-Package-Distribution

Public release distribution repository for the four Ultrasound desktop platforms:

| Folder | Product Slug | Manifest Endpoint | Versioned Release Tag |
|---|---|---|---|
| `Ultrasound Analysis Platform/` | `uap` | `releases/download/uap-latest/latest.json` | `uap-v<version>` |
| `Ultrasound Control Platform 1/` | `ucp1` | `releases/download/ucp1-latest/latest.json` | `ucp1-v<version>` |
| `Ultrasound Control Platform 4/` | `ucp4` | `releases/download/ucp4-latest/latest.json` | `ucp4-v<version>` |
| `Ultrasound Control Platform 32/` | `ucp32` | `releases/download/ucp32-latest/latest.json` | `ucp32-v<version>` |

## One-Click Release Workflow

1. Bump `project(... VERSION x.y.z ...)` in the corresponding project's `CMakeLists.txt`.
2. Run that project's `installer\build-installer.bat` (or let the publish script auto-build it if missing).
3. Open the matching product folder in this repository:
   - Edit `更新日志.txt` with the release notes for this version (`#` comment lines are ignored).
   - Double-click `一键发布.bat`.
4. On the first run (if `gh` CLI is not logged in and `GITHUB_TOKEN` is unset), paste your GitHub PAT once when prompted and choose `Y` to encrypt and store it locally via Windows DPAPI (`%LOCALAPPDATA%\UcpReleasePublisher\github_token.dpapi`). Subsequent releases are completely 1-click.
