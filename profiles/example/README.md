# Example profile

A profile is everything personal that dev-setup restores: dotfiles, package lists, the repos you work on,
Claude Code skills and plugins, and the settings in `profile.conf`. The tool repo stays generic; your profile
lives in its own (usually private) repo.

Start yours:

```bash
cp -r profiles/example ~/my-dev-profile && cd ~/my-dev-profile && git init
# edit profile.conf and the files below, or snapshot your current machine into it:
DEV_SETUP_PROFILE=~/my-dev-profile ~/path/to/dev-setup/lib/export.sh
```

Then `./setup-dev.sh --profile ~/my-dev-profile` (or push it to GitHub and use `--profile you/my-dev-profile`).

| Path | Used by |
|---|---|
| `profile.conf` | every step (see the comments inside) |
| `home/` | restore-files: shell and git parts |
| `ssh/config` | restore-files: ssh part (aliases only, no keys) |
| `local-bin/`, `vscode/`, `gnome/`, `texmf/`, `datagrip/` | restore-files: the matching part (optional folders) |
| `packages/` | restore-packages: `apt-manual.txt`, `snap.txt`, `uv-tools.txt`, `npm-global.txt`, `conda/*.yml` |
| `system/hosts-extra` | restore-system: lines appended to `/etc/hosts` |
| `claude/` | claude-skills (`skills/`), claude-plugins (`plugins.txt`, `marketplaces.tsv`) |
| `repos.tsv` | restore-repos: `path<TAB>remote<TAB>url`, cloned under `PROJECTS_DIR` |

Missing files and folders are fine: the matching steps or parts just don't show.
