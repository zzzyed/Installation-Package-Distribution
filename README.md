# Installation-Package-Distribution

Public release distribution repository for the four Ultrasound desktop platforms:

| Product Slug | Product ID | Manifest Endpoint | Versioned Release Tag Example |
|---|---|---|---|
| `uap` | `UltrasoundAnalysisPlatform` | `releases/download/uap-latest/latest.json` | `uap-v1.0.1` |
| `ucp1` | `UltrasoundControlPlatform1` | `releases/download/ucp1-latest/latest.json` | `ucp1-v1.0.1` |
| `ucp4` | `UltrasoundControlPlatform4` | `releases/download/ucp4-latest/latest.json` | `ucp4-v1.0.1` |
| `ucp32` | `UltrasoundControlPlatform32` | `releases/download/ucp32-latest/latest.json` | `ucp32-v1.0.1` |

> **Why per-product `*-latest` tags?**  
> GitHub's built-in `/releases/latest` points to the single most recent release across the entire repository.  
> Giving each product its own rolling release tag (`uap-latest`, `ucp1-latest`, `ucp4-latest`, `ucp32-latest`) containing `latest.json` ensures releasing one product never overwrites the update feed of the other three, while avoiding GitHub REST API rate limits (`api.github.com`).

## Publishing a New Release

1. Bump `project(... VERSION x.y.z ...)` in the corresponding project's `CMakeLists.txt`.
2. Run that project's `installer\build-installer.bat`. It produces inside `installer\Output\`:
   - `<Product>-Setup-x.y.z.exe`
   - `<Product>-Setup-x.y.z.exe.sha256`
   - `latest.json` (pre-filled with version, SHA-256, byte size, and asset download URL)
3. Publish using `publish-release.ps1` (supports GitHub CLI `gh` or `$env:GITHUB_TOKEN`), **or** upload manually in GitHub Web UI:
   - Release 1 (version archive): Tag `<slug>-v<version>`, upload `<Product>-Setup-<version>.exe` and `latest.json`.
   - Release 2 (rolling pointer): Tag `<slug>-latest`, replace/upload `latest.json`.

### Example (`publish-release.ps1`)

```powershell
# Using GitHub CLI (recommended if installed)
.\publish-release.ps1 -Product uap -Notes "1. Fix velocity export`n2. Improve UI responsiveness"

# Or using a Personal Access Token (no gh CLI required)
$env:GITHUB_TOKEN = "ghp_..."
.\publish-release.ps1 -Product ucp32 -Notes "1. Optimize 32-channel DMA throughput"
```
