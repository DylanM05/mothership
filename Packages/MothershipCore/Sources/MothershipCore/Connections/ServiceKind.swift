/// Raw values are part of the saved connection format.
public enum ServiceKind: String, Codable, CaseIterable, Sendable {
    case sonarr, radarr, lidarr, metrics, sabnzbd, nzbget, qbittorrent, seerr, prowlarr, bazarr
    case plex, jellyfin, pihole, adguard, kuma, proxmox, webLink, dinghy
    case transmission, deluge, emby, ntfy, tautulli, syncthing
    case technitium, tailscale, qui, navidrome, streamystats
    case immich, audiobookshelf
    case autobrr, beszel
    case truenas, unraid
    case paperless
    case slskd
    case tdarr
    /// Also Gitea, which shares its API.
    case forgejo
    case speedtest, scrutiny
    case caddy
    case duplicati
    case komga, kavita
    case portainer, dockge
    case nextcloud, karakeep
    case wikijs
    case openWebUI = "openwebui"
    case nginxProxyManager, traefik
    case pbs, opnsense
    case healthchecks, maintainerr
    case homeAssistant, frigate
    case ollama, glances
    case freshrss, miniflux
    case komodo, unifi
    case romm, gatus
    case mealie, homebox
    case gotify, n8n
    case changedetection, bookstack
    case vikunja, linkding
    case umami, netdata
    case tandoor, shlink
    case jellystat, outline
    case photoprism, alertmanager
    case headscale, tubearchivist
    /// Also Pelican, which shares its client API.
    case pterodactyl
    case crafty
    case cliProxyAPI = "cliproxyapi"
}
