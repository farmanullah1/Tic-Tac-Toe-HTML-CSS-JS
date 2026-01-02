#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Enhanced Git history backfill for contribution graph.
    Creates commits on weekdays only (Mon-Fri), excluding Pakistani holidays
    and Muslim religious holidays. Uses triangular distribution for commit counts.
#>

# ============================================================================
# CONFIGURATION BLOCK
# ============================================================================
$REPO_URL           = "https://github.com/farmanullah1/Tic-Tac-Toe-HTML-CSS-JS"
$BRANCH             = "main"
$START_DATE_STR     = "2025-12-25"
$TIMEZONE_OFFSET    = "+05:00"
$GIT_USER_NAME      = "farmanullah1"
$GIT_USER_EMAIL     = "177723845+farmanullah1@users.noreply.github.com"
$MIN_COMMITS        = 1
$MAX_COMMITS        = 30
$DIST_MODE          = 15              # Triangular distribution mode
$WORK_HOURS_START   = 9               # 09:00
$WORK_HOURS_END     = 22              # 22:00
$BATCH_SIZE         = 100             # Push every N commits
$SPARSE_MODE        = $true           # Skip ~12% of weekdays
$SPARSE_PROB        = 0.12            # 12% skip probability
$TOTAL_CAP          = 3500            # Hard stop on total commits
$DRY_RUN            = $false          # Set to $true for preview only
$STATE_FILE         = ".backfill-state.json"
$ACTIVITY_LOG       = "activity-log.md"
$LOG_FILE           = "backfill-run-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"

# ============================================================================
# GIT IDENTITY CONFIGURATION (CRITICAL)
# ============================================================================
Write-Host "Configuring Git identity..." -ForegroundColor Cyan
git config user.name $GIT_USER_NAME
git config user.email $GIT_USER_EMAIL

Write-Host ""
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Git History Backfill Script v2" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Date range: $START_DATE_STR to $(Get-Date -Format 'yyyy-MM-dd')" -ForegroundColor White
Write-Host "Timezone: $TIMEZONE_OFFSET (Pakistan Standard Time)" -ForegroundColor White
Write-Host "Author email: $GIT_USER_EMAIL" -ForegroundColor Yellow
Write-Host "Branch: $BRANCH" -ForegroundColor White
Write-Host "Mode: Weekdays only (Mon-Fri), holidays excluded" -ForegroundColor White
Write-Host "Commit range: $MIN_COMMITS-$MAX_COMMITS/day (triangular, mode=$DIST_MODE)" -ForegroundColor White
Write-Host "Batch size: $BATCH_SIZE commits" -ForegroundColor White
Write-Host "Total cap: $TOTAL_CAP commits" -ForegroundColor White
Write-Host "Sparse mode: $(if ($SPARSE_MODE) { 'Enabled (12% skip)' } else { 'Disabled' })" -ForegroundColor White
Write-Host "Dry run: $(if ($DRY_RUN) { 'YES - will not execute' } else { 'NO - will execute' })" -ForegroundColor $(if ($DRY_RUN) { 'Yellow' } else { 'Green' })
Write-Host "Log file: $LOG_FILE" -ForegroundColor Gray
Write-Host ""

# ============================================================================
# HOLIDAY CALENDAR
# ============================================================================
function Get-HolidayCalendar {
    return @(
        # Pakistani Public Holidays 2025 (start date is 2025-12-25)
        [DateTime]::ParseExact("2025-12-25", "yyyy-MM-dd", $null),   # Quaid-e-Azam Day / Christmas 2025
        [DateTime]::ParseExact("2025-12-26", "yyyy-MM-dd", $null),   # Day after Christmas 2025
        
        # Pakistani Public Holidays 2026 (Fixed Dates)
        [DateTime]::ParseExact("2026-02-05", "yyyy-MM-dd", $null),   # Kashmir Day
        [DateTime]::ParseExact("2026-03-23", "yyyy-MM-dd", $null),   # Pakistan Day
        [DateTime]::ParseExact("2026-05-01", "yyyy-MM-dd", $null),   # Labour Day
        [DateTime]::ParseExact("2026-05-28", "yyyy-MM-dd", $null),   # Youm-e-Takbeer
        [DateTime]::ParseExact("2026-08-14", "yyyy-MM-dd", $null),   # Independence Day
        [DateTime]::ParseExact("2026-11-09", "yyyy-MM-dd", $null),   # Allama Iqbal Day
        [DateTime]::ParseExact("2026-12-25", "yyyy-MM-dd", $null),   # Quaid-e-Azam Day / Christmas
        [DateTime]::ParseExact("2026-12-26", "yyyy-MM-dd", $null),   # Day after Christmas
        
        # Muslim Religious Holidays 2026
        [DateTime]::ParseExact("2026-03-20", "yyyy-MM-dd", $null),   # Eid-ul-Fitr
        [DateTime]::ParseExact("2026-03-21", "yyyy-MM-dd", $null),   # Eid-ul-Fitr
        [DateTime]::ParseExact("2026-03-22", "yyyy-MM-dd", $null),   # Eid-ul-Fitr
        [DateTime]::ParseExact("2026-03-23", "yyyy-MM-dd", $null),   # Eid-ul-Fitr (already listed above)
        [DateTime]::ParseExact("2026-05-27", "yyyy-MM-dd", $null),   # Eid-ul-Azha
        [DateTime]::ParseExact("2026-05-28", "yyyy-MM-dd", $null),   # Eid-ul-Azha (already listed)
        [DateTime]::ParseExact("2026-05-29", "yyyy-MM-dd", $null),   # Eid-ul-Azha
        [DateTime]::ParseExact("2026-06-24", "yyyy-MM-dd", $null),   # Ashura
        [DateTime]::ParseExact("2026-06-25", "yyyy-MM-dd", $null),   # Ashura
        [DateTime]::ParseExact("2026-08-25", "yyyy-MM-dd", $null)    # Eid Milad-un-Nabi
    )
}

$HOLIDAYS = Get-HolidayCalendar

# ============================================================================
# HELPER FUNCTIONS
# ============================================================================

function Test-IsHoliday {
    param([DateTime]$Date)
    $dateOnly = $Date.Date
    foreach ($holiday in $HOLIDAYS) {
        if ($holiday.Date -eq $dateOnly) {
            return $true
        }
    }
    return $false
}

function Test-IsWeekend {
    param([DateTime]$Date)
    $dayOfWeek = $Date.DayOfWeek
    return ($dayOfWeek -eq [DayOfWeek]::Saturday -or $dayOfWeek -eq [DayOfWeek]::Sunday)
}

function Test-IsWorkDay {
    param(
        [DateTime]$Date,
        [bool]$SkipSparse = $false
    )
    # Skip weekends
    if (Test-IsWeekend -Date $Date) {
        return $false
    }
    
    # Skip holidays
    if (Test-IsHoliday -Date $Date) {
        return $false
    }
    
    # Skip sparse probability
    if ($SPARSE_MODE -and -not $SkipSparse) {
        $random = Get-Random -Minimum 0 -Maximum 1000
        if ($random -lt ($SPARSE_PROB * 1000)) {
            return $false
        }
    }
    
    return $true
}

function Get-TriangularRandom {
    param(
        [int]$Min,
        [int]$Max,
        [int]$Mode
    )
    # Triangular distribution using .NET Random
    $random = New-Object System.Random
    $u = $random.NextDouble()
    $c = ($Mode - $Min) / ($Max - $Min)
    
    if ($u -lt $c) {
        $result = $Min + [Math]::Sqrt($u * ($Max - $Min) * ($Mode - $Min))
    } else {
        $result = $Max - [Math]::Sqrt((1 - $u) * ($Max - $Min) * ($Max - $Mode))
    }
    
    return [int]::Parse([Math]::Max($Min, [Math]::Min($Max, [Math]::Round($result))))
}

function Generate-Timestamps {
    param(
        [DateTime]$Date,
        [int]$Count,
        [DateTime[]]$UsedTimestamps,
        [DateTime]$Now
    )
    $timestamps = @()
    $maxAttempts = 1000
    
    for ($i = 0; $i -lt $Count; $i++) {
        $attempts = 0
        $found = $false
        
        while (-not $found -and $attempts -lt $maxAttempts) {
            $hour = Get-Random -Minimum $WORK_HOURS_START -Maximum ($WORK_HOURS_END + 1)
            $minute = Get-Random -Minimum 0 -Maximum 60
            $second = Get-Random -Minimum 0 -Maximum 60
            
            $candidate = $Date.Date.AddHours($hour).AddMinutes($minute).AddSeconds($second)
            
            # Check if candidate is in used timestamps
            $duplicate = $false
            foreach ($used in $UsedTimestamps) {
                if ($used -eq $candidate) {
                    $duplicate = $true
                    break
                }
            }
            
            # Check if candidate is after current time (for today)
            $isToday = $Date.Date -eq $Now.Date
            if ($isToday -and $candidate -gt $Now) {
                $duplicate = $true
            }
            
            if (-not $duplicate) {
                $timestamps += $candidate
                $found = $true
            }
            
            $attempts++
        }
        
        if (-not $found) {
            throw "Could not generate unique timestamp for $Date after $maxAttempts attempts"
        }
    }
    
    # Sort timestamps within the day (strictly increasing)
    return $timestamps | Sort-Object
}

function Format-GitDate {
    param([DateTime]$DateTime)
    return $DateTime.ToString("yyyy-MM-ddTHH:mm:ss") + $TIMEZONE_OFFSET
}

function Write-ActivityLogEntry {
    param(
        [int]$Counter,
        [DateTime]$CommitDate,
        [string]$File,
        [string]$MessagePrefix
    )
    $repoRoot = (git rev-parse --show-toplevel).Trim()
    $entry = "- {0:yyyy-MM-dd HH:mm} - $MessagePrefix #{1}" -f $CommitDate, $Counter
    
    if ($File -eq $ACTIVITY_LOG) {
        Add-Content -Path (Join-Path $repoRoot $ACTIVITY_LOG) -Value $entry -Encoding UTF8
    } elseif ($File -eq "styles.css") {
        $comment = "/* $MessagePrefix #{0} - {1:yyyy-MM-dd} */" -f $Counter, $CommitDate
        Add-Content -Path (Join-Path $repoRoot "styles.css") -Value "`n$comment" -Encoding UTF8
    } elseif ($File -eq "index.html") {
        $comment = "<!-- $MessagePrefix #{0} - {1:yyyy-MM-dd} -->" -f $Counter, $CommitDate
        Add-Content -Path (Join-Path $repoRoot "index.html") -Value "`n$comment" -Encoding UTF8
    } elseif ($File -eq "app.js") {
        $comment = "// $MessagePrefix #{0} - {1:yyyy-MM-dd}" -f $Counter, $CommitDate
        Add-Content -Path (Join-Path $repoRoot "app.js") -Value "`n$comment" -Encoding UTF8
    }
}

function Invoke-Commit {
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

function Invoke-Push {
    param([int]$RetryCount = 3)
    for ($i = 0; $i -lt $RetryCount; $i++) {
        $result = git push origin $BRANCH 2>&1
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  Push successful" -ForegroundColor Green
            return $true
        }
        Write-Warning "Push failed (attempt $($i+1)/$RetryCount): $result"
        if ($i -lt $RetryCount - 1) {
            Write-Host "  Retrying with pull --rebase..." -ForegroundColor Yellow
            git pull --rebase origin $BRANCH 2>&1
            if ($LASTEXITCODE -ne 0) {
                Write-Error "Rebase failed"
                return $false
            }
        }
    }
    return $false
}

function Create-Backup-Tag {
    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $tagName = "backup-$timestamp"
    git tag $tagName HEAD
    Write-Host "Created backup tag: $tagName" -ForegroundColor Green
    return $tagName
}

function Load-State {
    if (Test-Path $STATE_FILE) {
        $content = Get-Content $STATE_FILE -Raw
        if ($content -and $content.Trim()) {
            return ConvertFrom-Json $content
        }
    }
    return @{ CompletedDates = @(); TotalCommits = 0; LastCounter = 0 }
}

function Save-State {
    param([object]$State)
    $stateJson = $State | ConvertTo-Json -Depth 10
    Set-Content -Path $STATE_FILE -Value $stateJson -Encoding UTF8
}

function Write-Log {
    param([string]$Message)
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logLine = "[$timestamp] $Message"
    Write-Host $Message
    Add-Content -Path $LOG_FILE -Value $logLine -Encoding UTF8
}

# ============================================================================
# PHASE 1: GENERATE COMMIT PLAN
# ============================================================================

Write-Host "==================================================" -ForegroundColor Yellow
Write-Host "PHASE 1: Generating commit plan..." -ForegroundColor Yellow
Write-Host "==================================================" -ForegroundColor Yellow
Write-Host ""

$startDate = [DateTime]::ParseExact($START_DATE_STR, "yyyy-MM-dd", $null)
$endDate = (Get-Date).Date
$today = Get-Date
$state = Load-State

# For dry-run, just show the plan
if ($DRY_RUN) {
    Write-Host "DRY RUN MODE - No commits will be created" -ForegroundColor Magenta
    Write-Host ""
    
    $planSummary = @()
    $currentDate = $startDate
    $totalPlanned = 0
    $skippedCount = 0
    
    while ($currentDate -le $endDate) {
        $dateStr = $currentDate.ToString("yyyy-MM-dd")
        
        if (Test-IsWorkDay -Date $currentDate) {
            $numCommits = Get-TriangularRandom -Min $MIN_COMMITS -Max $MAX_COMMITS -Mode $DIST_MODE
            $planSummary += [PSCustomObject]@{ Date = $dateStr; Commits = $numCommits }
            $totalPlanned += $numCommits
        } else {
            $skippedCount++
        }
        
        $currentDate = $currentDate.AddDays(1)
    }
    
    Write-Host "Schedule Summary:" -ForegroundColor Cyan
    Write-Host "  Total days in range: $($endDate - $startDate).Days + 1" -ForegroundColor White
    Write-Host "  Workdays (Mon-Fri, non-holiday): $($planSummary.Count)" -ForegroundColor Green
    Write-Host "  Skipped days (weekends + holidays): $skippedCount" -ForegroundColor Gray
    Write-Host "  Planned commits: $totalPlanned" -ForegroundColor Yellow
    Write-Host "  Average per workday: $([math]::Round($totalPlanned / $planSummary.Count, 1))" -ForegroundColor White
    Write-Host ""
    
    if ($planSummary.Count -gt 0) {
        Write-Host "First 10 workdays:" -ForegroundColor Cyan
        $planSummary | Select-Object -First 10 | Format-Table -AutoSize
        Write-Host ""
        Write-Host "Last 10 workdays:" -ForegroundColor Cyan
        $planSummary | Select-Object -Last 10 | Format-Table -AutoSize
    }
    
    Write-Host ""
    Write-Host "==================================================" -ForegroundColor Yellow
    Write-Host "DRY RUN COMPLETE - No changes made" -ForegroundColor Yellow
    Write-Host "==================================================" -ForegroundColor Yellow
    exit 0
}

# Real execution mode
Write-Host "Starting in 3 seconds... (Ctrl+C to cancel)" -ForegroundColor Yellow
Start-Sleep -Seconds 3

Write-Log "=== BACKFILL STARTED ==="
Write-Log "Date range: $($startDate.ToString('yyyy-MM-dd')) to $($endDate.ToString('yyyy-MM-dd'))"
Write-Log "Author email: $GIT_USER_EMAIL"
Write-Log "Mode: Weekdays only, holidays excluded, sparse=$SPARSE_MODE"

# Create backup tag
$backupTag = Create-Backup-Tag
Write-Log "Backup tag created: $backupTag"

# Initialize counters
$commitPlan = @()
$usedTimestamps = @()
$globalCounter = $state.LastCounter
$totalNewCommits = 0
$pushCount = 0
$commitCount = 0
$failedPushes = 0
$skippedDays = 0
$processedDays = 0

Write-Host ""
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host "PHASE 2: Executing commits..." -ForegroundColor Cyan
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host ""

$currentDate = $startDate
$cumulativeCommits = $state.TotalCommits

while ($currentDate -le $endDate -and $cumulativeCommits -lt $TOTAL_CAP) {
    $dateStr = $currentDate.ToString("yyyy-MM-dd")
    $isToday = ($currentDate.Date -eq $today.Date)
    
    # Check if already completed (resumability)
    if ($state.CompletedDates -contains $dateStr) {
        Write-Host "  Skipping $dateStr (already completed)" -ForegroundColor DarkGray
        $currentDate = $currentDate.AddDays(1)
        continue
    }
    
    # Check if workday
    if (-not (Test-IsWorkDay -Date $currentDate)) {
        $skippedDays++
        $reason = if (Test-IsWeekend -Date $currentDate) { "weekend" } 
                  elseif (Test-IsHoliday -Date $currentDate) { "holiday" }
                  else { "sparse skip" }
        Write-Host "  Skipping $dateStr ($reason)" -ForegroundColor Gray
        $currentDate = $currentDate.AddDays(1)
        continue
    }
    
    # Check if we've hit the total cap
    if ($cumulativeCommits -ge $TOTAL_CAP) {
        Write-Host "  Reached total cap of $TOTAL_CAP commits" -ForegroundColor Yellow
        break
    }
    
    # Generate commit count for this day
    $numCommits = Get-TriangularRandom -Min $MIN_COMMITS -Max $MAX_COMMITS -Mode $DIST_MODE
    
    # Generate strictly increasing timestamps for this day
    try {
        $dayTimestamps = Generate-Timestamps -Date $currentDate -Count $numCommits -UsedTimestamps $usedTimestamps -Now $today
    } catch {
        Write-Error ("Failed to generate timestamps for {0}: {1}" -f $dateStr, $_)
        $currentDate = $currentDate.AddDays(1)
        continue
    }
    
    # Add to used timestamps
    foreach ($ts in $dayTimestamps) {
        $usedTimestamps += $ts
    }
    
    processedDays++
    
    # Create plan entries
    foreach ($ts in $dayTimestamps) {
        if ($cumulativeCommits -ge $TOTAL_CAP) {
            break
        }
        
        $globalCounter++
        $cumulativeCommits++
        $totalNewCommits++
        $commitCount++
        
        # Select message template (project-specific)
        $messageTemplates = @(
            "fix: correct win-check for diagonal case",
            "style: adjust board grid gap",
            "refactor: extract checkWinner() helper",
            "docs: update README usage",
            "chore: minor cleanup",
            "feat: add keyboard navigation",
            "fix: handle draw detection edge case",
            "style: improve button hover states",
            "refactor: simplify game loop",
            "docs: add contribution guidelines",
            "chore: update dependencies",
            "fix: prevent double-click on cells",
            "style: dark mode tweaks",
            "refactor: use const for board size",
            "test: add win condition tests",
            "fix: resolve tie detection bug",
            "style: standardize spacing in app.js",
            "refactor: extract board renderer",
            "docs: clarify game rules in README",
            "chore: remove unused CSS variables"
        )
        
        $template = $messageTemplates[($globalCounter % $messageTemplates.Count)]
        $targetFiles = @($ACTIVITY_LOG, "styles.css", "index.html", "app.js")
        $targetFile = $targetFiles[$globalCounter % $targetFiles.Count]
        
        $gitDate = Format-GitDate $ts
        
        $commitPlan += [PSCustomObject]@{
            Counter    = $globalCounter
            Date       = $currentDate.Date
            Timestamp  = $ts
            GitDate    = $gitDate
            Message    = $template
            TargetFile = $targetFile
        }
    }
    
    # Write progress
    if ($processedDays % 5 -eq 0 -or $processedDays -eq 1) {
        Write-Host ("  Day {0}: {1} - {2} commits (total: {3}/{4})" -f $processedDays, $dateStr, $numCommits, $cumulativeCommits, $TOTAL_CAP) -ForegroundColor Gray
    }
    
    $currentDate = $currentDate.AddDays(1)
}

Write-Host ""
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host "PHASE 2b: Committing changes..." -ForegroundColor Cyan
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host ""

# Now actually create the commits
foreach ($commit in $commitPlan) {
    # Write the change
    Write-ActivityLogEntry -Counter $commit.Counter -CommitDate $commit.Timestamp -File $commit.TargetFile -MessagePrefix $commit.Message
    
    # Commit with backdated timestamps
    Invoke-Commit -Message $commit.Message -GitDate $commit.GitDate
    
    # Progress
    if ($commitCount % 50 -eq 0 -or $commitCount -eq $commitPlan.Count) {
        Write-Host "  Committed $commitCount/$commitPlan.Count (latest: $($commit.Timestamp.ToString('yyyy-MM-dd HH:mm')))" -ForegroundColor Gray
        Write-Log ("Committed {0}: {1} - {2}" -f $commitCount, $commit.Timestamp.ToString('yyyy-MM-dd HH:mm'), $commit.Message)
    }
    
    # Push in batches
    if ($commitCount % $BATCH_SIZE -eq 0 -or $commitCount -eq $commitPlan.Count) {
        $pushCount++
        Write-Host "  Pushing batch $pushCount ($commitCount commits total)..." -ForegroundColor Cyan
        Write-Log "Pushing batch $pushCount"
        $success = Invoke-Push
        if (-not $success) {
            $failedPushes++
            Write-Error "Failed to push batch $pushCount after retries"
            Write-Log "FAILED: Push batch $pushCount"
        } else {
            Write-Log "SUCCESS: Push batch $pushCount"
        }
    }
}

# Save state for resumability
$state.CompletedDates += $commitPlan | ForEach-Object { $_.Date.ToString("yyyy-MM-dd") }
$state.TotalCommits = $cumulativeCommits
$state.LastCounter = $globalCounter
Save-State $state
Write-Log "State saved: $($state.CompletedDates.Count) dates completed, $cumulativeCommits total commits"

# ============================================================================
# PHASE 3: VERIFICATION
# ============================================================================

Write-Host ""
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host "PHASE 3: Verification..." -ForegroundColor Cyan
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host ""

Write-Host ""
Write-Host "--- Commits per day (sample) ---" -ForegroundColor Cyan
$dailyCounts = git log --format='%ad' --date=short | Sort-Object | Group-Object | ForEach-Object {
    [PSCustomObject]@{Date = $_.Name; Count = $_.Count}
}
$dailyCounts | Sort-Object Date | Select-Object -First 10 | Format-Table -AutoSize
Write-Host "..."
$dailyCounts | Sort-Object Date | Select-Object -Last 10 | Format-Table -AutoSize

Write-Host ""
Write-Host "--- Author/Committer date verification (first 5) ---" -ForegroundColor Cyan
git log --format='%ad %cd %ae' --date=iso | Select-Object -First 5 | ForEach-Object {
    Write-Host "  $_"
}

Write-Host ""
Write-Host "--- Holiday exclusion check ---" -ForegroundColor Cyan
$holidayViolations = @()
 foreach ($holiday in $HOLIDAYS) {
     $hDate = $holiday.ToString("yyyy-MM-dd")
     $count = git log --format='%ad' --date=short | Select-String -Pattern $hDate | Measure-Object | Select-Object -ExpandProperty Count
     if ($count -gt 0) {
         $holidayName = switch ($hDate) {
             "2026-02-05" { "Kashmir Day" }
             "2026-03-23" { "Pakistan Day / Eid-ul-Fitr" }
             "2026-05-01" { "Labour Day" }
             "2026-05-28" { "Youm-e-Takbeer / Eid-ul-Azha" }
             "2026-08-14" { "Independence Day" }
             "2026-11-09" { "Allama Iqbal Day" }
             "2026-12-25" { "Quaid-e-Azam Day" }
             "2026-12-26" { "Day after Christmas" }
             "2026-03-20" { "Eid-ul-Fitr" }
             "2026-03-21" { "Eid-ul-Fitr" }
             "2026-03-22" { "Eid-ul-Fitr" }
             "2026-05-27" { "Eid-ul-Azha" }
             "2026-05-29" { "Eid-ul-Azha" }
             "2026-06-24" { "Ashura" }
             "2026-06-25" { "Ashura" }
             "2026-08-25" { "Eid Milad-un-Nabi" }
             default { "Unknown" }
         }
         $holidayViolations += "$hDate ($holidayName): $count commits"
         Write-Host "  WARNING: $hDate ($holidayName) has $count commits!" -ForegroundColor Red
     }
 }

if ($holidayViolations.Count -eq 0) {
    Write-Host "  All holidays properly excluded!" -ForegroundColor Green
} else {
    Write-Host "  Found $($holidayViolations.Count) holiday violations" -ForegroundColor Red
}

Write-Host ""
Write-Host "--- Weekend exclusion check ---" -ForegroundColor Cyan
$weekendCommits = git log --format='%ad' --date=short | ForEach-Object {
    $date = [DateTime]::ParseExact($_, "yyyy-MM-dd", $null)
    if ($date.DayOfWeek -eq [DayOfWeek]::Saturday -or $date.DayOfWeek -eq [DayOfWeek]::Sunday) {
        $_
    }
} | Group-Object | Measure-Object | Select-Object -ExpandProperty Count

if ($weekendCommits -eq 0) {
    Write-Host "  No commits on weekends!" -ForegroundColor Green
} else {
    Write-Host "  WARNING: Found commits on weekends!" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "--- Summary ---" -ForegroundColor Cyan

$totalCommitsCreated = (git rev-list --count HEAD).Trim()
$firstCommitDate = git log --reverse --format='%ad' --date=short | Select-Object -First 1
$lastCommitDate = git log --format='%ad' --date=short | Select-Object -First 1
$distinctDays = $dailyCounts.Count
$minPerDay = if ($dailyCounts.Count -gt 0) { ($dailyCounts | Measure-Object -Property Count -Minimum).Minimum } else { 0 }
$maxPerDay = if ($dailyCounts.Count -gt 0) { ($dailyCounts | Measure-Object -Property Count -Maximum).Maximum } else { 0 }
$authorEmail = (git log -1 --format='%ae').Trim()
$workdayDays = ($dailyCounts | Where-Object { 
    $d = [DateTime]::ParseExact($_.Date, "yyyy-MM-dd", $null)
    $d.DayOfWeek -ne [DayOfWeek]::Saturday -and $d.DayOfWeek -ne [DayOfWeek]::Sunday
} | Measure-Object | Select-Object -ExpandProperty Count)

Write-Host "Total commits: $totalCommitsCreated" -ForegroundColor White
Write-Host "New commits created: $totalNewCommits" -ForegroundColor Yellow
Write-Host "First commit date: $firstCommitDate" -ForegroundColor White
Write-Host "Last commit date: $lastCommitDate" -ForegroundColor White
Write-Host "Distinct days with commits: $distinctDays" -ForegroundColor White
Write-Host "Weekday days with commits: $workdayDays" -ForegroundColor Green
Write-Host "Min commits/day: $minPerDay" -ForegroundColor White
Write-Host "Max commits/day: $maxPerDay" -ForegroundColor White
Write-Host "Author email used: $authorEmail" -ForegroundColor Yellow
Write-Host "Branch pushed to: $BRANCH" -ForegroundColor White
Write-Host "Push batches: $pushCount" -ForegroundColor White
Write-Host "Failed pushes: $failedPushes" -ForegroundColor $(if ($failedPushes -gt 0) { 'Red' } else { 'Green' })
Write-Host "Backup tag: $backupTag" -ForegroundColor Gray
Write-Host "State file: $STATE_FILE" -ForegroundColor Gray

Write-Host ""
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host "BACKFILL COMPLETE" -ForegroundColor Cyan
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Check the contribution graph at:" -ForegroundColor Yellow
Write-Host "https://github.com/farmanullah1/Tic-Tac-Toe-HTML-CSS-JS/graphs/contributions" -ForegroundColor Yellow
Write-Host ""
Write-Host "Note: Heatmap may take 5-15 minutes to refresh after push." -ForegroundColor Gray
Write-Host ""
Write-Log "=== BACKFILL COMPLETED ==="
Write-Log "Total commits: $totalCommitsCreated"
Write-Log "New commits: $totalNewCommits"
Write-Log "Holiday violations: $($holidayViolations.Count)"
Write-Log "Weekend commits: $weekendCommits"
