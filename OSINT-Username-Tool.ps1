<#
.SYNOPSIS
    OSINT Username Research Tool - Check username presence across 500+ websites
.DESCRIPTION
    A PowerShell-based OSINT tool that checks if a given username exists across
    hundreds of social media, gaming, coding, and other platforms.
    Features animated terminal output, parallel checking, and export options.
.PARAMETER Username
    The username to search for across all sites
.PARAMETER Threads
    Number of concurrent checks (default: 20)
.PARAMETER Timeout
    Request timeout in seconds (default: 10)
.PARAMETER ExportCSV
    Export results to a CSV file
.PARAMETER ExportHTML
    Export results to a styled HTML report
.PARAMETER ExportJSON
    Export results to a structured JSON file with scan metadata
.PARAMETER Filter
    Filter sites by tag (e.g., "Social", "Gaming", "Programming")
.PARAMETER NoAnimations
    Disable animations for cleaner output
.PARAMETER Proxy
    Proxy server URL to route all requests through (e.g., "http://127.0.0.1:8080")
.PARAMETER ProxyCredentials
    Credentials for proxy authentication (use Get-Credential to create)
.EXAMPLE
    .\OSINT-Username-Tool.ps1 -Username "johnsmith"
.EXAMPLE
    .\OSINT-Username-Tool.ps1 -Username "hacker123" -ExportJSON results.json
.EXAMPLE
    .\OSINT-Username-Tool.ps1 -Username "hacker123" -Threads 50 -ExportHTML results.html
.EXAMPLE
    .\OSINT-Username-Tool.ps1 -Username "devguy" -Filter "Programming,Gaming"
.EXAMPLE
    .\OSINT-Username-Tool.ps1 -Username "target" -Proxy "http://127.0.0.1:8080"
.EXAMPLE
    .\OSINT-Username-Tool.ps1 -Username "target" -Proxy "http://proxy:3128" -ProxyCredentials (Get-Credential)
#>

[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$Username,

    [ValidateRange(1, 100)]
    [int]$Threads = 20,

    [ValidateRange(3, 30)]
    [int]$Timeout = 10,

    [string]$ExportCSV,

    [string]$ExportHTML,

    [string]$ExportJSON,

    [string]$ExportTXT,

    [string]$Filter,

    [switch]$NoAnimations,

    [string]$Proxy,

    [PSCredential]$ProxyCredentials
)

# ============================================================================
# GLOBALS
# ============================================================================
$script:NoAnim = $NoAnimations.IsPresent
$CHECKMARK = '+'
$CROSS = 'x'
$LINE = '-' * 60
$DOUBLELINE = '=' * 60

# ============================================================================
# UTILITY FUNCTIONS
# ============================================================================

function Write-Animated {
    param([string]$Text, [string]$Color = "White", [switch]$NoNewline)
    if ($NoNewline) {
        Write-Host $Text -ForegroundColor $Color -NoNewline
    } else {
        Write-Host $Text -ForegroundColor $Color
    }
}

function Write-Typewriter {
    param([string]$Text, [string]$Color = "Cyan", [int]$Delay = 20)
    if ($script:NoAnim) { Write-Host $Text -ForegroundColor $Color; return }
    foreach ($char in $Text.ToCharArray()) {
        Write-Host $char -ForegroundColor $Color -NoNewline
        Start-Sleep -Milliseconds $Delay
    }
    Write-Host ""
}

function Write-Banner {
    Clear-Host
    $banner = @(
        "",
        "  ===========================================",
        "     OSINT USERNAME RESEARCH TOOL v1.0",
        "  ===========================================",
        ""
    )
    $colors = @('Red', 'Yellow', 'Green', 'Cyan', 'Magenta', 'White')
    for ($i = 0; $i -lt $banner.Count; $i++) {
        $c = [Math]::Min($i, $colors.Count - 1)
        Write-Host $banner[$i] -ForegroundColor $colors[$c]
        if (-not $script:NoAnim -and $i -gt 0 -and $i -lt ($banner.Count - 1)) {
            Start-Sleep -Milliseconds 30
        }
    }
    Write-Host "  $DOUBLELINE" -ForegroundColor DarkGray
    Write-Host ""
    if (-not $script:NoAnim) { Start-Sleep -Milliseconds 200 }
}

# ============================================================================
# SITES.JSON PARSING
# ============================================================================

function Parse-SitesJson {
    param([string]$Path)

    Write-Animated "  [*] Loading site database..." -Color Cyan
    $raw = Get-Content -Path $Path -Raw -Encoding UTF8
    $allSites = [System.Collections.Generic.List[PSObject]]::new()

    # Handle concatenated JSON by finding outermost JSON boundaries
    $depth = 0
    $inString = $false
    $escaped = $false
    $segmentStart = 0
    $segments = [System.Collections.Generic.List[string]]::new()

    for ($i = 0; $i -lt $raw.Length; $i++) {
        $ch = $raw[$i]

        if ($escaped) { $escaped = $false; continue }
        if ($ch -eq '\') { $escaped = $true; continue }

        if ($ch -eq '"' -and -not $escaped) {
            $inString = -not $inString
            continue
        }

        if (-not $inString) {
            if ($ch -eq '[' -or $ch -eq '{') {
                if ($depth -eq 0) { $segmentStart = $i }
                $depth++
            } elseif ($ch -eq ']' -or $ch -eq '}') {
                $depth--
                if ($depth -eq 0) {
                    $segment = $raw.Substring($segmentStart, $i - $segmentStart + 1).Trim()
                    if ($segment.Length -gt 2) {
                        $segments.Add($segment)
                    }
                }
            }
        }
    }

    foreach ($segment in $segments) {
        try {
            $parsed = $segment | ConvertFrom-Json -ErrorAction Stop

            if ($parsed -is [array]) {
                # Format: [ { "SiteName": { ... } }, ... ]
                foreach ($item in $parsed) {
                    if ($item -isnot [PSCustomObject]) { continue }
                    foreach ($prop in $item.PSObject.Properties) {
                        $siteData = $prop.Value
                        if ($siteData -isnot [PSCustomObject]) { continue }

                        $userUrl = ''
                        if ($siteData.PSObject.Properties['user']) {
                            $userUrl = $siteData.user
                        }

                        # Skip sites where username is a subdomain (DNS-level check)
                        if ($userUrl -match '^https?://\{\}\.') {
                            continue
                        }

                        $allSites.Add([PSCustomObject]@{
                            Name         = if ($siteData.PSObject.Properties['name']) { $siteData.name } else { $prop.Name }
                            Category     = if ($siteData.PSObject.Properties['Tag']) { ($siteData.Tag -join ', ') } else { 'Uncategorized' }
                            UrlTemplate  = $userUrl
                            ErrorType    = if ($siteData.PSObject.Properties['Error']) { $siteData.Error } else { 'Status-Code' }
                            ErrorText    = if ($siteData.PSObject.Properties['text']) { $siteData.text } else { '' }
                            ErrorResponse = if ($siteData.PSObject.Properties['response']) { $siteData.response } else { '' }
                            Exceptions   = if ($siteData.PSObject.Properties['exception']) { $siteData.exception } else { @(' ') }
                            ScrapableUrl = if ($siteData.PSObject.Properties['Scrapable_url']) { $siteData.Scrapable_url } else { '' }
                        })
                    }
                }
            } elseif ($parsed -is [PSCustomObject]) {
                # Format: { "site": "url", ... }
                foreach ($prop in $parsed.PSObject.Properties) {
                    $url = $prop.Value
                    if ($url -isnot [string] -or $url -notmatch '\{\}') { continue }

                    # Skip subdomain-template URLs
                    if ($url -match '^https?://\{\}\.') { continue }

                    $allSites.Add([PSCustomObject]@{
                        Name          = $prop.Name
                        Category      = 'General'
                        UrlTemplate   = $url
                        ErrorType     = 'Status-Code'
                        ErrorText     = ''
                        ErrorResponse = ''
                        Exceptions    = @(' ')
                        ScrapableUrl  = ''
                    })
                }
            }
        } catch {
            Write-Verbose "Failed to parse segment: $_"
        }
    }

    Write-Animated "  [$CHECKMARK] Loaded $($allSites.Count) sites from database" -Color Green
    return $allSites.ToArray()
}

# ============================================================================
# DISPLAY FUNCTIONS
# ============================================================================

function Show-Results {
    param(
        [array]$Results,
        [string]$Username
    )

    $found = 0; $possible = 0; $notFound = 0; $errors = 0
    foreach ($r in $Results) {
        switch ($r.Status) {
            'FOUND'      { $found++ }
            'POSSIBLE'   { $possible++ }
            'NOT FOUND'  { $notFound++ }
            'ERROR'      { $errors++ }
            default      { $errors++ }
        }
    }
    $checked = $found + $possible + $notFound + $errors

    Write-Host ""
    Write-Host "  $DOUBLELINE" -ForegroundColor DarkGray
    Write-Host "  RESULTS FOR: " -NoNewline -ForegroundColor White
    Write-Host "$Username" -ForegroundColor Yellow
    Write-Host "  $DOUBLELINE" -ForegroundColor DarkGray
    Write-Host ""

    Write-Host "  " -NoNewline
    Write-Host "[ FOUND ]" -ForegroundColor Green -NoNewline
    Write-Host "     $found profiles" -ForegroundColor White

    Write-Host "  " -NoNewline
    Write-Host "[ MAYBE ]" -ForegroundColor Yellow -NoNewline
    Write-Host "     $possible profiles (protected/redirected)" -ForegroundColor White

    Write-Host "  " -NoNewline
    Write-Host "[ NOT   ]" -ForegroundColor Red -NoNewline
    Write-Host "     $notFound profiles" -ForegroundColor White

    Write-Host "  " -NoNewline
    Write-Host "[ ERROR ]" -ForegroundColor DarkGray -NoNewline
    Write-Host "     $errors errors" -ForegroundColor White

    Write-Host ""
    Write-Host "  Total checked: $checked / $($Results.Count)" -ForegroundColor Cyan
    Write-Host ""

    if ($found -gt 0) {
        Write-Host "  $LINE" -ForegroundColor Green
        Write-Host "  PROFILES FOUND" -ForegroundColor Green
        Write-Host "  $LINE" -ForegroundColor Green
        foreach ($r in $Results) {
            if ($r.Status -ne 'FOUND') { continue }
            $tagStr = "[$($r.Category -replace ',.*$', '')]"
            Write-Host "  $CHECKMARK " -NoNewline -ForegroundColor Green
            Write-Host "$($r.Name) " -NoNewline -ForegroundColor White
            Write-Host "$tagStr " -NoNewline -ForegroundColor DarkGray
            Write-Host $r.Url -ForegroundColor Cyan
        }
        Write-Host ""
    }

    if ($possible -gt 0) {
        Write-Host "  $LINE" -ForegroundColor Yellow
        Write-Host "  POSSIBLE MATCHES (protected pages)" -ForegroundColor Yellow
        Write-Host "  $LINE" -ForegroundColor Yellow
        foreach ($r in $Results) {
            if ($r.Status -ne 'POSSIBLE') { continue }
            Write-Host "  ? " -NoNewline -ForegroundColor Yellow
            Write-Host "$($r.Name) " -NoNewline -ForegroundColor White
            Write-Host "- $($r.Detail) " -NoNewline -ForegroundColor DarkGray
            Write-Host $r.Url -ForegroundColor DarkCyan
        }
        Write-Host ""
    }

    if ($errors -gt 0) {
        Write-Host "  $LINE" -ForegroundColor DarkGray
        Write-Host "  ERRORS" -ForegroundColor DarkGray
        Write-Host "  $LINE" -ForegroundColor DarkGray
        foreach ($r in $Results) {
            if ($r.Status -ne 'ERROR') { continue }
            Write-Host "  ! " -NoNewline -ForegroundColor Red
            Write-Host "$($r.Name) " -NoNewline -ForegroundColor DarkGray
            Write-Host "- $($r.Detail)" -ForegroundColor DarkGray
        }
        Write-Host ""
    }
}

# ============================================================================
# EXPORT FUNCTIONS
# ============================================================================

function Export-CSVReport {
    param([array]$Results, [string]$Path)
    $Results | Select-Object Name, Category, Status, Detail, Url, Duration |
        Export-Csv -Path $Path -NoTypeInformation -Encoding UTF8
    Write-Animated "  [$CHECKMARK] CSV report saved to: $Path" -Color Green
}

function Export-HTMLReport {
    param([array]$Results, [string]$Username, [string]$Path)

    $foundCount = 0; $possibleCount = 0; $notFoundCount = 0; $errorCount = 0
    foreach ($r in $Results) {
        switch ($r.Status) {
            'FOUND'     { $foundCount++ }
            'POSSIBLE'  { $possibleCount++ }
            'NOT FOUND' { $notFoundCount++ }
            'ERROR'     { $errorCount++ }
        }
    }

    $statusColors = @{
        'FOUND'     = '#22c55e'
        'POSSIBLE'  = '#eab308'
        'NOT FOUND' = '#ef4444'
        'ERROR'     = '#6b7280'
        'Unknown'   = '#6b7280'
    }

    $rows = ''
    foreach ($r in $Results) {
        $color = $statusColors[$r.Status]
        $emoji = switch ($r.Status) {
            'FOUND'     { '&#10003;' }
            'POSSIBLE'  { '?' }
            'NOT FOUND' { '&#10007;' }
            'ERROR'     { '!' }
            default     { '!' }
        }
        $link = if ($r.Url) { "<a href='$($r.Url)' target='_blank' rel='noopener'>$($r.Url)</a>" } else { '-' }
        $nameEscaped = [System.Security.SecurityElement]::Escape($r.Name)
        $catEscaped = [System.Security.SecurityElement]::Escape($r.Category)
        $detailEscaped = [System.Security.SecurityElement]::Escape($r.Detail)
        $rows += @"
            <tr>
                <td style="color:$color;font-weight:bold">$emoji</td>
                <td>$nameEscaped</td>
                <td><span class="tag">$catEscaped</span></td>
                <td style="color:$color">$($r.Status)</td>
                <td>$detailEscaped</td>
                <td>$link</td>
                <td>$($r.Duration)ms</td>
            </tr>

"@
    }

    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $totalCount = $Results.Count

    $html = @"
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>OSINT Username Report: $Username</title>
    <style>
        * { margin:0; padding:0; box-sizing:border-box; }
        body { font-family:'Segoe UI',system-ui,sans-serif; background:#0f172a; color:#e2e8f0; padding:20px; }
        .container { max-width:1200px; margin:0 auto; }
        h1 { color:#38bdf8; margin-bottom:5px; }
        .username { color:#fbbf24; font-size:1.5em; margin-bottom:20px; }
        .stats { display:flex; gap:15px; margin-bottom:25px; flex-wrap:wrap; }
        .stat { background:#1e293b; padding:15px 20px; border-radius:10px; text-align:center; min-width:120px; }
        .stat .num { font-size:2em; font-weight:bold; }
        .stat .label { font-size:0.85em; color:#94a3b8; }
        .found .num { color:#22c55e; }
        .possible .num { color:#eab308; }
        .notfound .num { color:#ef4444; }
        .error .num { color:#6b7280; }
        table { width:100%; border-collapse:collapse; background:#1e293b; border-radius:10px; overflow:hidden; }
        th { background:#334155; padding:12px; text-align:left; font-weight:600; color:#94a3b8; }
        td { padding:10px 12px; border-bottom:1px solid #334155; }
        tr:hover { background:#2d3a4e; }
        .tag { background:#334155; padding:2px 8px; border-radius:4px; font-size:0.8em; }
        a { color:#38bdf8; text-decoration:none; }
        a:hover { text-decoration:underline; }
        .timestamp { color:#64748b; font-size:0.85em; margin-top:20px; }
    </style>
</head>
<body>
    <div class="container">
        <h1>&#128269; OSINT Username Research Report</h1>
        <div class="username">Target: @$Username</div>
        <div class="stats">
            <div class="stat found"><div class="num">$foundCount</div><div class="label">Found</div></div>
            <div class="stat possible"><div class="num">$possibleCount</div><div class="label">Possible</div></div>
            <div class="stat notfound"><div class="num">$notFoundCount</div><div class="label">Not Found</div></div>
            <div class="stat error"><div class="num">$errorCount</div><div class="label">Errors</div></div>
        </div>
        <table>
            <thead>
                <tr><th></th><th>Site</th><th>Category</th><th>Status</th><th>Detail</th><th>URL</th><th>Time</th></tr>
            </thead>
            <tbody>
$rows
            </tbody>
        </table>
        <div class="timestamp">Generated: $timestamp | Total sites: $totalCount</div>
    </div>
</body>
</html>
"@

    $html | Out-File -FilePath $Path -Encoding UTF8
    Write-Animated "  [$CHECKMARK] HTML report saved to: $Path" -Color Green
}

function Export-TXTReport {
    param([array]$Results, [string]$Username, [string]$Path)

    $foundCount = 0; $possibleCount = 0; $notFoundCount = 0; $errorCount = 0
    foreach ($r in $Results) {
        switch ($r.Status) {
            'FOUND'     { $foundCount++ }
            'POSSIBLE'  { $possibleCount++ }
            'NOT FOUND' { $notFoundCount++ }
            'ERROR'     { $errorCount++ }
        }
    }

    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'

    $lines = @()
    $lines += '============================================'
    $lines += '  OSINT USERNAME RESEARCH REPORT'
    $lines += '============================================'
    $lines += "  Target: @$Username"
    $lines += "  Generated: $timestamp"
    $lines += '============================================'
    $lines += ''
    $lines += '  SUMMARY'
    $lines += '  -----------------------------------------'
    $lines += "  Found:      $foundCount"
    $lines += "  Possible:   $possibleCount"
    $lines += "  Not Found:  $notFoundCount"
    $lines += "  Errors:     $errorCount"
    $lines += "  Total:      $($Results.Count)"
    $lines += ''

    if ($foundCount -gt 0) {
        $lines += '  PROFILES FOUND'
        $lines += '  -----------------------------------------'
        foreach ($r in $Results) {
            if ($r.Status -ne 'FOUND') { continue }
            $lines += "  [+] $($r.Name) [$($r.Category)]"
            if ($r.Url) { $lines += "      $($r.Url)" }
        }
        $lines += ''
    }

    if ($possibleCount -gt 0) {
        $lines += '  POSSIBLE MATCHES'
        $lines += '  -----------------------------------------'
        foreach ($r in $Results) {
            if ($r.Status -ne 'POSSIBLE') { continue }
            $lines += "  [?] $($r.Name) - $($r.Detail)"
            if ($r.Url) { $lines += "      $($r.Url)" }
        }
        $lines += ''
    }

    if ($errorCount -gt 0) {
        $lines += '  ERRORS'
        $lines += '  -----------------------------------------'
        foreach ($r in $Results) {
            if ($r.Status -ne 'ERROR') { continue }
            $lines += "  [!] $($r.Name) - $($r.Detail)"
        }
        $lines += ''
    }

    $lines += '============================================'
    $lines | Out-File -FilePath $Path -Encoding UTF8
    Write-Animated "  [$CHECKMARK] TXT report saved to: $Path" -Color Green
}

function Export-JSONReport {
    param([array]$Results, [string]$Username, [string]$Path, [int]$TotalSites, [double]$ScanTime)

    $foundCount = 0; $possibleCount = 0; $notFoundCount = 0; $errorCount = 0
    foreach ($r in $Results) {
        switch ($r.Status) {
            'FOUND'     { $foundCount++ }
            'POSSIBLE'  { $possibleCount++ }
            'NOT FOUND' { $notFoundCount++ }
            'ERROR'     { $errorCount++ }
        }
    }

    $entries = @(foreach ($r in $Results) {
        [PSCustomObject]@{
            Name     = $r.Name
            Category = $r.Category
            Status   = $r.Status
            Detail   = $r.Detail
            Url      = $r.Url
            Duration = $r.Duration
        }
    })

    $report = [PSCustomObject]@{
        ScanMetadata = [PSCustomObject]@{
            Username     = $Username
            ScanDate     = (Get-Date -Format 'yyyy-MM-ddTHH:mm:ss')
            TotalSites   = $TotalSites
            SitesChecked = $Results.Count
            ScanDuration = [Math]::Round($ScanTime, 1)
        }
        Summary = [PSCustomObject]@{
            Found    = $foundCount
            Possible = $possibleCount
            NotFound = $notFoundCount
            Errors   = $errorCount
        }
        Results = $entries
    }

    $report | ConvertTo-Json -Depth 4 | Out-File -FilePath $Path -Encoding UTF8
    Write-Animated "  [$CHECKMARK] JSON report saved to: $Path" -Color Green
}

# ============================================================================
# MAIN SCRIPT
# ============================================================================

# Show banner
Write-Banner

# Locate sites.json
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
if (-not $scriptDir) { $scriptDir = Get-Location }
$sitesPath = Join-Path $scriptDir 'sites.json'

if (-not (Test-Path $sitesPath)) {
    $sitesPath = Join-Path (Get-Location) 'sites.json'
    if (-not (Test-Path $sitesPath)) {
        Write-Host '  [ERROR] sites.json not found!' -ForegroundColor Red
        Write-Host '  Place sites.json in the same directory as this script.' -ForegroundColor Yellow
        exit 1
    }
}

# Parse sites
Write-Typewriter '  Loading site database...' -Color Cyan -Delay 10
Write-Host ''
$sites = Parse-SitesJson -Path $sitesPath

# Filter by category if requested
if ($Filter) {
    $filterTags = $Filter -split ',' | ForEach-Object { $_.Trim().ToLower() }
    $beforeFilter = $sites.Count
    $sites = @($sites | Where-Object {
        $catLower = $_.Category.ToLower()
        foreach ($ft in $filterTags) { if ($catLower -match $ft) { return $true } }
        return $false
    })
    Write-Animated "  [*] Filtered: $beforeFilter -> $($sites.Count) sites (tags: $Filter)" -Color Yellow
    Write-Host ''
}

# Get username if not provided
if (-not $Username) {
    Write-Host '  ' -NoNewline
    Write-Host '[?] ' -NoNewline -ForegroundColor Yellow
    Write-Host 'Enter username to research: ' -NoNewline -ForegroundColor White
    $Username = Read-Host
}

if ([string]::IsNullOrWhiteSpace($Username)) {
    Write-Host '  [ERROR] No username provided!' -ForegroundColor Red
    exit 1
}

Write-Host ''
Write-Host "  $LINE" -ForegroundColor DarkGray
Write-Host '  Target: ' -NoNewline
Write-Host "@$Username" -ForegroundColor Yellow
Write-Host '  Sites:  ' -NoNewline
Write-Host "$($sites.Count)" -ForegroundColor Cyan -NoNewline
Write-Host " ($Threads parallel threads)" -ForegroundColor DarkGray
if ($Proxy) {
    Write-Host '  Proxy:  ' -NoNewline
    Write-Host $Proxy -ForegroundColor Magenta -NoNewline
    if ($ProxyCredentials) { Write-Host ' (authenticated)' -ForegroundColor DarkGray }
}
Write-Host "  $LINE" -ForegroundColor DarkGray
Write-Host ''

# Pre-calculate clean usernames
$siteData = @(foreach ($site in $sites) {
    $cleanUser = $Username
    foreach ($ex in $site.Exceptions) { $cleanUser = $cleanUser.Replace($ex, '') }
    [PSCustomObject]@{ Site = $site; CleanUsername = $cleanUser }
})

# Run checks with progress animation
$allResults = [System.Collections.Generic.List[PSObject]]::new()
$total = $siteData.Count
$foundLive = 0
$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

for ($batchStart = 0; $batchStart -lt $total; $batchStart += $Threads) {
    $batchEnd = [Math]::Min($batchStart + $Threads, $total) - 1
    $batch = $siteData[$batchStart..$batchEnd]

    # In PowerShell 7+, use -Parallel. For Windows PowerShell 5.1 fallback to sequential.
    if ($PSVersionTable.PSVersion.Major -ge 7) {
        $batchResults = $batch | ForEach-Object -Parallel {
            $sd = $_
            if ([string]::IsNullOrWhiteSpace($sd.CleanUsername)) { return $null }

            $checkUrl = if ($sd.Site.ScrapableUrl) {
                $sd.Site.ScrapableUrl.Replace('{}', $sd.CleanUsername)
            } else {
                $sd.Site.UrlTemplate.Replace('{}', $sd.CleanUsername)
            }

            $result = [PSCustomObject]@{
                Name     = $sd.Site.Name
                Category = $sd.Site.Category
                Url      = $sd.Site.UrlTemplate.Replace('{}', $sd.CleanUsername)
                Status   = 'Unknown'
                Detail   = ''
                Duration = 0
            }

            $sw = [System.Diagnostics.Stopwatch]::StartNew()

            try {
                $iwrParams = @{
                    Uri = $checkUrl
                    Method = 'Get'
                    TimeoutSec = $using:Timeout
                    UseBasicParsing = $true
                    ErrorAction = 'Stop'
                    MaximumRedirection = 3
                    Headers = @{ 'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36' }
                }
                if ($using:Proxy) { $iwrParams.Proxy = $using:Proxy }
                if ($using:ProxyCredentials) { $iwrParams.ProxyCredential = $using:ProxyCredentials }
                if ($PSVersionTable.PSVersion -ge [version]'7.1') { $iwrParams.SkipCertificateCheck = $true }
                $response = Invoke-WebRequest @iwrParams

                $sw.Stop()
                $result.Duration = [Math]::Round($sw.Elapsed.TotalMilliseconds, 0)
                $finalUrl = $response.BaseResponse.ResponseUri.AbsoluteUri

                if ($sd.Site.ErrorType -eq 'Response-Url' -and $sd.Site.ErrorResponse) {
                    if ($finalUrl -eq $sd.Site.ErrorResponse) {
                        $result.Status = 'NOT FOUND'
                        $result.Detail = 'Redirected to error page'
                        return $result
                    }
                }

                if ($sd.Site.ErrorType -eq 'Message' -and $sd.Site.ErrorText) {
                    if ($response.Content.IndexOf($sd.Site.ErrorText, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        $result.Status = 'NOT FOUND'
                        $result.Detail = 'Error text matched'
                        return $result
                    }
                }

                if ($response.StatusCode -eq 200) {
                    $result.Status = 'FOUND'
                    $result.Detail = 'HTTP 200'
                } elseif ($response.StatusCode -eq 404) {
                    $result.Status = 'NOT FOUND'
                    $result.Detail = 'HTTP 404'
                } else {
                    $result.Status = 'POSSIBLE'
                    $result.Detail = "HTTP $($response.StatusCode)"
                }
            } catch {
                $sw.Stop()
                $result.Duration = [Math]::Round($sw.Elapsed.TotalMilliseconds, 0)

                $statusCode = 0
                if ($null -ne $_.Exception -and $null -ne $_.Exception.Response) {
                    try { $statusCode = [int]$_.Exception.Response.StatusCode } catch { }
                }

                if ($sd.Site.ErrorType -eq 'Status-Code') {
                    if ($statusCode -eq 404 -or $statusCode -eq 410) {
                        $result.Status = 'NOT FOUND'
                        $result.Detail = 'HTTP 404'
                    } elseif ($statusCode -eq 403 -or $statusCode -eq 401) {
                        $result.Status = 'POSSIBLE'
                        $result.Detail = "HTTP $statusCode (protected)"
                    } elseif ($statusCode -eq 200) {
                        $result.Status = 'FOUND'
                        $result.Detail = 'HTTP 200'
                    } elseif ($statusCode -ge 500) {
                        $result.Status = 'ERROR'
                        $result.Detail = "Server error ($statusCode)"
                    } elseif ($statusCode -eq 0) {
                        $result.Status = 'ERROR'
                        $result.Detail = 'Connection failed'
                    } else {
                        $result.Status = 'POSSIBLE'
                        $result.Detail = "HTTP $statusCode"
                    }
                } elseif ($sd.Site.ErrorType -eq 'Response-Url' -and $sd.Site.ErrorResponse) {
                    try {
                        if ($_.Exception.Response -and $_.Exception.Response.ResponseUri) {
                            $finalUrl = $_.Exception.Response.ResponseUri.AbsoluteUri
                            if ($finalUrl -eq $sd.Site.ErrorResponse) {
                                $result.Status = 'NOT FOUND'
                                $result.Detail = 'Redirected to error page'
                            } else {
                                $result.Status = 'POSSIBLE'
                                $result.Detail = 'Redirected elsewhere'
                            }
                        } else {
                            $result.Status = 'ERROR'
                            $result.Detail = 'No redirect info'
                        }
                    } catch {
                        $result.Status = 'ERROR'
                        $result.Detail = 'Redirect check failed'
                    }
                } elseif ($statusCode -eq 404) {
                    $result.Status = 'NOT FOUND'
                    $result.Detail = 'HTTP 404'
                } elseif ($statusCode -eq 200) {
                    $result.Status = 'FOUND'
                    $result.Detail = 'HTTP 200'
                } else {
                    $result.Status = 'ERROR'
                    $msg = if ($_.Exception -and $_.Exception.Message) { $_.Exception.Message } else { 'Unknown error' }
                    $result.Detail = $msg.Substring(0, [Math]::Min(80, $msg.Length))
                }
            }

            return $result
        } -ThrottleLimit $Threads
    } else {
        # Windows PowerShell 5.1 fallback: use runspaces for parallelism
        $batchResults = & {
            $runspacePool = [runspacefactory]::CreateRunspacePool(1, $Threads)
            $runspacePool.Open()
            $powershells = @()
            $handles = @()

            foreach ($sd in $batch) {
                $ps = [powershell]::Create()
                $ps.RunspacePool = $runspacePool
                $null = $ps.AddScript({
                    param($sd, $timeout, $proxy, $proxyCreds)
                    if ([string]::IsNullOrWhiteSpace($sd.CleanUsername)) { return $null }

                    $checkUrl = if ($sd.Site.ScrapableUrl) {
                        $sd.Site.ScrapableUrl.Replace('{}', $sd.CleanUsername)
                    } else {
                        $sd.Site.UrlTemplate.Replace('{}', $sd.CleanUsername)
                    }

                    $result = [PSCustomObject]@{
                        Name     = $sd.Site.Name
                        Category = $sd.Site.Category
                        Url      = $sd.Site.UrlTemplate.Replace('{}', $sd.CleanUsername)
                        Status   = 'Unknown'
                        Detail   = ''
                        Duration = 0
                    }

                    $sw = [System.Diagnostics.Stopwatch]::StartNew()

                    try {
                        $iwrParams = @{
                            Uri = $checkUrl
                            Method = 'Get'
                            TimeoutSec = $timeout
                            UseBasicParsing = $true
                            ErrorAction = 'Stop'
                            Headers = @{ 'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36' }
                        }
                        if ($proxy) { $iwrParams.Proxy = $proxy }
                        if ($proxyCreds) { $iwrParams.ProxyCredential = $proxyCreds }
                        $response = Invoke-WebRequest @iwrParams

                        $sw.Stop()
                        $result.Duration = [Math]::Round($sw.Elapsed.TotalMilliseconds, 0)
                        if ($response.BaseResponse -and $response.BaseResponse.ResponseUri) {
                            $finalUrl = $response.BaseResponse.ResponseUri.AbsoluteUri
                        } else {
                            $finalUrl = $checkUrl
                        }

                        if ($sd.Site.ErrorType -eq 'Response-Url' -and $sd.Site.ErrorResponse) {
                            if ($finalUrl -eq $sd.Site.ErrorResponse) {
                                $result.Status = 'NOT FOUND'
                                $result.Detail = 'Redirected to error page'
                                return $result
                            }
                        }

                        if ($sd.Site.ErrorType -eq 'Message' -and $sd.Site.ErrorText) {
                            if ($response.Content.IndexOf($sd.Site.ErrorText, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                                $result.Status = 'NOT FOUND'
                                $result.Detail = 'Error text matched'
                                return $result
                            }
                        }

                        if ($response.StatusCode -eq 200) {
                            $result.Status = 'FOUND'
                        } elseif ($response.StatusCode -eq 404) {
                            $result.Status = 'NOT FOUND'
                        } else {
                            $result.Status = 'POSSIBLE'
                            $result.Detail = "HTTP $($response.StatusCode)"
                        }
                    } catch {
                        $sw.Stop()
                        $result.Duration = [Math]::Round($sw.Elapsed.TotalMilliseconds, 0)

                        $statusCode = 0
                        if ($null -ne $_.Exception -and $null -ne $_.Exception.Response) {
                            try { $statusCode = [int]$_.Exception.Response.StatusCode } catch { }
                        }

                        if ($sd.Site.ErrorType -eq 'Status-Code') {
                            if ($statusCode -eq 404 -or $statusCode -eq 410) {
                                $result.Status = 'NOT FOUND'
                                $result.Detail = 'HTTP 404'
                            } elseif ($statusCode -eq 403 -or $statusCode -eq 401) {
                                $result.Status = 'POSSIBLE'
                                $result.Detail = "HTTP $statusCode (protected)"
                            } elseif ($statusCode -eq 200) {
                                $result.Status = 'FOUND'
                                $result.Detail = 'HTTP 200'
                            } elseif ($statusCode -ge 500) {
                                $result.Status = 'ERROR'
                                $result.Detail = "Server error ($statusCode)"
                            } elseif ($statusCode -eq 0) {
                                $result.Status = 'ERROR'
                                $result.Detail = 'Connection failed'
                            } else {
                                $result.Status = 'POSSIBLE'
                                $result.Detail = "HTTP $statusCode"
                            }
                        } elseif ($sd.Site.ErrorType -eq 'Response-Url' -and $sd.Site.ErrorResponse) {
                            try {
                                if ($_.Exception.Response -and $_.Exception.Response.ResponseUri) {
                                    $finalUrl = $_.Exception.Response.ResponseUri.AbsoluteUri
                                    if ($finalUrl -eq $sd.Site.ErrorResponse) {
                                        $result.Status = 'NOT FOUND'
                                        $result.Detail = 'Redirected to error page'
                                    } else {
                                        $result.Status = 'POSSIBLE'
                                        $result.Detail = 'Redirected elsewhere'
                                    }
                                } else {
                                    $result.Status = 'ERROR'
                                    $result.Detail = 'No redirect info'
                                }
                            } catch {
                                $result.Status = 'ERROR'
                                $result.Detail = 'Redirect check failed'
                            }
                        } elseif ($statusCode -eq 404) {
                            $result.Status = 'NOT FOUND'
                            $result.Detail = 'HTTP 404'
                        } elseif ($statusCode -eq 200) {
                            $result.Status = 'FOUND'
                            $result.Detail = 'HTTP 200'
                        } else {
                            $result.Status = 'ERROR'
                            $msg = if ($_.Exception -and $_.Exception.Message) { $_.Exception.Message } else { 'Unknown error' }
                            $result.Detail = $msg.Substring(0, [Math]::Min(80, $msg.Length))
                        }
                    }

                    return $result
                }).AddArgument($sd).AddArgument($Timeout).AddArgument($Proxy).AddArgument($ProxyCredentials)
                $powershells += $ps
                $handles += $ps.BeginInvoke()
            }

            $results = for ($idx = 0; $idx -lt $handles.Count; $idx++) {
                try {
                    $powershells[$idx].EndInvoke($handles[$idx])
                } catch { $null }
            }

            $runspacePool.Close()
            $runspacePool.Dispose()
            foreach ($ps in $powershells) { $ps.Dispose() }
            $results
        }
    }

    foreach ($r in $batchResults) {
        if ($null -ne $r) {
            $allResults.Add($r)
            if ($r.Status -eq 'FOUND') { $foundLive++ }
        }
    }

    $completed = [Math]::Min($batchEnd + 1, $total)
    $pct = if ($total -gt 0) { [Math]::Floor($completed * 100 / $total) } else { 100 }
    $filled = [Math]::Floor($pct * 40 / 100)
    $empty = 40 - $filled
    $elapsedSec = [Math]::Round($stopwatch.Elapsed.TotalSeconds, 1)

    Write-Host "`r  [" -NoNewline -ForegroundColor DarkGray
    Write-Host ('#' * $filled) -NoNewline -ForegroundColor Cyan
    Write-Host ('.' * $empty) -NoNewline -ForegroundColor DarkGray
    Write-Host "] " -NoNewline -ForegroundColor DarkGray
    Write-Host "$pct%" -NoNewline -ForegroundColor White
    Write-Host " | $completed/$total" -NoNewline -ForegroundColor DarkGray
    Write-Host " | Found: " -NoNewline -ForegroundColor DarkGray
    Write-Host "$foundLive" -NoNewline -ForegroundColor Green
    Write-Host " | ${elapsedSec}s" -NoNewline -ForegroundColor DarkGray
}

Write-Host ''
Write-Host ''

$stopwatch.Stop()
$elapsed = [Math]::Round($stopwatch.Elapsed.TotalSeconds, 1)

# Sort: FOUND > POSSIBLE > NOT FOUND > ERROR
$sortedResults = @($allResults | Sort-Object {
    switch ($_.Status) {
        'FOUND'     { 0 }
        'POSSIBLE'  { 1 }
        'NOT FOUND' { 2 }
        'ERROR'     { 3 }
        default     { 4 }
    }
})

Write-Animated "  [$CHECKMARK] Scan complete in ${elapsed}s!" -Color Green
Write-Host ''

# Display results
Show-Results -Results $sortedResults -Username $Username

# Export
if ($ExportCSV) {
    Export-CSVReport -Results $sortedResults -Path $ExportCSV
}
if ($ExportHTML) {
    Export-HTMLReport -Results $sortedResults -Username $Username -Path $ExportHTML
}
if ($ExportJSON) {
    Export-JSONReport -Results $sortedResults -Username $Username -Path $ExportJSON -TotalSites $sites.Count -ScanTime $elapsed
}
if ($ExportTXT) {
    Export-TXTReport -Results $sortedResults -Username $Username -Path $ExportTXT
}

# Footer
Write-Host "  $DOUBLELINE" -ForegroundColor DarkGray
Write-Host '  OSINT Username Research Tool v1.0' -ForegroundColor DarkGray
Write-Host "  $(Get-Date)" -ForegroundColor DarkGray
Write-Host "  $DOUBLELINE" -ForegroundColor DarkGray
Write-Host ''
