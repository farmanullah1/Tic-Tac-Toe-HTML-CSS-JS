# Git History Backfill Plan - Enhanced Version (FINALIZED)

## Repository Status ✅
- **Repo**: https://github.com/farmanullah1/Tic-Tac-Toe-HTML-CSS-JS
- **Fork**: No (confirmed via `gh repo view`)
- **Visibility**: Public ✅
- **Default branch**: main ✅
- **Current branch**: main (up to date with origin)
- **Existing files**: index.html, styles.css, app.js, backfill.ps1, activity-log.md, .kilo/

## Existing Work Analysis
- **Previous backfill.ps1**: Generated ~1,960 commits from 2025-12-25 to 2026-12-02 (every day, 1-10 commits/day)
- **activity-log.md**: Already contains 655 entries from previous run
- **Email used**: `177723845+farmanullah1@users.noreply.github.com` (noreply format, verified on GitHub)
- **Timezone**: +0500 (Pakistan Standard Time)

---

## Finalized Configuration

| Parameter | Value | Source |
|-----------|-------|--------|
| **Start Date** | 2025-12-25 | User confirmed |
| **End Date** | Today (dynamic) | Computed at runtime |
| **Work Days** | Monday-Friday only | User confirmed |
| **Weekends** | Skip (Sat/Sun = 0 commits) | User confirmed |
| **Sparse Mode** | Enabled (skip ~12% of weekdays) | User confirmed |
| **Max Commits/Day** | 30 | User confirmed |
| **Min Commits/Day** | 1 | Spec |
| **Distribution** | Triangular(1, 30, 15) - mode at 15 | Derived from max=30 |
| **Total Commit Cap** | 3,500 | User confirmed |
| **Time Spread** | 09:00-22:00 local, strictly increasing | Spec |
| **Timezone** | +05:00 (Pakistan Standard Time) | Spec |
| **Email** | `177723845+farmanullah1@users.noreply.github.com` | User confirmed |
| **Git User Name** | `farmanullah1` | Spec |
| **Branch** | `main` | Default branch |
| **Backup** | Create tag `backup-<timestamp>` before start | Spec |
| **State File** | `.backfill-state.json` (resumable) | Spec |
| **Dry-run** | Config flag `$DRY_RUN = $true` | Spec |

---

## Holiday Exclusion List (2026)

### Pakistani Public Holidays (Fixed Dates) - ALL SKIPPED
| Holiday | Date | Day |
|---------|------|-----|
| Kashmir Day | 2026-02-05 | Thursday |
| Pakistan Day | 2026-03-23 | Monday |
| Labour Day | 2026-05-01 | Friday |
| Youm-e-Takbeer | 2026-05-28 | Thursday |
| Independence Day | 2026-08-14 | Friday |
| Allama Iqbal Day | 2026-11-09 | Monday |
| Quaid-e-Azam Day / Christmas | 2026-12-25 | Friday |
| Day after Christmas | 2026-12-26 | Saturday (already weekend) |

### Muslim Religious Holidays (2026) - ONLY EID DATES SKIPPED (per user)
| Holiday | Dates | Action |
|---------|-------|--------|
| Ramadan period | 2026-02-19 to 2026-03-20 | **NOT skipped** (workdays active) |
| Eid-ul-Fitr | 2026-03-20, 21, 22, 23 | **SKIP** (official holidays 21-23) |
| Eid-ul-Azha | 2026-05-27, 28, 29 | **SKIP** |
| Ashura (9th & 10th Muharram) | 2026-06-24, 25 | **SKIP** |
| Eid Milad-un-Nabi | 2026-08-25 | **SKIP** |

---

## Commit Distribution Design

**Triangular Distribution**: `commits = int(random.triangular(1, MAX, MODE))`
- With MAX=30, MODE=15 → average ~15/day
- ~68% of days: 8-22 commits
- ~95% of days: 4-28 commits
- Rare extremes: 1-3 or 29-30

**With sparse mode (12% skip)**: ~235 weekdays × 0.88 ≈ 207 active days × 15 avg = ~3,100 commits (under 3,500 cap)

---

## Technical Approach

### Language: **PowerShell (Enhanced v2)**
- Works natively on Windows (current environment)
- Reuses existing backfill.ps1 patterns
- Cross-platform via `pwsh` if needed
- No external dependencies

### Script: `backfill-v2.ps1` (single file)

**Structure**:
```powershell
# ============================================================================
# CONFIGURATION BLOCK (top of file)
# ============================================================================
$REPO_URL           = "https://github.com/farmanullah1/Tic-Tac-Toe-HTML-CSS-JS"
$BRANCH             = "main"
$START_DATE_STR     = "2025-12-25"
$TIMEZONE_OFFSET    = "+05:00"
$GIT_USER_NAME      = "farmanullah1"
$GIT_USER_EMAIL     = "177723845+farmanullah1@users.noreply.github.com"
$MIN_COMMITS        = 1
$MAX_COMMITS        = 30
$DIST_MODE          = 15              # Triangular mode
$WORK_HOURS_START   = 9               # 09:00
$WORK_HOURS_END     = 22              # 22:00
$BATCH_SIZE         = 100             # Push every N commits
$SPARSE_MODE        = $true           # Skip ~12% weekdays
$SPARSE_PROB        = 0.12            # 12% skip probability
$TOTAL_CAP          = 3500            # Hard stop
$DRY_RUN            = $false          # Flip to $true for preview
$STATE_FILE         = ".backfill-state.json"
$ACTIVITY_LOG       = "activity-log.md"
# ============================================================================
```

**Key Functions**:
1. `Get-HolidayCalendar()` - Returns `[DateTime[]]` of all excluded dates
2. `Is-WorkDay($date)` - Mon-Fri, not holiday, not sparse-skipped
3. `Get-TriangularRandom($min, $max, $mode)` - Weighted commit count
4. `Generate-Timestamps($date, $count)` - Strictly increasing, 09:00-22:00
5. `Load-State()` / `Save-State()` - JSON state file for resumability
6. `Create-Backup-Tag()` - `git tag backup-<ISO-timestamp>`
7. `Invoke-Commit($msg, $gitDate)` - Sets both AUTHOR/COMMITTER dates
8. `Push-Batch()` - With retry + rebase logic

**Project-Specific Commit Messages** (rotating):
```
fix: correct win-check for diagonal case
style: adjust board grid gap
refactor: extract checkWinner() helper
docs: update README usage
chore: minor cleanup
feat: add keyboard navigation
fix: handle draw detection edge case
style: improve button hover states
refactor: simplify game loop
docs: add contribution guidelines
chore: update dependencies
fix: prevent double-click on cells
style: dark mode tweaks
refactor: use const for board size
test: add win condition tests
```

---

## Implementation Tasks (Ordered)

### Phase 1: Script Development
1. **Create holiday calendar** - Embed all exclusion dates as `[DateTime[]]`
2. **Implement Is-WorkDay** - Mon-Fri, not in holiday list, sparse probability
3. **Implement Get-TriangularRandom** - Using .NET Random, no external deps
4. **Add state file logic** - Read/write JSON, skip completed dates
5. **Add dry-run mode** - Print plan table (date → commits → total), exit
6. **Add backup tag creation** - `git tag backup-<timestamp> HEAD`
7. **Enhance commit messages** - Project-specific templates array
8. **Improve timestamp generation** - Strictly increasing within day, spread 09-22
9. **Add email verification echo** - Print configured email at startup
10. **Add total cap enforcement** - Stop when reached

### Phase 2: Execution
1. **Run dry-run** - Verify schedule, holiday gaps, commit counts
2. **Create fresh clone** - In separate temp directory (per spec)
3. **Configure git identity** - user.name, user.email in repo
4. **Run real backfill** - Execute with `$DRY_RUN = $false`
4. **Monitor progress** - Log to timestamped file + console

### Phase 3: Verification
1. **Cross-check excluded dates** - `git log --since --until --date=short`
2. **Verify author=committer dates** - `git log --format='%ad %cd %ae' --date=iso`
3. **Confirm email attribution** - Check graph shows activity
4. **Report summary** - Total commits, date range, gaps, batches

---

## Runbook (Step-by-Step)

### 1. Prepare Environment
```bash
# Ensure gh auth is configured
gh auth status

# Verify email is verified on GitHub
gh api user/emails --jq '.[] | select(.verified) | .email'
```

### 2. Fresh Clone (in temp directory)
```bash
cd /tmp
git clone https://github.com/farmanullah1/Tic-Tac-Toe-HTML-CSS-JS.git tic-tac-toe-backfill
cd tic-tac-toe-backfill
```

### 3. Configure Git Identity (CRITICAL)
```bash
git config user.name "farmanullah1"
git config user.email "177723845+farmanullah1@users.noreply.github.com"
```

### 4. Copy Script & Dry Run
```bash
# Copy backfill-v2.ps1 to repo root
cp /path/to/backfill-v2.ps1 .

# DRY RUN - review schedule
pwsh backfill-v2.ps1 -DryRun
# Or edit script: $DRY_RUN = $true
```

### 5. Real Run
```bash
# Set $DRY_RUN = $false in script, or pass parameter
pwsh backfill-v2.ps1
```

### 6. Verify
```bash
# Check excluded dates have zero commits
git log --since="2025-12-24" --until="2026-12-03" --pretty=format:"%ad" --date=short | sort | uniq -c

# Verify author=committer dates match
git log --format='%ad %cd %ae' --date=iso | head -10

# Check contribution graph (wait 5-10 min)
# https://github.com/farmanullah1/Tic-Tac-Toe-HTML-CSS-JS/graphs/contributions
```

---

## Verification Checklist

| Check | Command | Expected |
|-------|---------|----------|
| No commits on holidays | `git log --since="2025-12-24" --until="2026-12-03" --date=short --pretty=format:"%ad" | sort | uniq -c` | Excluded dates absent |
| Author = Committer | `git log --format='%ad %cd %ae' --date=iso | head -20` | Dates identical |
| Correct email | `git log -1 --format='%ae'` | `177723845+farmanullah1@users.noreply.github.com` |
| Weekdays only | Check no Sat/Sun in log | Only Mon-Fri dates |
| Total commits | `git rev-list --count HEAD` | ~3,500 (including original) |
| Graph updates | Visit GitHub contributions page | Green squares on weekdays, gaps on holidays |

**Note**: GitHub graph takes 5-15 minutes to refresh after push.

---

## Scale Warning

**Estimated**: ~207 active weekdays × avg 15 = ~3,100 new commits (under 3,500 cap)
**Original commits**: ~1,960 (already in repo)
**Total after**: ~5,000 commits

This is a **significant** history rewrite. The graph will show dense weekday activity with clean gaps on:
- All weekends (104 days)
- 8 Pakistani holidays
- 9 Muslim holiday dates (Eid-ul-Fitr 4, Eid-ul-Azha 3, Ashura 2, Milad 1)

---

## Plan File Location
`.kilo/plans/1796207136773-git-history-backfill-plan.md`