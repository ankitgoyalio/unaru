# Store Kite authentication state in the operator’s home directory

macOS Keychain authorization blocked sign-in on locked Macs accessed remotely, and ad hoc builds could require approval after switching worktrees. Unaru stores the Kite Connect Application credentials in `~/.unaru/.env` and the Access Token in a separate `~/.unaru/access-token` file. One local store serves all worktrees for the same macOS user.

The files contain plaintext secrets. Unaru requires owner-only permissions on the files and their directory and writes replacements atomically. Logout can remove the Access Token while preserving the application credentials. Operators who used the Keychain store enter their application credentials again.
