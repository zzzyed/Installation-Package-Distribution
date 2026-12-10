# One-click publish script for zzzyed/Installation-Package-Distribution
# NOTE: keep this file pure ASCII for Windows PowerShell 5.1 compatibility.
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('uap', 'ucp1', 'ucp4', 'ucp32')]
    [string]$Product,

    [string]$Version,
    [string]$InstallerPath,
    [string]$Notes = '',
    [string]$NotesFile,
    [string]$Repo = 'zzzyed/Installation-Package-Distribution',
    [switch]$PrepareOnly,
    [switch]$Interactive,
    [switch]$Force,
    [switch]$ResetToken
)

$ErrorActionPreference = 'Stop'

$catalog = @{
    uap = @{
        Dir        = 'Ultrasound Analysis Platform'
        ProductId  = 'UltrasoundAnalysisPlatform'
        Prefix     = 'UltrasoundAnalysisPlatform-Setup'
        Title      = 'Ultrasound Analysis Platform'
    }
    ucp1 = @{
        Dir        = 'Ultrasound Control Platform 1'
        ProductId  = 'UltrasoundControlPlatform1'
        Prefix     = 'UltrasoundControlPlatform1-Setup'
        Title      = 'Ultrasound Control Platform 1'
    }
    ucp4 = @{
        Dir        = 'Ultrasound Control Platform 4'
        ProductId  = 'UltrasoundControlPlatform4'
        Prefix     = 'UltrasoundControlPlatform4-Setup'
        Title      = 'Ultrasound Control Platform 4'
    }
    ucp32 = @{
        Dir        = 'Ultrasound Control Platform 32'
        ProductId  = 'UltrasoundControlPlatform32'
        Prefix     = 'UltrasoundControlPlatform32-Setup'
        Title      = 'Ultrasound Control Platform 32'
    }
}

$info = $catalog[$Product]
$workspaceRoot = Split-Path -Parent $PSScriptRoot
$projectRoot = Join-Path $workspaceRoot $info.Dir
$defaultNotesFileName = ([string][char]0x66F4 + [char]0x65B0 + [char]0x65E5 + [char]0x5FD7 + '.txt')
$defaultNotesPath = Join-Path (Join-Path $PSScriptRoot $info.Dir) $defaultNotesFileName

# Ensure TLS 1.2+ and respect Windows Registry proxy for child tools (e.g. gh) if not already set
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
try {
    $regProxy = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    if ($regProxy -and $regProxy.ProxyEnable -eq 1 -and $regProxy.ProxyServer) {
        $proxyVal = [string]$regProxy.ProxyServer
        if ($proxyVal -notmatch '://' -and $proxyVal -notmatch '=') {
            $proxyVal = "http://$proxyVal"
        }
        if ($proxyVal -match '^https?://') {
            if (-not $env:HTTP_PROXY)  { $env:HTTP_PROXY = $proxyVal }
            if (-not $env:HTTPS_PROXY) { $env:HTTPS_PROXY = $proxyVal }
        }
    }
} catch {}

function Read-YesNo([string]$Prompt, [bool]$DefaultYes) {
    $suffix = if ($DefaultYes) { '[Y/n]' } else { '[y/N]' }
    $ans = (Read-Host "$Prompt $suffix").Trim()
    if ([string]::IsNullOrEmpty($ans)) { return $DefaultYes }
    return ($ans -match '^(y|yes)$')
}

function Parse-NotesFile([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    $rawLines = [System.IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8)
    $kept = New-Object System.Collections.Generic.List[string]
    foreach ($line in $rawLines) {
        $trimmed = $line.Trim()
        if ($trimmed.StartsWith('#')) { continue }
        $kept.Add($line.TrimEnd())
    }
    $joined = ($kept -join "`n").Trim()
    if ($joined -match '^\d+\.$') { return '' }
    return $joined
}

function Get-TokenCachePath {
    $dir = Join-Path $env:LOCALAPPDATA 'UcpReleasePublisher'
    return (Join-Path $dir 'github_token.dpapi')
}

function Load-CachedToken {
    Add-Type -AssemblyName System.Security
    $path = Get-TokenCachePath
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    try {
        $cipher = [System.IO.File]::ReadAllBytes($path)
        $plain = [System.Security.Cryptography.ProtectedData]::Unprotect(
            $cipher, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        return ([System.Text.Encoding]::UTF8.GetString($plain)).Trim()
    } catch {
        return $null
    }
}

function Save-CachedToken([string]$Token) {
    Add-Type -AssemblyName System.Security
    $path = Get-TokenCachePath
    $dir = Split-Path -Parent $path
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Token.Trim())
    $cipher = [System.Security.Cryptography.ProtectedData]::Protect(
        $bytes, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
    [System.IO.File]::WriteAllBytes($path, $cipher)
}

if ($ResetToken) {
    $cachePath = Get-TokenCachePath
    if (Test-Path -LiteralPath $cachePath) {
        Remove-Item -LiteralPath $cachePath -Force
        Write-Host "== Cleared cached GitHub token: $cachePath"
    }
}

if (-not $Version) {
    $cmakePath = Join-Path $projectRoot 'CMakeLists.txt'
    if (-not (Test-Path -LiteralPath $cmakePath)) { throw "CMakeLists.txt not found: $cmakePath" }
    $cmake = Get-Content -LiteralPath $cmakePath -Raw
    if ($cmake -notmatch 'project\s*\(\w+\s+VERSION\s+([0-9.]+)') {
        throw "Cannot parse VERSION from $cmakePath"
    }
    $Version = $Matches[1]
}

if (-not $InstallerPath) {
    $InstallerPath = Join-Path $projectRoot "installer\Output\$($info.Prefix)-$Version.exe"
}

if (-not (Test-Path -LiteralPath $InstallerPath)) {
    $buildScript = Join-Path $projectRoot 'installer\build-installer.ps1'
    if ($Interactive -and (Test-Path -LiteralPath $buildScript)) {
        Write-Warning "Installer for v$Version not found: $InstallerPath"
        if (Read-YesNo "Build v$Version installer now?" $true) {
            & $buildScript
            if ($LASTEXITCODE) { throw "Installer build failed ($LASTEXITCODE)" }
        }
    }
}

if (-not (Test-Path -LiteralPath $InstallerPath)) {
    throw "Installer not found: $InstallerPath`nPlease run '$projectRoot\installer\build-installer.bat' first."
}

if ($NotesFile) {
    if (-not (Test-Path -LiteralPath $NotesFile)) { throw "NotesFile not found: $NotesFile" }
    $Notes = Parse-NotesFile $NotesFile
} elseif (-not $Notes -and (Test-Path -LiteralPath $defaultNotesPath)) {
    $Notes = Parse-NotesFile $defaultNotesPath
}

$item = Get-Item -LiteralPath $InstallerPath
$assetName = $item.Name
$sizeBytes = [int64]$item.Length
$sizeMb = [math]::Round($sizeBytes / 1MB, 1)
$sha256 = (Get-FileHash -LiteralPath $InstallerPath -Algorithm SHA256).Hash.ToLowerInvariant()

$versionTag = "$Product-v$Version"
$latestTag = "$Product-latest"
$downloadUrl = "https://github.com/$Repo/releases/download/$versionTag/$assetName"
$publishedAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')

$manifestObj = [ordered]@{
    schemaVersion = 1
    product       = $info.ProductId
    slug          = $Product
    version       = $Version
    publishedAt   = $publishedAt
    assetName     = $assetName
    url           = $downloadUrl
    sha256        = $sha256
    size          = $sizeBytes
    notes         = $Notes
}

$outDir = Split-Path -Parent $InstallerPath
$manifestPath = Join-Path $outDir 'latest.json'
$manifestJson = ($manifestObj | ConvertTo-Json -Depth 4)
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($manifestPath, $manifestJson, $utf8NoBom)

$shaPath = "$InstallerPath.sha256"
[System.IO.File]::WriteAllText($shaPath, "$sha256  $assetName`r`n", $utf8NoBom)

Write-Host '============================================================'
Write-Host "Product   : $($info.Title) ($Product)"
Write-Host "Version   : $Version"
Write-Host "Built At  : $($item.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))"
Write-Host "Installer : $InstallerPath ($sizeMb MB)"
Write-Host "SHA-256   : $sha256"
Write-Host "Manifest  : $manifestPath"
Write-Host 'Notes     :'
if ($Notes) {
    Write-Host $Notes
} else {
    Write-Host '  (empty)'
}
Write-Host '============================================================'

if ($PrepareOnly) {
    Write-Host 'PrepareOnly mode: upload these manually in GitHub Releases:'
    Write-Host "  1. Tag '$versionTag' -> attach '$assetName' and 'latest.json'"
    Write-Host "  2. Tag '$latestTag'  -> attach 'latest.json' (replace existing)"
    exit 0
}

if ($Interactive -and (-not $Notes)) {
    if (-not (Read-YesNo 'Release notes are empty. Continue publishing anyway?' $false)) {
        Write-Host 'Cancelled by user.'
        exit 0
    }
}

if ($Interactive -and (-not $Force)) {
    if (-not (Read-YesNo "Publish $versionTag and update $latestTag on GitHub?" $true)) {
        Write-Host 'Cancelled by user.'
        exit 0
    }
}

function Resolve-GhExe {
    $cmd = Get-Command gh -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $candidates = @(
        'C:\Program Files\GitHub CLI\gh.exe',
        'C:\Program Files (x86)\GitHub CLI\gh.exe',
        (Join-Path $env:LOCALAPPDATA 'Programs\GitHub CLI\gh.exe')
    )
    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c)) { return $c }
    }
    return $null
}

function Invoke-GhQuiet([string]$GhExe, [string[]]$GhArgs) {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $GhExe @GhArgs 2>&1 | Out-Null
        return $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
}

$ghExe = Resolve-GhExe
$useGh = $false
if ($ghExe) {
    if ((Invoke-GhQuiet -GhExe $ghExe -GhArgs @('auth', 'status')) -eq 0) {
        $useGh = $true
    }
}

if ($useGh) {
    $releaseTitle = "$($info.Title) v$Version"
    $releaseBody = if ($Notes) { $Notes } else { "Release $Version" }

    if ((Invoke-GhQuiet -GhExe $ghExe -GhArgs @('release', 'view', $versionTag, '--repo', $Repo)) -eq 0) {
        if ($Interactive -and (-not $Force)) {
            if (-not (Read-YesNo "Release '$versionTag' already exists on GitHub. Overwrite assets?" $false)) {
                Write-Host 'Cancelled by user.'
                exit 0
            }
        }
        Write-Host "== Uploading assets to existing release $versionTag"
        & $ghExe release edit $versionTag --repo $Repo --title $releaseTitle --notes $releaseBody
        if ($LASTEXITCODE) { throw "Failed updating release notes for $versionTag via gh" }
        & $ghExe release upload $versionTag $InstallerPath $manifestPath --repo $Repo --clobber
    } else {
        Write-Host "== Creating release $versionTag"
        & $ghExe release create $versionTag $InstallerPath $manifestPath --repo $Repo --target main --title $releaseTitle --notes $releaseBody
    }
    if ($LASTEXITCODE) { throw "Failed publishing $versionTag via gh" }

    if ((Invoke-GhQuiet -GhExe $ghExe -GhArgs @('release', 'view', $latestTag, '--repo', $Repo)) -eq 0) {
        Write-Host "== Updating rolling manifest release $latestTag"
        & $ghExe release upload $latestTag $manifestPath --repo $Repo --clobber
    } else {
        Write-Host "== Creating rolling manifest release $latestTag"
        & $ghExe release create $latestTag $manifestPath --repo $Repo --target main --title "$($info.Title) Latest Manifest" --notes "Rolling latest manifest pointer for $($info.ProductId)."
    }
    if ($LASTEXITCODE) { throw "Failed publishing $latestTag via gh" }

    Write-Host "== Published $versionTag successfully!"
    exit 0
}

$token = $env:GITHUB_TOKEN
if (-not $token) { $token = Load-CachedToken }

if (-not $token -and $Interactive) {
    Write-Host ''
    Write-Host 'GitHub Token required for direct upload (PAT with repo / Contents write access).'
    $sec = Read-Host 'Paste GitHub Token (leave blank to cancel)' -AsSecureString
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try {
        $token = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr).Trim()
    } finally {
        [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
    if ($token -and (Read-YesNo 'Save token encrypted (DPAPI) on this PC for 1-click future releases?' $true)) {
        Save-CachedToken $token
        Write-Host "== Saved encrypted token to $(Get-TokenCachePath)"
    }
}

if (-not $token) {
    Write-Warning 'No GitHub CLI auth or GITHUB_TOKEN provided.'
    Write-Host 'Manual GitHub Releases steps:'
    Write-Host "  1. Create release tag '$versionTag' and upload '$InstallerPath' + '$manifestPath'"
    Write-Host "  2. Create/update release tag '$latestTag' and upload '$manifestPath'"
    exit 1
}

Add-Type -AssemblyName System.Net.Http
$handler = New-Object System.Net.Http.HttpClientHandler
$handler.UseProxy = $true
$http = New-Object System.Net.Http.HttpClient($handler)
$http.Timeout = [TimeSpan]::FromMinutes(15)
$http.DefaultRequestHeaders.Authorization = New-Object System.Net.Http.Headers.AuthenticationHeaderValue('Bearer', $token)
$http.DefaultRequestHeaders.UserAgent.ParseAdd('UcpReleasePublisher/1.0')
$http.DefaultRequestHeaders.Accept.ParseAdd('application/vnd.github+json')
$http.DefaultRequestHeaders.Add('X-GitHub-Api-Version', '2022-11-28')

function Invoke-GitHubJson([string]$Method, [string]$Uri, [object]$BodyObj) {
    $req = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::new($Method), $Uri)
    if ($null -ne $BodyObj) {
        $json = $BodyObj | ConvertTo-Json -Depth 4
        $req.Content = New-Object System.Net.Http.StringContent($json, [System.Text.Encoding]::UTF8, 'application/json')
    }
    $resp = $http.SendAsync($req).GetAwaiter().GetResult()
    $text = $resp.Content.ReadAsStringAsync().GetAwaiter().GetResult()
    if (-not $resp.IsSuccessStatusCode) {
        $code = [int]$resp.StatusCode
        throw "GitHub API $Method $Uri failed (HTTP $code): $text"
    }
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }
    return ($text | ConvertFrom-Json)
}

function Get-ReleaseByTag([string]$Tag) {
    $uri = "https://api.github.com/repos/$Repo/releases/tags/$Tag"
    $req = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Get, $uri)
    $resp = $http.SendAsync($req).GetAwaiter().GetResult()
    if ([int]$resp.StatusCode -eq 404) { return $null }
    $text = $resp.Content.ReadAsStringAsync().GetAwaiter().GetResult()
    if (-not $resp.IsSuccessStatusCode) {
        throw "GitHub API GET $uri failed (HTTP $([int]$resp.StatusCode)): $text"
    }
    return ($text | ConvertFrom-Json)
}

function Upload-AssetStream($Release, [string]$FilePath) {
    $fileName = [System.IO.Path]::GetFileName($FilePath)
    foreach ($asset in $Release.assets) {
        if ($asset.name -eq $fileName) {
            Write-Host "   removing old asset $fileName ..."
            Invoke-GitHubJson -Method 'DELETE' -Uri "https://api.github.com/repos/$Repo/releases/assets/$($asset.id)" -BodyObj $null | Out-Null
        }
    }
    $uploadBase = ($Release.upload_url -replace '\{\?name,label\}$', '')
    $uploadUri = "${uploadBase}?name=$([uri]::EscapeDataString($fileName))"
    $lenMb = [math]::Round((Get-Item -LiteralPath $FilePath).Length / 1MB, 2)
    Write-Host "   uploading $fileName ($lenMb MB) ..."

    $fs = [System.IO.File]::OpenRead($FilePath)
    try {
        $content = New-Object System.Net.Http.StreamContent($fs)
        $content.Headers.ContentType = [System.Net.Http.Headers.MediaTypeHeaderValue]::Parse('application/octet-stream')
        $resp = $http.PostAsync($uploadUri, $content).GetAwaiter().GetResult()
        $text = $resp.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        if (-not $resp.IsSuccessStatusCode) {
            throw "Asset upload failed (HTTP $([int]$resp.StatusCode)): $text"
        }
    } finally {
        $fs.Dispose()
    }
}

try {
    # Verify token & repo access before uploading large binaries
    Invoke-GitHubJson -Method 'GET' -Uri "https://api.github.com/repos/$Repo" -BodyObj $null | Out-Null

    $releaseTitle = "$($info.Title) v$Version"
    $releaseBody = if ($Notes) { $Notes } else { "Release $Version" }

    $relVersion = Get-ReleaseByTag $versionTag
    if ($null -ne $relVersion) {
        if ($Interactive -and (-not $Force)) {
            if (-not (Read-YesNo "Release '$versionTag' already exists on GitHub. Overwrite assets?" $false)) {
                Write-Host 'Cancelled by user.'
                exit 0
            }
        }
        Write-Host "== Updating existing release $versionTag"
        $relVersion = Invoke-GitHubJson -Method 'PATCH' -Uri "https://api.github.com/repos/$Repo/releases/$($relVersion.id)" -BodyObj @{
            name  = $releaseTitle
            body  = $releaseBody
            draft = $false
        }
    } else {
        Write-Host "== Creating release $versionTag"
        $relVersion = Invoke-GitHubJson -Method 'POST' -Uri "https://api.github.com/repos/$Repo/releases" -BodyObj @{
            tag_name   = $versionTag
            name       = $releaseTitle
            body       = $releaseBody
            draft      = $false
            prerelease = $false
        }
    }

    Upload-AssetStream -Release $relVersion -FilePath $InstallerPath
    Upload-AssetStream -Release $relVersion -FilePath $manifestPath

    $relLatest = Get-ReleaseByTag $latestTag
    if ($null -eq $relLatest) {
        Write-Host "== Creating rolling manifest release $latestTag"
        $relLatest = Invoke-GitHubJson -Method 'POST' -Uri "https://api.github.com/repos/$Repo/releases" -BodyObj @{
            tag_name   = $latestTag
            name       = "$($info.Title) Latest Manifest"
            body       = "Rolling latest manifest pointer for $($info.ProductId)."
            draft      = $false
            prerelease = $false
        }
    } else {
        Write-Host "== Updating rolling manifest release $latestTag"
    }
    Upload-AssetStream -Release $relLatest -FilePath $manifestPath

    Write-Host "== Published $versionTag successfully!"
} finally {
    $http.Dispose()
}
