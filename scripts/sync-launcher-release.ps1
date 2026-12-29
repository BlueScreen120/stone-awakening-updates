# Синхронизирует launcher-release.json с последним GitHub Release репозитория лаунчера.
#
# Используется workflow .github/workflows/publish-manifest.yml (по расписанию, при push и
# repository_dispatch). Если GitHub API недоступен или релиз ещё не опубликован, скрипт
# оставляет текущий launcher-release.json без изменений и не роняет workflow.
#
# Поля launcher-release.json:
#   version     — версия из тега релиза (v1.0.1 -> 1.0.1)
#   downloadUrl — ссылка на установщик StoneAwakening-Setup-<версия>.exe из релиза
#   sha256      — SHA-256 установщика (из SHA256SUMS.txt или digest ассета)
#   size        — размер установщика в байтах
#   notes       — описание релиза (launcherNotes в manifest.json)
#   minVersion  — минимальная версия лаунчера (необязательно); можно вписать вручную,
#                 чтобы сделать обновление обязательным (minLauncherVersion в manifest.json)

[CmdletBinding()]
param(
    [string]$LauncherRepo = 'BlueScreen120/stone-awakening-launcher',
    [string]$Output = 'launcher-release.json'
)

$ErrorActionPreference = 'Stop'
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch { }

function ConvertTo-JsonString([string]$value) {
    if ($null -eq $value) { $value = '' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    foreach ($ch in $value.ToCharArray()) {
        switch ($ch) {
            '"' { [void]$sb.Append('\"') }
            '\' { [void]$sb.Append('\\') }
            "`b" { [void]$sb.Append('\b') }
            "`f" { [void]$sb.Append('\f') }
            "`n" { [void]$sb.Append('\n') }
            "`r" { [void]$sb.Append('\r') }
            "`t" { [void]$sb.Append('\t') }
            default {
                if ([int]$ch -lt 0x20) {
                    [void]$sb.Append(('\u{0:x4}' -f [int]$ch))
                } else {
                    [void]$sb.Append($ch)
                }
            }
        }
    }
    [void]$sb.Append('"')
    return $sb.ToString()
}

$headers = @{
    'User-Agent' = 'StoneAwakeningReleaseSync'
    'Accept' = 'application/vnd.github+json'
}
if ($env:GH_TOKEN) {
    $headers['Authorization'] = "Bearer $($env:GH_TOKEN)"
}

try {
    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/$LauncherRepo/releases/latest" -Headers $headers -TimeoutSec 30
} catch {
    Write-Warning "Не удалось получить последний релиз ${LauncherRepo}: $($_.Exception.Message). Оставляю текущий $Output."
    exit 0
}

if (-not $release -or -not $release.tag_name) {
    Write-Host 'Опубликованных релизов лаунчера пока нет — синхронизация не требуется.'
    exit 0
}
if ($release.draft -or $release.prerelease) {
    Write-Host "Последний релиз $($release.tag_name) — черновик/prerelease, пропускаю."
    exit 0
}

$version = ([string]$release.tag_name).TrimStart('v', 'V')
$installer = $null
foreach ($asset in @($release.assets)) {
    if ($asset.name -match '^StoneAwakening-Setup-.+\.exe$') {
        $installer = $asset
        break
    }
}
if (-not $installer) {
    Write-Warning "В релизе $($release.tag_name) нет установщика StoneAwakening-Setup-*.exe — пропускаю."
    exit 0
}

$sha = ''
$sumsAsset = @($release.assets) | Where-Object { $_.name -eq 'SHA256SUMS.txt' } | Select-Object -First 1
if ($sumsAsset) {
    try {
        $sumsText = (Invoke-WebRequest -Uri $sumsAsset.browser_download_url -Headers @{ 'User-Agent' = 'StoneAwakeningReleaseSync' } -UseBasicParsing -TimeoutSec 30).Content
        if ($sumsText -is [byte[]]) {
            $sumsText = [System.Text.Encoding]::UTF8.GetString($sumsText)
        }
        foreach ($line in ([string]$sumsText -split "`r?`n")) {
            if ($line -match '^([0-9a-fA-F]{64})\s+\*?(.+\.exe)\s*$' -and $Matches[2].Trim() -eq $installer.name) {
                $sha = $Matches[1].ToLowerInvariant()
                break
            }
        }
    } catch {
        Write-Warning "Не удалось скачать SHA256SUMS.txt: $($_.Exception.Message)"
    }
}
if (-not $sha -and $installer.digest -and ([string]$installer.digest -match '^sha256:([0-9a-fA-F]{64})$')) {
    $sha = $Matches[1].ToLowerInvariant()
}
if ($sha -notmatch '^[0-9a-f]{64}$') {
    Write-Warning "Не удалось определить SHA-256 установщика $($installer.name) — пропускаю."
    exit 0
}
$size = 0L
if ($installer.size) { $size = [long]$installer.size }
if ($size -le 0) {
    Write-Warning "Не удалось определить размер $($installer.name) — пропускаю."
    exit 0
}

$notes = ''
if ($release.body) { $notes = ([string]$release.body).Trim() }
if ($notes.Length -gt 1500) { $notes = $notes.Substring(0, 1500) + '…' }

$minVersion = ''
if (Test-Path -LiteralPath $Output -PathType Leaf) {
    try {
        $existing = Get-Content -LiteralPath $Output -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($existing -and ($existing.PSObject.Properties.Name -contains 'minVersion')) {
            $minVersion = [string]$existing.minVersion
        }
    } catch { }
}

$url = [string]$installer.browser_download_url
if ($url -notmatch '^https://') {
    Write-Warning "Ссылка на установщик не https:// — пропускаю: $url"
    exit 0
}

$unchanged = $false
if (Test-Path -LiteralPath $Output -PathType Leaf) {
    try {
        $old = Get-Content -LiteralPath $Output -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($old -and
            [string]$old.version -eq $version -and
            [string]$old.downloadUrl -eq $url -and
            [string]$old.sha256 -eq $sha -and
            ([long]$old.size) -eq $size -and
            [string]$old.notes -eq $notes -and
            [string]$old.minVersion -eq $minVersion) {
            $unchanged = $true
        }
    } catch { }
}

if ($unchanged) {
    Write-Host "$Output актуален: версия $version, SHA-256 $sha"
    exit 0
}

$invariant = [System.Globalization.CultureInfo]::InvariantCulture
$sb = New-Object System.Text.StringBuilder
[void]$sb.Append("{`n")
[void]$sb.Append('  "version": ' + (ConvertTo-JsonString $version) + ",`n")
[void]$sb.Append('  "downloadUrl": ' + (ConvertTo-JsonString $url) + ",`n")
[void]$sb.Append('  "sha256": ' + (ConvertTo-JsonString $sha) + ",`n")
[void]$sb.Append('  "size": ' + $size.ToString($invariant) + ",`n")
[void]$sb.Append('  "notes": ' + (ConvertTo-JsonString $notes) + ",`n")
[void]$sb.Append('  "minVersion": ' + (ConvertTo-JsonString $minVersion) + "`n")
[void]$sb.Append("}`n")

$fullOut = [System.IO.Path]::GetFullPath($Output)
[System.IO.File]::WriteAllText($fullOut, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Обновлён ${Output}: версия $version, размер $size байт, SHA-256 $sha"
