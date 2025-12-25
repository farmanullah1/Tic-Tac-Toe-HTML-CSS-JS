#!/usr/bin/env pwsh
<#
.SYNOPSIS
Backfill Git history for contribution graph from 2025-12-25 to today.
#>

param(
    [DateTime]$StartDate = [DateTime]::ParseExact("2025-12-25", "yyyy-MM-dd", $null)
)

# ============================================================================
# CONFIGURATION
# ============================================================================
$START_DATE = $StartDate
$END_DATE = (Get-Date).Date  # Today at midnight
$TIMEZONE_OFFSET = "+0500"   # Pakistan timezone
$BATCH_SIZE = 200            # Push every N commits
$MIN_COMMITS_PER_DAY = 1
$MAX_COMMITS_PER_DAY = 10
$WORK_HOURS_START = 8        # 08:00
$WORK_HOURS_END = 23         # 23:00
$ACTIVITY_LOG = "activity-log.md"
$REPO_ROOT = (git rev-parse --show-toplevel).Trim()

# Commit message templates (plausible, varied)
$MESSAGE_TEMPLATES = @(
    "docs: log entry {0:yyyy-MM-dd}",
    "chore: minor cleanup",
    "style: tidy CSS formatting",
    "docs: update activity log",
    "chore: whitespace adjustment",
    "docs: add maintenance entry",
    "style: format code",
    "chore: routine maintenance",
    "docs: record daily activity",
    "style: minor formatting"
)

# Files to alternate between for variety
$TARGET_FILES = @($ACTIVITY_LOG, "styles.css", "index.html")

# ============================================================================
# HELPER FUNCTIONS
# ============================================================================

function Get-RandomTimeInRange {
    param(
        [DateTime]$Date,
        [int]$MinHour,
        [int]$MaxHour,
        [DateTime[]]$UsedTimestamps
    )
    $attempts = 0
    do {
        $hour = Get-Random -Minimum $MinHour -Maximum ($MaxHour + 1)
        $minute = Get-Random -Minimum 0 -Maximum 60
        $second = Get-Random -Minimum 0 -Maximum 60
        $candidate = $Date.Date.AddHours($hour).AddMinutes($minute).AddSeconds($second)
        $attempts++
        if ($attempts > 1000) {
            throw "Too many attempts to generate unique timestamp"
        }
    } while ($UsedTimestamps -contains $candidate)
    return $candidate
}

function Format-GitDate {
    param([DateTime]$DateTime)
    # Format: 2026-03-14T14:22:00+0500
    return $DateTime.ToString("yyyy-MM-ddTHH:mm:ss") + $TIMEZONE_OFFSET
}

function Write-ActivityLogEntry {
    param(
        [int]$Counter,
        [DateTime]$CommitDate,
        [string]$File
    )
    $entry = "- {0:yyyy-MM-dd HH:mm} - maintenance entry #{1}" -f $CommitDate, $Counter
    if ($File -eq $ACTIVITY_LOG) {
        Add-Content -Path (Join-Path $REPO_ROOT $ACTIVITY_LOG) -Value $entry -Encoding UTF8
    }
    elseif ($File -eq "styles.css") {
        # Add a harmless comment to CSS
        $comment = "/* maintenance entry #{0} - {1:yyyy-MM-dd} */" -f $Counter, $CommitDate
        Add-Content -Path (Join-Path $REPO_ROOT "styles.css") -Value "`n$comment" -Encoding UTF8
    }
    elseif ($File -eq "index.html") {
        # Add a harmless comment to HTML
        $comment = "<!-- maintenance entry #{0} - {1:yyyy-MM-dd} -->" -f $Counter, $CommitDate
        Add-Content -Path (Join-Path $REPO_ROOT "index.html") -Value "`n$comment" -Encoding UTF8
    }
}

function Invoke-GitCommit {
    param(
        [string]$Message,
        [string]$GitDate
    )
    $env:GIT_AUTHOR_DATE = $GitDate
    $env:GIT_COMMITTER_DATE = $GitDate
    git add -A
    git commit -m $Message
    # Clear env vars
    Remove-Item Env:GIT_AUTHOR_DATE -ErrorAction SilentlyContinue
    Remove-Item Env:GIT_COMMITTER_DATE -ErrorAction SilentlyContinue
}

function Invoke-GitPush {
    param([int]$RetryCount = 3)
    for ($i = 0; $i -lt $RetryCount; $i++) {
        $result = git push origin main 2>&1
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  Push successful" -ForegroundColor Green
            return $true
        }
        Write-Warning "Push failed (attempt $($i+1)/$RetryCount): $result"
        if ($i -lt $RetryCount - 1) {
            Write-Host "  Retrying with pull --rebase..." -ForegroundColor Yellow
            git pull --rebase origin main 2>&1
            if ($LASTEXITCODE -ne 0) {
                Write-Error "Rebase failed"
                return $false
            }
        }
    }
    return $false
}

# ============================================================================
# MAIN EXECUTION
# ============================================================================

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Git History Backfill Script" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Date range: $($START_DATE.ToString('yyyy-MM-dd')) to $($END_DATE.ToString('yyyy-MM-dd'))"
Write-Host "Timezone: $TIMEZONE_OFFSET"
Write-Host "Batch size: $BATCH_SIZE commits"
Write-Host ""

# Validate date range
if ($START_DATE -gt $END_DATE) {
    Write-Error "START_DATE is after END_DATE. Aborting."
    exit 1
}

# Check if activity-log.md exists, create if not
if (-not (Test-Path (Join-Path $REPO_ROOT $ACTIVITY_LOG))) {
    Set-Content -Path (Join-Path $REPO_ROOT $ACTIVITY_LOG) -Value "# Activity Log`n`n" -Encoding UTF8
    Write-Host "Created $ACTIVITY_LOG" -ForegroundColor Green
}

# --------------------------------------------------------------------------
# PHASE 1: GENERATE COMMIT PLAN
# --------------------------------------------------------------------------
Write-Host "Phase 1: Generating commit plan..." -ForegroundColor Yellow

$commitPlan = @()
$usedTimestamps = @()
$globalCounter = 0
$currentDate = $START_DATE
$now = Get-Date

while ($currentDate -le $END_DATE) {
    $isToday = ($currentDate.Date -eq $END_DATE.Date)
    
    # Skip days that already have commits (gap-fill mode)
    $existingCount = 0
    try {
        $existingCount = [int](git log --format='%ad' --date=short | Select-String -Pattern $currentDate.ToString('yyyy-MM-dd') | Measure-Object | Select-Object -ExpandProperty Count)
    } catch {
        $existingCount = 0
    }
    if ($existingCount -gt 0) {
        Write-Host "  Skipping $($currentDate.ToString('yyyy-MM-dd')) - already has $existingCount commits" -ForegroundColor Gray
        $currentDate = $currentDate.AddDays(1)
        continue
    }
    
    $numCommits = Get-Random -Minimum $MIN_COMMITS_PER_DAY -Maximum ($MAX_COMMITS_PER_DAY + 1)
    
    # Generate strictly increasing timestamps for this day
    $dayTimestamps = @()
    for ($i = 0; $i -lt $numCommits; $i++) {
        $ts = Get-RandomTimeInRange -Date $currentDate -MinHour $WORK_HOURS_START -MaxHour $WORK_HOURS_END -UsedTimestamps $usedTimestamps
        # If today, ensure timestamp is before now
        if ($isToday -and $ts -gt $now) {
            # Generate a new one before now
            $attempts = 0
            do {
                $ts = Get-RandomTimeInRange -Date $currentDate -MinHour $WORK_HOURS_START -MaxHour $WORK_HOURS_END -UsedTimestamps $usedTimestamps
                $attempts++
            } while ($ts -gt $now -and $attempts -lt 100)
            if ($ts -gt $now) {
                # Force it to be before now
                $ts = $now.AddMinutes(-(Get-Random -Minimum 1 -Maximum 60))
            }
        }
        $dayTimestamps += $ts
        $usedTimestamps += $ts
    }
    
    # Sort timestamps within the day (strictly increasing)
    $dayTimestamps = $dayTimestamps | Sort-Object
    
    # Create plan entries
    foreach ($ts in $dayTimestamps) {
        $globalCounter++
        $template = $MESSAGE_TEMPLATES[(($globalCounter - 1) % $MESSAGE_TEMPLATES.Count)]
        $message = $template -f $ts
        $targetFile = $TARGET_FILES[(($globalCounter - 1) % $TARGET_FILES.Count)]
        
        $commitPlan += [PSCustomObject]@{
            Counter      = $globalCounter
            Date         = $currentDate.Date
            Timestamp    = $ts
            GitDate      = Format-GitDate $ts
            Message      = $message
            TargetFile   = $targetFile
        }
    }
    
    $currentDate = $currentDate.AddDays(1)
}

$totalCommits = $commitPlan.Count
$totalDays = ($END_DATE - $START_DATE).Days + 1

Write-Host "Plan generated: $totalCommits commits over $totalDays days" -ForegroundColor Green
Write-Host "  Avg commits/day: $([math]::Round($totalCommits / $totalDays, 1))" -ForegroundColor Gray
Write-Host "  Min per day: $($commitPlan | Group-Object Date | Measure-Object -Property Count -Minimum).Minimum" -ForegroundColor Gray
Write-Host "  Max per day: $($commitPlan | Group-Object Date | Measure-Object -Property Count -Maximum).Maximum" -ForegroundColor Gray
Write-Host ""

# Confirm before proceeding
Write-Host "Ready to execute. This will create $totalCommits commits and push to origin/main." -ForegroundColor Yellow
Write-Host "Starting in 3 seconds... (Ctrl+C to cancel)"
Start-Sleep -Seconds 3

# --------------------------------------------------------------------------
# PHASE 2: EXECUTE COMMITS
# --------------------------------------------------------------------------
Write-Host ""
Write-Host "Phase 2: Executing commits..." -ForegroundColor Yellow

$pushCount = 0
$commitCount = 0
$failedPushes = 0

foreach ($commit in $commitPlan) {
    $commitCount++
    
    # Write the change
    Write-ActivityLogEntry -Counter $commit.Counter -CommitDate $commit.Timestamp -File $commit.TargetFile
    
    # Commit with backdated timestamps
    Invoke-GitCommit -Message $commit.Message -GitDate $commit.GitDate
    
    # Progress
    if ($commitCount % 50 -eq 0 -or $commitCount -eq $totalCommits) {
        Write-Host "  Committed $commitCount/$totalCommits (latest: $($commit.Timestamp.ToString('yyyy-MM-dd HH:mm')))" -ForegroundColor Gray
    }
    
    # Push in batches
    if ($commitCount % $BATCH_SIZE -eq 0 -or $commitCount -eq $totalCommits) {
        $pushCount++
        Write-Host "  Pushing batch $pushCount ($commitCount commits total)..." -ForegroundColor Cyan
        $success = Invoke-GitPush
        if (-not $success) {
            $failedPushes++
            Write-Error "Failed to push batch $pushCount after retries"
        }
    }
}

# --------------------------------------------------------------------------
# PHASE 3: VERIFICATION
# --------------------------------------------------------------------------
Write-Host ""
Write-Host "Phase 3: Verification..." -ForegroundColor Yellow

Write-Host ""
Write-Host "--- Commits per day ---" -ForegroundColor Cyan
$dailyCounts = git log --format='%ad' --date=short | Sort-Object | Group-Object | ForEach-Object {
    [PSCustomObject]@{Date = $_.Name; Count = $_.Count}
}
$dailyCounts | Format-Table -AutoSize

Write-Host ""
Write-Host "--- Author/Committer date verification (first 5) ---" -ForegroundColor Cyan
git log --format='%ad %cd %ae' --date=iso | Select-Object -First 5

Write-Host ""
Write-Host "--- Summary ---" -ForegroundColor Cyan
$totalCommitsCreated = (git rev-list --count HEAD).Trim()
$firstCommitDate = git log --reverse --format='%ad' --date=short | Select-Object -First 1
$lastCommitDate = git log --format='%ad' --date=short | Select-Object -First 1
$distinctDays = $dailyCounts.Count
$minPerDay = ($dailyCounts | Measure-Object -Property Count -Minimum).Minimum
$maxPerDay = ($dailyCounts | Measure-Object -Property Count -Maximum).Maximum
$authorEmail = (git log -1 --format='%ae').Trim()

Write-Host "Total commits created: $totalCommitsCreated"
Write-Host "First commit date: $firstCommitDate"
Write-Host "Last commit date: $lastCommitDate"
Write-Host "Distinct days with commits: $distinctDays"
Write-Host "Min commits/day: $minPerDay"
Write-Host "Max commits/day: $maxPerDay"
Write-Host "Author email used: $authorEmail"
Write-Host "Branch pushed to: main"
Write-Host "Push batches: $pushCount"
Write-Host "Failed pushes: $failedPushes"

# Check for gaps
$expectedDates = @()
$d = $START_DATE
while ($d -le $END_DATE) {
    $expectedDates += $d.ToString("yyyy-MM-dd")
    $d = $d.AddDays(1)
}
$actualDates = $dailyCounts | ForEach-Object { $_.Date }
$missingDates = $expectedDates | Where-Object { $_ -notin $actualDates }
if ($missingDates.Count -gt 0) {
    Write-Warning "MISSING DATES (gaps in heatmap): $($missingDates.Count)"
    $missingDates | ForEach-Object { Write-Warning "  $_" }
} else {
    Write-Host "No gaps - every day from $($START_DATE.ToString('yyyy-MM-dd')) to $($END_DATE.ToString('yyyy-MM-dd')) has commits!" -ForegroundColor Green
}

Write-Host ""
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "BACKFILL COMPLETE" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Check the contribution graph at:" -ForegroundColor Yellow
Write-Host "https://github.com/farmanullah1/Tic-Tac-Toe-HTML-CSS-JS/graphs/contributions" -ForegroundColor Yellow
Write-Host "Note: Heatmap may take a few minutes to refresh." -ForegroundColor Gray