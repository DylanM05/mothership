# Local and remote addresses

A service can have two addresses that lead to the same server. Which one works depends on how your iPhone reaches your home network.

## At home

On your home Wi-Fi, you might use a local address like `https://server.home.arpa`. A name that works on your computer also needs to resolve on your phone. A guest Wi-Fi network can block access to other devices in the house.

## Away from home

A cellular connection usually has no route to a private home network. A VPN such as Tailscale can give your phone that route. If you already run an HTTPS reverse proxy, you can use its address and include any path prefix.

Both addresses need to reach the same instance of the service. Two servers running the same software can hold different data.

## Check your connection

1. Turn off Wi-Fi on your phone to test the remote route.
2. If you use a VPN, connect it.
3. Open the service's web address in Safari. Leave credentials out of the URL.
4. Check that you see the expected service and that the certificate is valid.

A sign-in page confirms the browser can reach the service. Its API may still need a separate token or proxy rule.

The Sonarr status integration supports Sonarr v4 and later. Once a connection has
been approved and its service identity verified, it sends the API key to that
Sonarr address to read `/api/v3/system/status`. The response identifies the
application and its version. The status check does not verify an address before
sending the key; the connection transport must do that first.

## Offline Sonarr address preview

From the welcome screen, **Preview Sonarr addresses** opens an offline preview
sheet. It accepts optional local and remote addresses—such as a home address on
port `8989` or an HTTPS reverse proxy path prefix like `/sonarr`—and displays
an inferred base URL using `AddressParser.parse` and the classification from
`AddressSafety.classify`.

The preview is strictly local and temporary:

- It does not save addresses, log input, or send network requests.
- It does not check reachability, tunnel status, service identity, or
  certificate trust, even when an address uses `https://`.
- Base URL inference drops recognized page paths (such as `/settings`), query
  strings, and fragments. Check that the inferred path prefix matches your
  setup.
- For a parsed plain HTTP home network or Tailscale address with no port, the
  field offers an explicit **Use port 8989** button. Tapping it replaces only
  that field with the inferred base URL on port `8989` (preserving IPv6 hosts
  and percent-encoded paths, while dropping recognized page paths, queries, and
  fragments). The preview never rewrites your input automatically, and never
  suggests a port for HTTPS addresses, public plain HTTP addresses, invalid
  addresses, or addresses that already specify a port.
- Plain HTTP to a public address displays a warning. Do not send credentials
  over plain HTTP to a public address; use HTTPS or a Tailscale address with an
  active tunnel.
- Plain HTTP to a Tailscale address notes that an active Tailscale tunnel is
  required before connecting.
- Leave usernames, passwords, API keys, and other secrets out of the fields,
  including in paths. Any text you type is cleared when the sheet is dismissed.

## Sonarr API key handling

Sonarr key entry is available in MothershipCore. The app currently exposes the
address preview from the welcome screen.

- Typed or pasted keys are trimmed at the ends and must contain only printable
  ASCII characters without spaces. The core preserves the key's case.
- An on-device scan produces a candidate for review. Confirm the full value
  after any corrections. A confirmed key must contain exactly 32 hexadecimal
  characters.
- An exactly empty key field can keep a valid key explicitly supplied from
  the existing connection. A field containing only whitespace is invalid.
- Key entry prepares credentials in memory. Callers supply the complete set
  of desired proxy headers every time. Pass the existing headers to keep them
  or an empty dictionary to clear them. Header names and values also reject
  literal copies of the current or previous key when it has Sonarr's
  32-character hexadecimal format. The connection flow handles address
  approval, service verification, storage, and network requests.
