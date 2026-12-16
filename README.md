# Alex's profile

## Usage

Run setup as your normal user on macOS or Ubuntu 24.04 or later.

```bash
git clone https://github.com/alexwilliams0712/profile.git
cd profile
source setup_entry.sh
```

Setup configures the current machine and advances a clean `main` checkout to
the latest version when it can fast-forward.

Setup output is stored privately at
`${XDG_STATE_HOME:-$HOME/.local/state}/profile/setup/latest.log`. Override the
directory with an absolute `PROFILE_SETUP_LOG_DIR`.
