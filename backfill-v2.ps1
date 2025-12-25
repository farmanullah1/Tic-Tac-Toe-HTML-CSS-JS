#!/usr/bin/env pwsh
<#
.SYNOPSIS
Enhanced Git History Backfill for GitHub Contribution Graph
Generates backdated commits on weekdays (Mon-Fri) with holiday exclusions,
weighted commit distribution, and resumable state tracking.

Author: Git Automation Specialist
Repo: https://github.com/farmanullah1/Tic-Tac-Toe-HTML-CSS-JS
#>

# ============================================================================
# CONFIGURATION BLOCK - EDIT THESE VALUES
# ============================================================================
$REPO_URL           = "https://github.com/farmanullah1/Tic-Tac-Toe-HTML-CSS-JS"
$BRANCH             = "main"
$START_DATE_STR     = "2025-12-25"
$TIMEZONE_OFFSET    = "+05:00"
$GIT_USER_NAME      = "farmanullah1"
$GIT_USER_EMAIL     = "177723845+farmanullah1@users.noreply.github.com"
$MIN_COMMITS        = 1
$MAX_COMMITS        = 30
$DIST_MODE          = 15              # Triangular distribution mode (peak)
$WORK_HOURS_START   = 9               # 09:00
$WORK_HOURS_END     = 22              # 22:00
$BATCH_SIZE         = 100             # Push every N commits
$SPARSE_MODE        = $true           # Skip ~12% of weekdays randomly
$SPARSE_PROB        = 0.12            # 12% skip probability
$TOTAL_CAP          = 3500            # Hard cap on total NEW commits
$DRY_RUN            = $false          # Set $true to preview only
$STATE_FILE         = ".backfill-state.json"
$ACTIVITY_LOG       = "activity-log.md"
$LOG_FILE           = "backfill-v2-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"
# ============================================================================

# --------------------------------------------------------------------------
# HOLIDAY CALENDAR 2026 - Pakistani Public Holidays + Muslim Religious Holidays
# --------------------------------------------------------------------------
$HOLIDAYS_2026 = @(
    # Pakistani Public Holidays (Fixed)
    "2026-02-05",  # Kashmir Day
    "2026-03-23",  # Pakistan Day
    "2026-05-01",  # Labour Day
    "2026-05-28",  # Youm-e-Takbeer
    "2026-08-14",  # Independence Day
    "2026-11-09",  # Allama Iqbal Day
    "2026-12-25",  # Quaid-e-Azam Day / Christmas
    "2026-12-26",  # Day after Christmas

    # Muslim Religious Holidays 2026 (Eid dates only - Ramadan month NOT skipped per user choice)
    "2026-03-20",  # Eid-ul-Fitr (start)
    "2026-03-21",  # Eid-ul-Fitr
    "2026-03-22",  # Eid-ul-Fitr
    "2026-03-23",  # Eid-ul-Fitr (also Pakistan Day - duplicate handled)
    "2026-05-27",  # Eid-ul-Azha
    "2026-05-28",  # Eid-ul-Azha (also Youm-e-Takbeer - duplicate handled)
    "2026-05-29",  # Eid-ul-Azha
    "2026-06-24",  # Ashura (9th Muharram)
    "2026-06-25",  # Ashura (10th Muharram)
    "2026-08-25"   # Eid Milad-un-Nabi
) | ForEach-Object { [DateTime]::ParseExact($_, "yyyy-MM-dd", $null) }

# --------------------------------------------------------------------------
# PROJECT-SPECIFIC COMMIT MESSAGES (Tic-Tac-Toe Game)
# --------------------------------------------------------------------------
$COMMIT_MESSAGES = @(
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
    "fix: reset button state on new game",
    "style: tweak X/O color contrast",
    "refactor: merge duplicate reset logic",
    "docs: clarify win conditions in README",
    "chore: remove console.log statements",
    "fix: handle rapid click during animation",
    "style: improve mobile touch targets",
    "refactor: extract cell component",
    "docs: add game rules section",
    "chore: format code with prettier",
    "fix: announce winner via aria-live",
    "style: center board on viewport",
    "refactor: use CSS custom properties",
    "test: add draw scenario test"
)

# Files to modify (rotate for variety)
$TARGET_FILES = @($ACTIVITY_LOG, "styles.css", "index.html", "app.js")

# --------------------------------------------------------------------------
# GLOBAL STATE
# --------------------------------------------------------------------------
$script:rnd = New-Object System.Random
$script:usedTimestamps = @()
$script:globalCounter = 0
$script:totalNewCommits = 0
$script:pushCount = 0
$script:failedPushes = 0
$script:startTime = Get-Date

# --------------------------------------------------------------------------
# LOGGING
# --------------------------------------------------------------------------
function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line = "[$timestamp] [$Level] $Message"
    Add-Content -Path $LOG_FILE -Value $line -Encoding UTF8
    Write-Host $line
}

# --------------------------------------------------------------------------
# STATE MANAGEMENT (for resumability)
# --------------------------------------------------------------------------
function Load-State {
    if (Test-Path $STATE_FILE) {
        $json = Get-Content $STATE_FILE -Raw -Encoding UTF8
        $state = $json | ConvertFrom-Json
        Write-Log "Resuming from state: $($state.completed_dates.Count) dates completed, $($state.total_commits_created) commits created"
        return $state
    }
    return @{
        completed_dates      = @()
        last_commit_hash     = ""
        total_commits_created = 0
        start_time           = (Get-Date).ToString("o")
    }
}

function Save-State {
    param($state)
    $state.last_commit_hash = (git rev-parse HEAD).Trim()
    $json = $state | ConvertTo-Json -Depth 5
    Set-Content -Path $STATE_FILE -Value $json -Encoding UTF8
}

# --------------------------------------------------------------------------
# HELPER FUNCTIONS
# --------------------------------------------------------------------------
function Is-Holiday {
    param([DateTime]$Date)
    $dateOnly = $Date.Date
    return $HOLIDAYS_2026.Contains($dateOnly)
}

function Is-Weekend {
    param([DateTime]$Date)
    $dow = [int]$Date.DayOfWeek  # 0=Sun, 6=Sat
    return ($dow -eq 0 -or $dow -eq 6)
}

function Is-WorkDay {
    param([DateTime]$Date, [hashtable]$State)
    $dateStr = $Date.ToString("yyyy-MM-dd")
    if ($State.completed_dates -contains $dateStr) { return $false }
    if (Is-Weekend $Date) { return $false }
    if (Is-Holiday $Date) { return $false }
    if ($SPARSE_MODE -and ($script:rnd.NextDouble() -lt $SPARSE_PROB)) { return $false }
    return $true
}

function Get-TriangularRandom {
    param([int]$Min, [int]$Max, [int]$Mode)
    # Triangular distribution using inverse transform sampling
    $u = $script:rnd.NextDouble()
    $c = ($Mode - $Min) / ($Max - $Min)
    if ($u -lt $c) {
        return [int][math]::Floor($Min + [math]::Sqrt($u * ($Max - $Min) * ($Mode - $Min)))
    } else {
        return [int][math]::Floor($Max - [math]::Sqrt((1 - $u) * ($Max - $Min) * ($Max - $Mode)))
    }
}

function Get-RandomTimeInRange {
    param([DateTime]$Date, [int]$MinHour, [int]$MaxHour)
    $attempts = 0
    do {
        $hour = $script:rnd.Next($MinHour, $MaxHour + 1)
        $minute = $script:rnd.Next(0, 60)
        $second = $script:rnd.Next(0, 60)
        $candidate = $Date.Date.AddHours($hour).AddMinutes($minute).AddSeconds($second)
        $attempts++
        if ($attempts -gt 5000) { throw "Too many attempts for unique timestamp" }
    } while ($script:usedTimestamps -contains $candidate)
    $script:usedTimestamps += $candidate
    return $candidate
}

function Format-GitDate {
    param([DateTime]$DateTime)
    # Format: 2026-03-14T14:22:00+05:00
    return $DateTime.ToString("yyyy-MM-ddTHH:mm:ss") + $TIMEZONE_OFFSET
}

function Write-ActivityEntry {
    param([int]$Counter, [DateTime]$CommitDate, [string]$File)
    $entry = "- {0:yyyy-MM-dd HH:mm} - entry #{1}" -f $CommitDate, $Counter
    $repoRoot = (git rev-parse --show-toplevel).Trim()
    $filePath = Join-Path $repoRoot $File
    
    if ($File -eq $ACTIVITY_LOG) {
        Add-Content -Path $filePath -Value $entry -Encoding UTF8
    }
    elseif ($File -eq "styles.css") {
        $comment = "/* entry #{0} - {1:yyyy-MM-dd} */" -f $Counter, $CommitDate
        Add-Content -Path $filePath -Value "`n$comment" -Encoding UTF8
    }
    elseif ($File -eq "index.html") {
        $comment = "<!-- entry #{0} - {1:yyyy-MM-dd} -->" -f $Counter, $CommitDate
        Add-Content -Path $filePath -Value "`n$comment" -Encoding UTF8
    }
    elseif ($File -eq "app.js") {
        $comment = "// entry #{0} - {1:yyyy-MM-dd}" -f $Counter, $CommitDate
        Add-Content -Path $filePath -Value "`n$comment" -Encoding UTF8
    }
}

function Invoke-GitCommit {
    param([string]$Message, [string]$GitDate)
    $env:GIT_AUTHOR_DATE = $GitDate
    $env:GIT_COMMITTER_DATE = $GitDate
    $null = git add -A
    $result = git commit -m $Message 2>&1
    $exitCode = $LASTEXITCODE
    Remove-Item Env:GIT_AUTHOR_DATE -ErrorAction SilentlyContinue
    Remove-Item Env:GIT_COMMITTER_DATE -ErrorAction SilentlyContinue
    if ($exitCode -ne 0) { throw "Commit failed: $result" }
    return $result
}

function Invoke-GitPush {
    param([int]$RetryCount = 3)
    for ($i = 0; $i -lt $RetryCount; $i++) {
        $result = git push origin $BRANCH 2>&1
        if ($LASTEXITCODE -eq 0) {
            Write-Log "  Push successful" "SUCCESS"
            return $true
        }
        Write-Log "  Push failed (attempt $($i+1)/$RetryCount): $result" "WARN"
        if ($i -lt $RetryCount - 1) {
            Write-Log "  Retrying with pull --rebase..." "INFO"
            $rebaseResult = git pull --rebase origin $BRANCH 2>&1
            if ($LASTEXITCODE -ne 0) {
                Write-Log "  Rebase failed: $rebaseResult" "ERROR"
                return $false
            }
        }
    }
    return $false
}

function Create-BackupTag {
    $tagName = "backup-{0}" -f (Get-Date -Format "yyyyMMdd-HHmmss")
    $result = git tag $tagName 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Log "Created backup tag: $tagName" "SUCCESS"
    } else {
        Write-Log "Backup tag creation failed: $result" "WARN"
    }
    return $tagName
}

# --------------------------------------------------------------------------
# MAIN EXECUTION
# --------------------------------------------------------------------------

# Initialize logging
Set-Content -Path $LOG_FILE -Value "" -Encoding UTF8
Write-Log "=========================================="
Write-Log "Git History Backfill v2 - Enhanced"
Write-Log "=========================================="
Write-Log "Repo: $REPO_URL"
Write-Log "Branch: $BRANCH"
Write-Log "Date range: $START_DATE_STR to today"
Write-Log "Timezone: $TIMEZONE_OFFSET"
Write-Log "Work days: Mon-Fri (weekends skipped)"
Write-Log "Holidays: $($HOLIDAYS_2026.Count) dates excluded"
Write-Log "Sparse mode: $SPARSE_MODE (prob=$SPARSE_PROB)"
Write-Log "Commit range: $MIN_COMMITS-$MAX_COMMITS/day (triangular, mode=$DIST_MODE)"
Write-Log "Total cap: $TOTAL_CAP new commits"
Write-Log "Batch size: $BATCH_SIZE"
Write-Log "Git identity: $GIT_USER_NAME <$GIT_USER_EMAIL>"
Write-Log "Dry run: $DRY_RUN"
Write-Log ""

# Verify git identity matches
$currentEmail = git config user.email
$currentName = git config user.name
if ($currentEmail -ne $GIT_USER_EMAIL -or $currentName -ne $GIT_USER_NAME) {
    Write-Log "CONFIGURING GIT IDENTITY..." "WARN"
    git config user.name $GIT_USER_NAME
    git config user.email $GIT_USER_EMAIL
    Write-Log "Set user.name = $GIT_USER_NAME"
    Write-Log "Set user.email = $GIT_USER_EMAIL"
} else {
    Write-Log "Git identity already configured correctly" "INFO"
}
Write-Log ""

# Validate date range
$START_DATE = [DateTime]::ParseExact($START_DATE_STR, "yyyy-MM-dd", $null)
$END_DATE = (Get-Date).Date
if ($START_DATE -gt $END_DATE) {
    Write-Log "START_DATE is after END_DATE. Aborting." "ERROR"
    exit 1
}

# Ensure activity log exists
$repoRoot = (git rev-parse --show-toplevel).Trim()
$logPath = Join-Path $repoRoot $ACTIVITY_LOG
if (-not (Test-Path $logPath)) {
    Set-Content -Path $logPath -Value "# Activity Log`n`n" -Encoding UTF8
    Write-Log "Created $ACTIVITY_LOG" "INFO"
}

# Load state
$state = Load-State

# Create backup tag (only on fresh run)
if ($state.total_commits_created -eq 0) {
    Create-BackupTag | Out-Null
}

# --------------------------------------------------------------------------
# PHASE 1: GENERATE COMMIT PLAN
# --------------------------------------------------------------------------
Write-Log "Phase 1: Generating commit plan..." "INFO"

$commitPlan = @()
$currentDate = $START_DATE
$now = Get-Date

while ($currentDate -le $END_DATE) {
    # Check total cap
    if ($script:totalNewCommits -ge $TOTAL_CAP) {
        Write-Log "Total commit cap ($TOTAL_CAP) reached. Stopping plan generation." "WARN"
        break
    }

    $dateStr = $currentDate.ToString("yyyy-MM-dd")
    
    # Check if this is a work day
    if (-not (Is-WorkDay $currentDate $state)) {
        $reason = if (Is-Weekend $currentDate) { "weekend" }
                  elseif (Is-Holiday $currentDate) { "holiday" }
                  elseif ($state.completed_dates -contains $dateStr) { "already done" }
                  else { "sparse skip" }
        Write-Log "  Skipping $dateStr ($reason)" "DEBUG"
        $currentDate = $currentDate.AddDays(1)
        continue
    }

    # Determine commit count for this day (triangular distribution)
    $numCommits = Get-TriangularRandom -Min $MIN_COMMITS -Max $MAX_COMMITS -Mode $DIST_MODE
    # Cap remaining to not exceed total
    $remaining = $TOTAL_CAP - $script:totalNewCommits
    if ($numCommits -gt $remaining) { $numCommits = $remaining }
    if ($numCommits -le 0) { break }

    $isToday = ($currentDate.Date -eq $END_DATE.Date)
    
    # Generate strictly increasing timestamps for this day
    $dayTimestamps = @()
    for ($i = 0; $i -lt $numCommits; $i++) {
        $ts = Get-RandomTimeInRange -Date $currentDate -MinHour $WORK_HOURS_START -MaxHour $WORK_HOURS_END
        # If today, ensure timestamp is before now
        if ($isToday -and $ts -gt $now) {
            $attempts = 0
            do {
                $ts = Get-RandomTimeInRange -Date $currentDate -MinHour $WORK_HOURS_START -MaxHour $WORK_HOURS_END
                $attempts++
            } while ($ts -gt $now -and $attempts -lt 100)
            if ($ts -gt $now) {
                $ts = $now.AddMinutes(-($script:rnd.Next(1, 60)))
            }
        }
        $dayTimestamps += $ts
    }
    
    # Sort timestamps within the day (strictly increasing)
    $dayTimestamps = $dayTimestamps | Sort-Object
    
    # Create plan entries
    foreach ($ts in $dayTimestamps) {
        $script:globalCounter++
        $script:totalNewCommits++
        $msgIndex = ($script:globalCounter - 1) % $COMMIT_MESSAGES.Count
        $fileIndex = ($script:globalCounter - 1) % $TARGET_FILES.Count
        
        $commitPlan += [PSCustomObject]@{
            Counter      = $script:globalCounter
            Date         = $currentDate.Date
            Timestamp    = $ts
            GitDate      = Format-GitDate $ts
            Message      = $COMMIT_MESSAGES[$msgIndex]
            TargetFile   = $TARGET_FILES[$fileIndex]
        }
    }
    
    # Mark date as planned (will be added to state after execution)
    $state.completed_dates += $dateStr
    Save-State $state
    
    $currentDate = $currentDate.AddDays(1)
}

$totalPlanned = $commitPlan.Count
$planDays = $commitPlan | Group-Object Date | Measure-Object | Select-Object -ExpandProperty Count
$avgPerDay = if ($planDays -gt 0) { [math]::Round($totalPlanned / $planDays, 1) } else { 0 }

Write-Log "Plan generated: $totalPlanned commits over $planDays work days" "INFO"
Write-Log "  Average commits/day: $avgPerDay" "INFO"
if ($totalPlanned -gt 0) {
    $minDay = ($commitPlan | Group-Object Date | Measure-Object -Property Count -Minimum).Minimum
    $maxDay = ($commitPlan | Group-Object Date | Measure-Object -Property Count -Maximum).Maximum
    Write-Log "  Min per day: $minDay" "INFO"
    Write-Log "  Max per day: $maxDay" "INFO"
}
Write-Log ""

# Dry run output
if ($DRY_RUN) {
    Write-Log "================ DRY RUN - PLAN SUMMARY ================" "INFO"
    $commitPlan | Group-Object Date | ForEach-Object {
        Write-Log "  $($_.Name): $($_.Count) commits" "INFO"
    }
    Write-Log "========================================================" "INFO"
    Write-Log "Dry run complete. No commits created. Set \$DRY_RUN = \$false to execute." "INFO"
    exit 0
}

# Confirm before proceeding
Write-Log "Ready to execute $totalPlanned commits across $planDays work days." "WARN"
Write-Log "Starting in 3 seconds... (Ctrl+C to cancel)" "WARN"
Start-Sleep -Seconds 3

# --------------------------------------------------------------------------
# PHASE 2: EXECUTE COMMITS
# --------------------------------------------------------------------------
Write-Log "" "INFO"
Write-Log "Phase 2: Executing commits..." "INFO"

$commitCount = 0
$batchCommits = 0

foreach ($commit in $commitPlan) {
    $commitCount++
    $batchCommits++
    
    # Write the change
    Write-ActivityEntry -Counter $commit.Counter -CommitDate $commit.Timestamp -File $commit.TargetFile
    
    # Commit with backdated timestamps
    try {
        Invoke-GitCommit -Message $commit.Message -GitDate $commit.GitDate
    } catch {
        Write-Log "Commit failed: $_" "ERROR"
        exit 1
    }
    
    # Progress logging
    if ($commitCount % 50 -eq 0 -or $commitCount -eq $totalPlanned) {
        Write-Log "  Committed $commitCount/$totalPlanned (latest: $($commit.Timestamp.ToString('yyyy-MM-dd HH:mm')))" "INFO"
    }
    
    # Push in batches
    if ($batchCommits -ge $BATCH_SIZE -or $commitCount -eq $totalPlanned) {
        $script:pushCount++
        Write-Log "  Pushing batch $($script:pushCount) ($commitCount commits total)..." "INFO"
        $success = Invoke-GitPush
        if (-not $success) {
            $script:failedPushes++
            Write-Log "Failed to push batch $($script:pushCount) after retries" "ERROR"
        }
        $batchCommits = 0
        # Update state after each successful batch
        Save-State $state
    }
}

# --------------------------------------------------------------------------
# PHASE 3: VERIFICATION
# --------------------------------------------------------------------------
Write-Log "" "INFO"
Write-Log "Phase 3: Verification..." "INFO"

Write-Log "" "INFO"
Write-Log "--- Commits per day (new commits only) ---" "INFO"
$dailyCounts = git log --since="$($START_DATE.ToString('yyyy-MM-dd'))" --format='%ad' --date=short | Sort-Object | Group-Object | ForEach-Object {
    [PSCustomObject]@{Date = $_.Name; Count = $_.Count}
}
$dailyCounts | Format-Table -AutoSize | Out-String | Write-Log

Write-Log "" "INFO"
Write-Log "--- Author/Committer date verification (first 10) ---" "INFO"
git log --format='%ad %cd %ae' --date=iso | Select-Object -First 10 | ForEach-Object { Write-Log "  $_" "INFO" }

Write-Log "" "INFO"
Write-Log "--- Summary ---" "INFO"
$totalCommitsNow = (git rev-list --count HEAD).Trim()
$firstCommitDate = git log --reverse --format='%ad' --date=short | Select-Object -First 1
$lastCommitDate = git log --format='%ad' --date=short | Select-Object -First 1
$distinctDays = $dailyCounts.Count
$minPerDay = if ($dailyCounts.Count -gt 0) { ($dailyCounts | Measure-Object -Property Count -Minimum).Minimum } else { 0 }
$maxPerDay = if ($dailyCounts.Count -gt 0) { ($dailyCounts | Measure-Object -Property Count -Maximum).Maximum } else { 0 }
$authorEmail = (git log -1 --format='%ae').Trim()

Write-Log "Total commits in repo (incl. original): $totalCommitsNow" "INFO"
Write-Log "New commits created this run: $totalPlanned" "INFO"
Write-Log "First commit date: $firstCommitDate" "INFO"
Write-Log "Last commit date: $lastCommitDate" "INFO"
Write-Log "Distinct days with commits: $distinctDays" "INFO"
Write-Log "Min commits/day: $minPerDay" "INFO"
Write-Log "Max commits/day: $maxPerDay" "INFO"
Write-Log "Author email used: $authorEmail" "INFO"
Write-Log "Branch pushed to: $BRANCH" "INFO"
Write-Log "Push batches: $($script:pushCount)" "INFO"
Write-Log "Failed pushes: $($script:failedPushes)" "INFO"
Write-Log "Elapsed time: $((Get-Date) - $script:startTime)" "INFO"

# Check for gaps on work days
$expectedWorkDays = @()
$d = $START_DATE
while ($d -le $END_DATE) {
    if (-not (Is-Weekend $d) -and -not (Is-Holiday $d)) {
        # Note: sparse skips are random, so we don't flag them as gaps
        $expectedWorkDays += $d.ToString("yyyy-MM-dd")
    }
    $d = $d.AddDays(1)
}
$actualDates = $dailyCounts | ForEach-Object { $_.Date }
$missingWorkDays = $expectedWorkDays | Where-Object { $_ -notin $actualDates -and $state.completed_dates -notcontains $_ }
if ($missingWorkDays.Count -gt 0) {
    Write-Log "MISSING WORK DAYS (unexpected gaps): $($missingWorkDays.Count)" "WARN"
    $missingWorkDays | ForEach-Object { Write-Log "  $_" "WARN" }
} else {
    Write-Log "All expected work days have commits (excluding sparse skips)!" "SUCCESS"
}

# Verify excluded dates have zero commits
Write-Log "" "INFO"
Write-Log "--- Verifying excluded dates have ZERO commits ---" "INFO"
$excludedWithCommits = @()
foreach ($holiday in $HOLIDAYS_2026) {
    $hStr = $holiday.ToString("yyyy-MM-dd")
    $count = ($dailyCounts | Where-Object { $_.Date -eq $hStr } | Measure-Object -Property Count -Sum).Sum
    if ($count -gt 0) {
        $excludedWithCommits += "$hStr ($count commits)"
    }
}
if ($excludedWithCommits.Count -gt 0) {
    Write-Log "WARNING: Excluded dates with commits:" "ERROR"
    $excludedWithCommits | ForEach-Object { Write-Log "  $_" "ERROR" }
} else {
    Write-Log "All excluded dates correctly have ZERO commits!" "SUCCESS"
}

Write-Log "" "INFO"
Write-Log "==========================================" "INFO"
Write-Log "BACKFILL COMPLETE" "INFO"
Write-Log "==========================================" "INFO"
Write-Log "Check the contribution graph at:" "INFO"
Write-Log "https://github.com/farmanullah1/Tic-Tac-Toe-HTML-CSS-JS/graphs/contributions" "INFO"
Write-Log "Note: Heatmap may take a few minutes to refresh." "INFO"
Write-Log "Log file: $LOG_FILE" "INFO"
Write-Log "State file: $STATE_FILE (for resumability)" "INFO"