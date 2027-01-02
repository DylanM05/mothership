# Sonarr machine preview

The Sonarr machine preview is an offline form for checking how Mothership combines a machine’s local and remote hosts with Sonarr port, HTTPS, base path, and per-slot override settings. Nothing is saved or sent, and it does not verify reachability, service identity, or certificates.

## Open the preview

1. Launch Mothership on the welcome screen.
2. Tap **Preview Sonarr machine**.
3. Tap **Done** (or swipe down) to close the sheet and clear every field.

## Fields and rules

- **Local host / Remote host**: Both are optional individually, but at least one machine host is required. Pasted URLs keep only the host.
- **Port**: Defaults to `8989`. Enter a number from `1` to `65535`.
- **Use HTTPS**: Chooses `https://` instead of `http://` for inherited machine addresses.
- **Base path**: Treated as decoded path text (not percent-encoded). Leave out `?`, `#`, `@`, backslashes, control characters, and `.` / `..` segments.
- **Per-slot source**: Choose **Follow machine** to inherit the machine host, or **Override** to enter a custom address for that slot. A blank override disables the slot. Use **Reset to machine address** to inherit again.
- **Resolved URL requirement**: At least one slot must resolve to a valid URL.

The preview highlights each invalid field and hides both URLs until you fix the field errors.

## Privacy and safety

- Do not enter credentials, API keys, or secrets—including in paths.
- Previewed URLs show safety warnings based on scheme and host:
  - **HTTPS scheme**: Encrypted scheme; certificates and identity are not verified offline.
  - **Home network HTTP**: Plain HTTP on a private or local address.
  - **Tailscale tunnel required**: Plain HTTP to a Tailscale address requires an active tunnel.
  - **Public plain HTTP warning**: Do not send credentials over plain HTTP to a public address.
