# Plex Media Server (Docker Compose Edition)

Production-ready Plex Media Server deployment running on Docker Compose with bare-metal
hardware acceleration, RAM-buffered transcoding, local LAN discovery, and 1:1 host media path
mapping.

> [!NOTE]
>
> Tailored for the **AMD Ryzen 7 7700** processor (RDNA 2 / VCN 3.0 iGPU) with 32 GB RAM,
> leveraging host network mode and Docker `tmpfs` RAM transcoding.

---

## 1. Quick Start

### Automated Installation

Run the self-contained, idempotent installer script:

```bash
./install.plex.docker.sh
```

### Framework Invocation

Call via `require_app` from any runner script in this repository:

```bash
require_app "plex-media-server"
```

---

## 2. Architecture & Volume Mappings

All media paths match the host 1:1, allowing existing Plex SQLite databases and library indices
to resolve instantly without broken links.

| Host Path                 | Container Path           | Mode    | Purpose                               |
| :------------------------ | :----------------------- | :------ | :------------------------------------ |
| `~/.plex/plexmediaserver` | `/config`                | `rw`    | Persistent metadata & DB              |
| _(Docker `tmpfs`)_        | `/dev/shm/plex`          | `tmpfs` | 16 GB RAM transcode buffer (`1777`)   |
| _(Docker `tmpfs`)_        | `/transcode`             | `tmpfs` | Conventional transcode alias (in RAM) |
| `~/.plex/tmp`             | `~/.plex/tmp`            | `rw`    | Downloads & temp directory            |
| `/mnt/movies-1/Movies-1`  | `/mnt/movies-1/Movies-1` | `ro`    | Media library 1                       |
| `/mnt/movies-2/Movies-2`  | `/mnt/movies-2/Movies-2` | `ro`    | Media library 2                       |
| `/mnt/movies-3/Movies-3`  | `/mnt/movies-3/Movies-3` | `ro`    | Media library 3                       |
| `/mnt/movies-4/Movies-4`  | `/mnt/movies-4/Movies-4` | `ro`    | Media library 4                       |
| `/mnt/movies-5/Movies-5`  | `/mnt/movies-5/Movies-5` | `ro`    | Media library 5                       |
| `/mnt/movies-6/Movies-6`  | `/mnt/movies-6/Movies-6` | `ro`    | Media library 6                       |
| `/mnt/movies-7/Movies-7`  | `/mnt/movies-7/Movies-7` | `ro`    | Media library 7                       |
| `/mnt/movies-7/TV-Shows`  | `/mnt/movies-7/TV-Shows` | `ro`    | TV shows library                      |

> [!TIP]
>
> Both `/dev/shm/plex` and `/transcode` are mounted as Docker-managed `tmpfs` volumes
> (`size=16g,mode=1777`) in physical host RAM, so permissions remain writable across host
> reboots without requiring host-side `/dev/shm/plex` setup. RAM is allocated on demand up to
> the 16 GB cap and automatically freed when the container stops or restarts. The installer
> automatically resolves the executing username, UID, and GID at runtime, populating the
> compose file so that files are owned by your active user.

> [!NOTE]
>
> **When Does Plex Need Write (`rw`) Access to Media Folders?** Media drives are mounted
> read-only (`:ro`) by default as a safety precaution. Plex stores all metadata, posters,
> databases, and on-demand subtitle downloads in `/config`. Plex only requires write (`rw`)
> access if you explicitly utilize:
>
> 1. **Allow media deletion**: Allowing users/clients to delete movies from the UI.
> 2. **Media Optimization**: Saving optimized copies "In folder with original items".
> 3. **External Subtitle/Metadata Writers**: Third-party tools (e.g. Bazarr, Radarr) or legacy
>    agents configured to write local `.srt` or `.nfo` files directly next to video files.

### Metadata Directory Layout

Inside the container, Plex looks for:

```text
/config/Library/Application Support/Plex Media Server
```

This directly maps to:

```text
~/.plex/plexmediaserver/Library/Application Support/Plex Media Server
```

- **Existing Metadata**: Discovered immediately upon container startup.
- **Fresh Install**: Initialized cleanly under `~/.plex/plexmediaserver/` owned by your user.

---

## 3. Hardware Decoding: AMD Ryzen 7 7700 (VCN 3.0)

The AMD Ryzen 7 7700 iGPU features Video Core Next (VCN 3.0) with native hardware support for:

- **HEVC / H.265** (8-bit and 10-bit HDR)
- **H.264 / AVC**
- **VP9**

### Passthrough Configuration

Direct GPU node passthrough is configured in `docker-compose.yml`:

```yaml
devices:
  - /dev/dri:/dev/dri
group_add:
  - "${VIDEO_GID}" # Resolves to host 'video' GID (e.g. 44)
  - "${RENDER_GID}" # Resolves to host 'render' GID (e.g. 108)
```

### Plex Web Transcoder Settings

Navigate to **Settings → Transcoder** in the Plex Web interface:

1. **Transcoder temporary directory**: Set to `/dev/shm/plex` (or `/transcode`—both map
   directly to host RAM).
2. **Hardware acceleration**: Enable **"Use hardware acceleration when available"**.
3. **Hardware encoding**: Enable **"Use hardware-accelerated video encoding"**.
4. **Hardware transcoding device**: Select **AMD Radeon Graphics (VCN)** (or `Auto`).

> [!IMPORTANT]
>
> Hardware transcoding requires an active **Plex Pass** subscription. Without Plex Pass, the
> Ryzen 7 7700 will transcode via high-performance multi-threaded software decoding.

---

## 4. Local Area Network (LAN) & Auto-Discovery

The service operates in `network_mode: host` to bind directly to the server's physical network
interfaces:

- **Zero NAT Overhead**: Direct line-rate gigabit streaming for 4K remuxes.
- **GDM Discovery**: Auto-discovery on UDP ports `32410`–`32414` for Smart TVs, Apple TV, Roku,
  and Plex mobile apps on the local subnet.
- **DLNA**: Standard DLNA broadcast discovery on UDP port `1900`.

### Firewall Ports (`ufw`)

The installer automatically opens the required ports:

```bash
sudo ufw allow 32400/tcp comment 'Plex Web & Streaming'
sudo ufw allow 32410:32414/udp comment 'Plex GDM Discovery'
sudo ufw allow 1900/udp comment 'Plex DLNA'
```

### Access URL

Open any web browser on your LAN:

```text
http://<SERVER_LAN_IP>:32400/web
```

---

## 5. Smart TV & Mobile Client Connections (FRITZ!Box DNS Rebind Protection)

### Automatic Discovery (No Manual IP Needed)

Neither the **Android** app nor **Smart TV** apps (such as **Samsung Tizen**) require entering
a manual server IP address or port.

When both the Plex server and client apps are signed into the same `plex.tv` account, Plex
automatically publishes your server's local LAN address as an HTTPS hostname
(`https://<lan-ip-with-dashes>.<server-uuid>.plex.direct:32400`). Client apps fetch this URI
from `plex.tv` and connect directly over your LAN with TLS encryption.

> [!NOTE]
>
> **Why Android may work while a Smart TV fails on the same LAN:** Android phones often use
> Private DNS (DNS-over-TLS) or public DNS fallbacks, which resolve `*.plex.direct` normally.
> Smart TVs typically use your router's DNS directly—if your router blocks `*.plex.direct` via
> DNS Rebind Protection, the TV cannot resolve the server's LAN address and will fail to
> connect. Entering a raw IP manually in the TV app also fails by default because TLS
> certificates are issued for `*.plex.direct` rather than raw IP addresses, and modern TV apps
> block plain HTTP unless "Allow Insecure Connections" is enabled.

### FRITZ!Box Configuration (FRITZ!OS 8.x)

FRITZ!Box routers enable **DNS Rebind Protection** by default, which drops DNS responses that
resolve a public domain (`*.plex.direct`) to a private LAN IP (`192.168.178.x`). Add
`plex.direct` as an exception:

1. Open the FRITZ!Box web interface (`http://192.168.178.1` or `http://fritz.box`).
2. Go to **Home Network → Network** and open the **Network Settings** tab.
3. Scroll to **Advanced Network Settings** and click **Change Advanced Network Settings**.
4. Open the **DNS Filter** tab.
5. Under **DNS Rebind Protection**, click **Add Exception**.
6. Enter `plex.direct` and click **Apply**.
7. Restart the Plex app on your TV—it will automatically discover and connect to the server
   over LAN via HTTPS.

> [!TIP]
>
> **Docker Host Mode Cleanup:** Because `network_mode: host` exposes all host interfaces
> (including Docker bridge networks) to Plex, you can optionally set **Settings → Network →
> Preferred network interface** in Plex Web to your primary LAN interface (e.g., `eno1`) so
> Plex only advertises your real LAN IP to `plex.tv`.

---

## 6. Maintenance & Operations

All lifecycle operations are managed using standard Docker Compose commands:

### Check Status

```bash
docker compose -f ~/.plex/docker-compose.yml ps
```

### View Live Logs

```bash
docker compose -f ~/.plex/docker-compose.yml logs -f
```

### Restart Service

```bash
docker compose -f ~/.plex/docker-compose.yml restart
```

### Pull Updates & Recreate Container

```bash
docker compose -f ~/.plex/docker-compose.yml pull
docker compose -f ~/.plex/docker-compose.yml up -d
```
