# The vault

Some things can't go in a git repo, even a private one: SSH private keys, API keys, each project's `.env`, a VPN
password. The vault keeps them as **gpg-encrypted tarballs** on storage you already have (Google Drive by default),
so a new machine can get them back with one password.

## How it works

```
this machine                                   VAULT_REMOTE (e.g. gdrive:Backups)
────────────                                   ─────────────────────────────────
~/.ssh, API keys, ...  ─tar─gpg─▶  secrets-20261108.tar.gz.gpg  ─rclone─▶  kept, one per run
every project .env     ─tar─gpg─▶  envs-20261108.tar.gz.gpg     ─rclone─▶  kept, one per run
VPN config (root)      ─────gpg─▶  vpn.conf.gpg                 ─rclone─▶  replaced each run

new machine: setup-dev.sh downloads the newest of each, asks the password once, unpacks into ~.
```

- **Encryption:** `gpg --symmetric --cipher-algo AES256`, one password you choose. Use the same one for every file.
  Plain text never touches the disk: tar pipes straight into gpg, and gpg straight into tar.
- **Checks:** every new file is decrypted once and its entry count compared before upload. After upload the
  remote's MD5 is compared with the local one, and only then is the local copy deleted.
- **History:** each run makes a new dated file; old ones stay on the remote until you delete them.

## Setting it up

1. In your profile's `profile.conf`:
   ```bash
   VAULT_REMOTE="gdrive:Backups"           # rclone remote:path
   VAULT_SECRETS_PATHS=(.ssh .config/Code/User/settings.json .claude.json)
   # optional: a VPN whose config should travel too
   VPN_NAME="Work VPN"; VPN_CONFIG=/etc/openfortivpn/config
   ```
2. Connect rclone once (opens a browser for Google Drive):
   ```bash
   rclone config create gdrive drive scope=drive
   ```
3. Build the files (each asks for the password twice):
   ```bash
   scripts/vault-secrets.sh    # VAULT_SECRETS_PATHS + secret-looking files in ~/.config
   scripts/vault-envs.sh       # every .env under PROJECTS_DIR (not .env.example and friends)
   scripts/vault-vpn.sh        # VPN_CONFIG (needs sudo to read it)
   ```

Re-run `vault-envs.sh` whenever a `.env` changes, `vault-secrets.sh` when you add keys.

## Restoring

`setup-dev.sh` does it in the right order: `vault-secrets` after the dotfiles (so the real VS Code settings with API
keys land last), then the repos, then `vault-envs` (each `.env` back into its project), then `vault-cleanup`
deletes the downloads. Files already in `~/restore-vault` (or `VAULT_DIR`) aren't downloaded again, so you can also
fetch them by hand from the remote's web UI.

By hand, without setup-dev.sh:

```bash
gpg -d secrets-YYYYMMDD.tar.gz.gpg | tar -xzf - -C ~
gpg -d envs-YYYYMMDD.tar.gz.gpg | tar -xzf - -C ~
gpg -d vpn.conf.gpg | sudo tee /etc/openfortivpn/config >/dev/null && sudo chmod 600 /etc/openfortivpn/config
```

## If you lose the password

The files can't be opened. Keep the password in a password manager you can reach from a new machine (one that
doesn't depend on this vault), and test a restore once on a spare machine or VM.
