# claude-statusline

My custom [Claude Code](https://claude.com/claude-code) status line.

```
◆ Opus 4.7 (1M context) │ ~/code/project │ ⎇ main ● │ $0.26 │ 14% ctx
⏱ [████░░░░░░░░░░] 28%  $0.26→$3.90 · 3h38m left
```

**Row 1** — model · cwd · git branch (● when dirty) · session cost · context-window usage (⚠ if past 200k).

**Row 2** — 5-hour billing-block meter from [`ccusage`](https://github.com/ryoppippi/ccusage). Shows elapsed %, spent-so-far → projected-total, and time remaining in the block. Set `CLAUDE_BLOCK_CAP_USD` to switch to a spend-vs-cap meter instead.

## Install

```sh
git clone https://github.com/derpyplops/claude-statusline.git ~/.claude-statusline
~/.claude-statusline/install.sh
```

The installer backs up any existing `~/.claude/statusline.sh`, symlinks this one into place, and patches `~/.claude/settings.json` to point at it.

## Manual install

Symlink or copy `statusline.sh` anywhere, then in `~/.claude/settings.json`:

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
- `ccusage` — optional, enables row 2. Install with `npm i -g ccusage`.
