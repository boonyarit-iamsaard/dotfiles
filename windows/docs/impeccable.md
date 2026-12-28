# Impeccable maintenance

Impeccable's provider builds live in `../../shared/skills/vendor/impeccable`,
with the npm pin in `../../shared/skills/skills.json`. Windows reads that
manifest for skills and `manifests/links.json` for the five Claude agent files.
The skill roots and `$HOME\.claude\agents` stay real directories; individual
skills and agent files are linked into them.

See [the shared guide](../../shared/skills/README.md#refresh-a-vendored-payload)
for payload refreshes, licensing, executable permissions, and engine
provisioning. A refresh affects every platform and needs verification on each.
Keep upstream bytes and omit runtime caches and platform binaries. Never run the
upstream global installer over managed links.

## Install and verify

Run from `windows/`:

```powershell
.\scripts\update-skills.ps1 -NoPull
.\scripts\link-dotfiles.ps1 impeccable
.\scripts\link-dotfiles.ps1 impeccable
.\scripts\test-update-skills.ps1
.\scripts\update-skills.ps1 -Check -NoPull
.\scripts\verify-system.ps1
```

The second link command reports each Claude agent as already linked. A collision
requires inspecting ownership; the linker preserves unmanaged files.

On native Windows, provision and check both engines from the repository root:

```powershell
.\shared\skills\vendor\impeccable\codex\scripts\impeccable.cmd engine-probe
.\shared\skills\vendor\impeccable\claude\scripts\impeccable.cmd engine-probe
```

The launchers download their pinned engine on first use and verify its checksum.
Restart Codex and Claude Code after installation, then invoke `$impeccable` in
Codex or `/impeccable` in Claude Code.

## Hooks and project state

The sync installs the skill without changing Impeccable hooks. Automatic design
hooks remain an explicit project decision. Impeccable's project-owned
`PRODUCT.md`, `DESIGN.md`, and `.impeccable` state belong to that project;
follow its generated ignore guidance for caches and screenshots.

Hooks and consent are local to each machine. To enable the Claude Code hooks for
one project, back up the global settings and run these from the project root:

```powershell
Copy-Item $HOME\.claude\settings.json $HOME\.claude\settings.json.bak
$impeccable = "$HOME\.claude\skills\impeccable\scripts\impeccable.cmd"
& $impeccable hooks on
& $impeccable hooks status
```

Because Impeccable is installed as a user skill, `hooks on` writes to the global
`$HOME\.claude\settings.json`, which would run the hooks in every project. Scope
them to the project by hand:

1. Move the `SessionStart`, `PostToolUse`, and `Stop` entries that run
   `impeccable` into `hooks` in the project's `.claude/settings.local.json`.
   Keep that file ignored by Git.
2. Delete the top-level `description` that `hooks on` added to the global file.
   Compare the file with the backup, then delete the backup.
3. If `hooks on` created `.impeccable/config.json`, delete it; it holds only
   defaults. Keep one that existed before, because it may hold ignore rules.
   Consent stays in `.impeccable/config.local.json`, which `hooks on` adds to
   `.git/info/exclude` with the hook cache.
4. Run `hooks status` again. It must report `wiring .claude: wired`; the other
   harnesses stay unwired.
5. Restart Claude Code and edit a UI file. A finding or a short acknowledgement
   from `[impeccable@1]` confirms that the hook ran. Revert the edit.

The hook command is a POSIX shell test followed by the extensionless
`impeccable` launcher at an absolute `C:/Users/...` path. Claude Code runs it
through Git Bash, so leave it as written; `impeccable.cmd` is only for running
the launcher from PowerShell.

Running `hooks on` again moves the entries back to the global file and removes
them from the project, so start again from the backup. With consent recorded,
`impeccable context` can also repair stale entries by itself, so check the
global file after a skill refresh. Run `hooks status` from the project root:
from a subfolder such as `apps/web` it reports the hooks as not wired even when
they are.

## Antigravity

`.\scripts\link-dotfiles.ps1 agy` links `shared/agy/hooks.json` and
`shared/agy/impeccable-stop-hook.mjs` into `%USERPROFILE%\.gemini\config\`. See
[the shared Antigravity guide](../../shared/skills/README.md#antigravity) for
project opt-in, sandbox approval, and subagent review details.
