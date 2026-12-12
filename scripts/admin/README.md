# Scripts: admin server

A small Ubuntu 24.04 droplet that holds all the tools, the repo and the keys, so Polyclave can be built and run from anywhere with only an SSH client (a laptop or a phone). It is kept separate from any public web server, because it holds the keys to the whole cloud account.

| Script | Run as | Kind | What it does |
| --- | --- | --- | --- |
| `01-create-dev-user.sh` | root, once | CHANGES | Creates your development account with its own group and sudo, sets its sudo password, installs your SSH key for it |
| `02-harden-server.sh` | you, with `sudo` | CHANGES | Turns off root and password login over SSH, allows only your account, turns on the firewall (SSH only) and automatic security updates, sets hostname and time zone, adds swap on small droplets. Checks first that your key and sudo work |
| `03-install-tools.sh` | you, with `sudo` | CHANGES | Installs git, gh, OpenTofu, doctl, kubectl, helm, argocd, sops, age, jq, tmux and more, at pinned versions, each checked against its published checksum |
| `04-setup-github.sh` | you, no `sudo` | CHANGES (your account only) | Sets your Git identity, signs you in to GitHub with a one-time code, clones the repo into `~/github/polyclave`, creates `~/.polyclave` |
| `polyclave-banner.sh` | you | optional | Login banner. Save as `~/.polyclave-banner.sh` and add `[ -f ~/.polyclave-banner.sh ] && . ~/.polyclave-banner.sh` to `~/.bashrc` |

## Order

1. Create the droplet: Ubuntu 24.04, region sfo3, the smallest Basic size is enough, with your SSH key.
2. As root: `bash 01-create-dev-user.sh`. Keep that window open.
3. In a new window: `ssh <you>@<ip>`, then `sudo -v` to prove sudo works.
4. As yourself: `sudo bash 02-harden-server.sh`, then `sudo bash 03-install-tools.sh`, then `bash 04-setup-github.sh`.
5. Sign in to DigitalOcean for your own commands: `doctl auth init` (the scripts in `scripts/do` read the token from `~/.polyclave/do.env` and do not need this).
6. Continue with [`docs/deploy-do.md`](../../docs/deploy-do.md), step 3.

Use `tmux` for long steps: if the connection drops, the work keeps running; `tmux attach` brings it back.

If you are ever locked out, use the Recovery Console in the DigitalOcean control panel.
