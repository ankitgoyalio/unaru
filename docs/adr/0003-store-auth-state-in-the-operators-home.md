# Store Kite authentication state in the operator’s home directory

macOS Keychain authorization blocked sign-in on locked Macs accessed remotely, and ad hoc builds could require approval after switching worktrees. Unaru stores the Kite Connect Application credentials in `~/.unaru/.env` and the Access Token in a separate `~/.unaru/access-token` file. One local store serves all worktrees for the same macOS user.

The files contain plaintext secrets. Unaru requires owner-only permissions on the files and their directory and writes replacements atomically. Logout can remove the Access Token while preserving the application credentials. Operators who used the Keychain store enter their application credentials again.

The store rejects extended macOS ACLs because an ACL can grant access beyond the POSIX mode bits. Auth commands hold a per-user lock across local changes, Kite requests, and browser sign-in. Otherwise, a delayed response for an older session could clear a newer Access Token. The Kite client returns an absent value only for a definitive Kite token rejection. Temporary failures propagate as errors so the saved session can be retried.
