# Git History Backfill Plan

## Repository Status ✅
- **Repo**: https://github.com/farmanullah1/Tic-Tac-Toe-HTML-CSS-JS
- **Fork**: No (confirmed via `gh repo view`)
- **Visibility**: Public ✅
- **Default branch**: main ✅
- **Current branch**: main (up to date with origin)
- **Files**: index.html, styles.css, app.js, .kilo/

## Date Range & Estimates
- **START_DATE**: 2025-12-25
- **END_DATE**: 2026-12-02 (today, resolved at runtime)
- **Total days**: 343
- **Commits/day**: Random 1–10
- **Estimated total**: ~1,887 commits (343 × 5.5 avg)
- **Threshold check**: Under 2,500 → **proceed without additional confirmation**

---

## Critical Decisions Required

### 1. Author Email (MUST RESOLVE BEFORE EXECUTION)
The contribution graph only counts commits with a **verified email** on the GitHub account.

**Options:**
- **A. Existing verified email**: Check GitHub Settings → Emails for verified addresses
- **B. GitHub noreply format**: `<USER_ID>+farmanullah1@users.noreply.github.com`

**Action needed**: Run `gh api user --jq '.id'` to get USER_ID, then confirm which email to use.

**Recommendation**: Use noreply format with actual USER_ID (avoids exposing personal email).

### 2. Timezone Offset
- Repo owner location: Pakistan → **+0500**
- All commit timestamps must use this offset so dates land correctly in heatmap

### 3. Push Authentication
- Need `gh auth login` (preferred) or PAT with `repo` scope
- Script will stop and prompt if credentials needed

---

## Implementation Plan

### Phase 1: Preparation & Validation
1. **Get GitHub USER_ID** for noreply email
2. **Verify/configure git identity** in repo:
   - `git config user.name "farmanullah1"`
   - `git config user.email "<USER_ID>+farmanullah1@users.noreply.github.com"`
3. **Confirm push auth** works: `gh auth status` or test push

### Phase 2: Generate Commit Plan (backfill.ps1)
Create PowerShell script that:
1. Calculates all dates from 2025-12-25 to today
2. For each day: picks N ∈ [1,10], generates N timestamps between 08:00–23:00 +0500, strictly increasing
3. Ensures no duplicate timestamps across entire run
4. For today (2026-12-02): only timestamps < current local time
5. Outputs CSV/JSON plan: `date, timestamp, commit_message, file_to_modify`

### Phase 3: Execute Commits
Loop through plan:
1. Make real change (append to `activity-log.md` or whitespace tweak to existing files)
2. Stage change
3. Commit with both `GIT_AUTHOR_DATE` and `GIT_COMMITTER_DATE` set
4. Every 200 commits: `git push origin main`
5. On push failure: `git pull --rebase origin main` then retry push

### Phase 4: Verification
Run verification commands:
```bash
git log --format='%ad' --date=short | sort | uniq -c
git log --format='%ad %cd %ae' --date=iso | head -5
git rev-list --count HEAD
```

### Phase 5: Final Report
Output summary with:
- Total commits created
- First/last commit date
- Per-day min/max commits
- Exact author email used
- Branch pushed to
- Number of push batches
- Any failures

---

## Commit Content Strategy
- **Primary**: Append to `activity-log.md` (new file) with lines like:
  `- 2026-03-14 14:22 — maintenance entry #1234`
- **Secondary** (every ~5th commit): Trivial whitespace/doc tweak to `styles.css` or `index.html`
- **Messages**: Rotate plausible messages:
  - `docs: log entry YYYY-MM-DD`
  - `chore: minor cleanup`
  - `style: tidy CSS formatting`
  - `docs: update activity log`
  - `chore: whitespace adjustment`

---

## Risk Mitigation
| Risk | Mitigation |
|------|------------|
| Email not verified | Use noreply format with confirmed USER_ID |
| Future-dated commits | Script enforces timestamps < now for today |
| Push timeout | Batch every 200 commits |
| Push rejection | Auto-retry with `pull --rebase` |
| Duplicate timestamps | Plan generates unique timestamps globally |
| Fork detection | Verified: not a fork |
| Private repo | Verified: public |

---

## Open Questions for User

1. **Confirm email**: Run `gh api user --jq '.id'` and tell me the USER_ID, or confirm you want to use a specific verified email from GitHub Settings.

2. **Proceed with ~1,887 commits?** (Under 2,500 threshold, but confirm anyway)

3. **Push auth**: Is `gh auth login` configured, or do you have a PAT ready?

4. **Keep backfill.ps1?** Plan leaves it in repo root for auditability; confirm or say delete.

---

## Plan File Location
`.kilo/plans/1796207136773-git-history-backfill-plan.md`