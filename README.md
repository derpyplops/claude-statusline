# claude-statusline

My custom [Claude Code](https://claude.com/claude-code) status line.

```
◆ Opus 4.7 (1M context) │ ~/code/project │ ⎇ main ● │ $0.26 │ 14% ctx
⏱ █████████░░░░░ 69% 5h resets 18m · 7d 11%
```

**Row 1** — model · cwd · git branch (● when dirty) · session cost · context-window usage.

**Row 2** — Anthropic's actual 5-hour session quota and 7-day weekly quota, from `rate_limits` in the [statusLine stdin](https://code.claude.com/docs/en/statusline). This matches [claude.ai/settings/usage](https://claude.ai/settings/usage) exactly — it's the same number.

If `rate_limits` isn't in the stdin (non-Max, before first API response, older Claude Code), row 2 falls back to a [`ccusage`](https://github.com/ryoppippi/ccusage)-derived cost block meter. Set `CLAUDE_BLOCK_CAP_USD` to switch the fallback to a spend-vs-cap meter.

## Install

```sh
git clone https://github.com/derpyplops/claude-statusline.git ~/.claude-statusline
~/.claude-statusline/install.sh
```

The installer backs up any existing `~/.claude/settings.json` and patches `statusLine.command` to point at this script.

## Manual install

Clone anywhere, then in `~/.claude/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "~/.claude-statusline/statusline.sh"
  }
}
```

## Dependencies

- `bash`, `jq`, `awk` — required
- `ccusage` — optional, only used for the row-2 fallback when `rate_limits` is unavailable. Install with `npm i -g ccusage`.
