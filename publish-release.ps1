# Publish an installer release + rolling latest.json to zzzyed/Installation-Package-Distribution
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
    [switch]$PrepareOnly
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
$projectRoot = Join-Path (Split-Path -Parent $PSScriptRoot) $info.Dir

if (-not $Version) {
    $cmakePath = Join-Path $projectRoot 'CMakeLists.txt'
    if (-not (Test-Path $cmakePath)) { throw "CMakeLists.txt not found: $cmakePath" }
    $cmake = Get-Content $cmakePath -Raw
    if ($cmake -notmatch 'project\s*\(\w+\s+VERSION\s+([0-9.]+)') {
        throw "Cannot parse VERSION from $cmakePath"
    }
    $Version = $Matches[1]
}

if (-not $InstallerPath) {
    $InstallerPath = Join-Path $projectRoot "installer\Output\$($info.Prefix)-$Version.exe"
}
if (-not (Test-Path $InstallerPath)) {
    throw "Installer not found: $InstallerPath`nRun installer\build-installer.bat first."
}

if ($NotesFile) {
    if (-not (Test-Path $NotesFile)) { throw "NotesFile not found: $NotesFile" }
    $Notes = (Get-Content $NotesFile -Raw -Encoding UTF8).Trim()
}

$item = Get-Item $InstallerPath
$assetName = $item.Name
$sizeBytes = [int64]$item.Length
$sha256 = (Get-FileHash -Path $InstallerPath -Algorithm SHA256).Hash.ToLowerInvariant()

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

Write-Host "== Product   : $($info.ProductId) ($Product)"
Write-Host "== Version   : $Version"
Write-Host "== Installer : $InstallerPath ($sizeBytes bytes)"
Write-Host "== SHA-256   : $sha256"
Write-Host "== Manifest  : $manifestPath"
Write-Host "== URL       : $downloadUrl"

if ($PrepareOnly) {
    Write-Host ''
    Write-Host 'PrepareOnly mode: upload these manually in GitHub Releases:'
    Write-Host "  1. Release tag '$versionTag' -> attach '$assetName' and 'latest.json'"
    Write-Host "  2. Release tag '$latestTag'  -> attach 'latest.json' (replace existing)"
    exit 0
}

$gh = Get-Command gh -ErrorAction SilentlyContinue
if ($gh) {
    $releaseTitle = "$($info.Title) v$Version"
    $releaseBody = if ($Notes) { $Notes } else { "Release $Version" }

    & gh release view $versionTag --repo $Repo *> $null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "== Uploading assets to existing release $versionTag"
        & gh release upload $versionTag $InstallerPath $manifestPath --repo $Repo --clobber
    } else {
        Write-Host "== Creating release $versionTag"
        & gh release create $versionTag $InstallerPath $manifestPath --repo $Repo --title $releaseTitle --notes $releaseBody
    }
    if ($LASTEXITCODE) { throw "Failed publishing $versionTag via gh" }

    & gh release view $latestTag --repo $Repo *> $null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "== Updating rolling manifest release $latestTag"
        & gh release upload $latestTag $manifestPath --repo $Repo --clobber
    } else {
        Write-Host "== Creating rolling manifest release $latestTag"
        & gh release create $latestTag $manifestPath --repo $Repo --title "$($info.Title) Latest Manifest" --notes "Rolling latest manifest pointer for $($info.ProductId)."
    }
    if ($LASTEXITCODE) { throw "Failed publishing $latestTag via gh" }

    Write-Host '== Done!'
    exit 0
}

$token = $env:GITHUB_TOKEN
if (-not $token) {
    Write-Warning 'Neither gh CLI nor GITHUB_TOKEN is available.'
    Write-Host 'Manual GitHub Releases steps:'
    Write-Host "  1. Create release tag '$versionTag' and upload '$InstallerPath' + '$manifestPath'"
    Write-Host "  2. Create/update release tag '$latestTag' and upload '$manifestPath'"
    exit 0
}

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$headers = @{
    Authorization          = "Bearer $token"
    Accept                 = 'application/vnd.github+json'
    'X-GitHub-Api-Version' = '2022-11-28'
    'User-Agent'           = 'UcpReleasePublisher/1.0'
}

function Ensure-GitHubRelease([string]$Tag, [string]$Title, [string]$Body) {
    $tagUri = "https://api.github.com/repos/$Repo/releases/tags/$Tag"
    try {
        return Invoke-RestMethod -Uri $tagUri -Headers $headers -Method Get
    } catch {
        $createUri = "https://api.github.com/repos/$Repo/releases"
        $payload = @{ tag_name = $Tag; name = $Title; body = $Body; draft = $false; prerelease = $false } | ConvertTo-Json
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
        return Invoke-RestMethod -Uri $createUri -Headers $headers -Method Post -ContentType 'application/json; charset=utf-8' -Body $bytes
    }
}

function Upload-GitHubAsset($Release, [string]$FilePath) {
    $fileName = [System.IO.Path]::GetFileName($FilePath)
    foreach ($asset in $Release.assets) {
        if ($asset.name -eq $fileName) {
            Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/assets/$($asset.id)" -Headers $headers -Method Delete | Out-Null
        }
    }
    $uploadBase = ($Release.upload_url -replace '\{\?name,label\}$', '')
    $uploadUri = "${uploadBase}?name=$([uri]::EscapeDataString($fileName))"
    Write-Host "   uploading $fileName ..."
    Invoke-RestMethod -Uri $uploadUri -Headers $headers -Method Post -ContentType 'application/octet-stream' -InFile $FilePath | Out-Null
}

$relVersion = Ensure-GitHubRelease -Tag $versionTag -Title "$($info.Title) v$Version" -Body $(if ($Notes) { $Notes } else { "Release $Version" })
Upload-GitHubAsset -Release $relVersion -FilePath $InstallerPath
Upload-GitHubAsset -Release $relVersion -FilePath $manifestPath

$relLatest = Ensure-GitHubRelease -Tag $latestTag -Title "$($info.Title) Latest Manifest" -Body "Rolling latest manifest pointer for $($info.ProductId)."
Upload-GitHubAsset -Release $relLatest -FilePath $manifestPath

Write-Host '== Done!'
