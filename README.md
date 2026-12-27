<div align="center">

<img src="docs/app-store/icon.png" width="120" alt="GarageTracker app icon">

# GarageTracker

**Your family on one map, every vehicle's care, and every drive. Private, free, no subscriptions.**

A safe alternative to family-locator apps that make money from your location,
with a full garage built in.

[Get the app](#get-the-app) ·
[Features](#features) ·
[Privacy](#our-privacy-promise) ·
[Report a bug](https://github.com/thepixlpirate/GarageTracker/issues/new?template=bug_report.yml) ·
[Suggest a feature](https://github.com/thepixlpirate/GarageTracker/issues/new?template=feature_request.yml) ·
[Optional server](#optional-run-your-own-server)

[![iPhone app](https://github.com/thepixlpirate/GarageTracker/actions/workflows/ios.yml/badge.svg)](https://github.com/thepixlpirate/GarageTracker/actions/workflows/ios.yml)
[![Server](https://github.com/thepixlpirate/GarageTracker/actions/workflows/docker-publish.yml/badge.svg)](https://github.com/thepixlpirate/GarageTracker/actions/workflows/docker-publish.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
![iOS 17+](https://img.shields.io/badge/iOS-17%2B-1C2B45)
![watchOS 10+](https://img.shields.io/badge/watchOS-10%2B-1C2B45)

<br>

<img src="docs/garagetracker-hero.jpg" width="100%" alt="GarageTracker on iPhone: the family garage, the welcome screen, the live family map, settings and the weekly driving report">

</div>

---

## Why GarageTracker

Most family-locator apps are free because your location is the product. GarageTracker
does the same job (see your family on a map, get told when they arrive and leave, get help in an
emergency) without ads, tracking or a subscription. Your family shares through **iCloud**,
so there's nothing to set up and no account to make.

It also keeps every vehicle you own in shape: service history, reminders, fuel, documents,
recalls and live engine data from a cheap OBD2 dongle.

## Features

<table>
<tr>
<td width="50%" valign="top">

### Family map
- Everyone on one live map, with their photo, battery and speed while driving
- **Places** like Home, Work and School, with arrive and leave alerts
- The day's timeline for each person: stops, drives and how long they stayed
- **Live drive status** on your Lock Screen and Dynamic Island while someone you pick is driving
- Groups (Family, Friends, a road trip) that each see only their own people
- Invite with a link, a code or a QR code
- Pause sharing or show only your area any time

</td>
<td width="50%" valign="top">

### Safety
- **SOS**: a countdown, then your family is alerted with where you are
- **Crash detection** asks if you're OK after a hard impact
- Alerts stay on the map in red until the person who sent them says they're safe
- **Ring a phone** to find it, even on silent
- Low battery alerts with their own sound, plus your last spot before your phone dies
- Lost pets and items: your family is told only when you ask for help

</td>
</tr>
<tr>
<td valign="top">

### Garage
- Add a vehicle by scanning its VIN
- Service history with photos, receipts and shops
- Reminders by date or mileage, oil life and tire pressure checks
- Fuel log with receipt scanning and MPG
- Insurance, registration and other documents, with renewal reminders
- Recalls, costs and a resale report

</td>
<td valign="top">

### Drives
- Every drive recorded: route, distance, speed and a driving score
- Speeding, phone use, hard braking and quick starts, each shown on the route
- Replay any drive, starting right where something happened
- Weekly family driving report
- **OBD2 dongle** (optional): live engine data and check-engine codes in plain English
- Remembers where you parked

</td>
</tr>
<tr>
<td valign="top">

### Apple Watch
- A family member with a cellular Apple Watch and no iPhone can still be on the map
- Pair it by scanning a QR code on the watch
- SOS on the wrist, plus the map and everyone's status

</td>
<td valign="top">

### Everywhere on your iPhone
- Widgets for people, what's due, fill-ups and where you parked
- Siri: *"Where is Sam?"*, *"Log gas"*, *"Where did I park?"*
- Works offline with everyone's last known spot

</td>
</tr>
</table>

## Our privacy promise

- **No ads, ever.**
- **No tracking, analytics or data collection** of any kind.
- **Your locations, drives and records are never sold, shared or looked at.** They stay on your
  family's phones and in your own iCloud, or on your own server if you run one.
- **No account with us and no subscription.** Every feature is free.
- **Open source**, so anyone can check that these promises are kept.

Read the full [privacy policy](docs/app-store/privacy-policy.md).

## Get the app

GarageTracker is coming to the **App Store** for iPhone and Apple Watch. It's free, with no
in-app purchases.

Want to try it before then? Install the test build:

1. Download **GarageTracker.ipa** from the
   [test build page](https://github.com/thepixlpirate/GarageTracker/releases/tag/ios-test-build).
2. Install it with Sideloadly, AltStore or SideStore. Step-by-step help:
   [SIDELOADING.md](docs/app-store/SIDELOADING.md).
3. Open the app and tap **Get started** to start your family, or **Try the demo** to look around
   with made-up people and vehicles.

The Apple Watch app is included.

**Adding people:** on the map, tap **+**, pick who they are, then send the invite link or code.
They install GarageTracker and tap the link, or enter the code under **Have an invite code?**


## Feedback

This repository is where bugs and ideas are tracked.

- **Found a bug?** [Report it here](https://github.com/thepixlpirate/GarageTracker/issues/new?template=bug_report.yml).
- **Have an idea?** [Suggest a feature](https://github.com/thepixlpirate/GarageTracker/issues/new?template=feature_request.yml).
- See what's already been reported in [Issues](https://github.com/thepixlpirate/GarageTracker/issues).

Please leave out real names, addresses and locations when you post.

## Optional: run your own server

**You don't need a server.** GarageTracker works fully with iCloud. A server is for people who
want their family's data on hardware they own, and it adds a few extras:

- A **website** with your map and garage, on any computer or phone browser
- History kept longer than 30 days
- GPS trackers for vehicles, pets and items

It's one Docker container that runs on almost anything that's always on: a home server, a NAS,
a Raspberry Pi or a small cloud server.

<details>
<summary><b>Install the server</b></summary>

<br>

**Docker Compose**: save this as `compose.yml`, then run `docker compose up -d`.

```yaml
services:
  garagetracker:
    image: ghcr.io/thepixlpirate/garagetracker:latest
    container_name: garagetracker
    ports:
      - "8686:8686"
    volumes:
      - ./data:/data
    environment:
      TZ: "America/New_York"   # your time zone
      # PUID: "1000"           # the user and group that own ./data
      # PGID: "1000"
    restart: unless-stopped
```

**Docker run**

```sh
docker run -d --name garagetracker -p 8686:8686 \
  -v /path/to/garagetracker:/data -e TZ=America/New_York \
  --restart unless-stopped ghcr.io/thepixlpirate/garagetracker:latest
```

**Add Container (Unraid and similar)**

| Field | Value |
| --- | --- |
| Name | `GarageTracker` |
| Repository | `ghcr.io/thepixlpirate/garagetracker:latest` |
| Icon URL | `https://raw.githubusercontent.com/thepixlpirate/GarageTracker/main/docs/app-store/icon.png` |
| WebUI | `http://[IP]:[PORT:8686]` |
| Port | Container port `8686`, host port `8686` |
| Path | Container path `/data`, host path where you keep app data |
| Variables | `PUID`, `PGID` (the owner of the data folder) and `TZ` = your time zone |

</details>

<details>
<summary><b>First start</b></summary>

<br>

1. Open `http://<server-ip>:8686` and create your account.
2. Go to **Settings → System → Authentication Mode** and choose **Local**, so everyone signs in.
3. Add the rest of your household under **Settings → Users**.

</details>

<details>
<summary><b>Reach it from anywhere</b></summary>

<br>

The app has to reach your server when you're away from home too, so give it an **https**
address, for example:

- a **Cloudflare Tunnel** (free) pointing at `http://<server-ip>:8686`
- your own reverse proxy (Nginx Proxy Manager, Caddy, Traefik) with a certificate
- **Tailscale** on the server and every phone

At home only, the server's local address (like `http://192.168.1.20:8686`) works too.

</details>

<details>
<summary><b>Connect the app to your server</b></summary>

<br>

1. In the app, open **Settings → Your own server** (or **Use my own server** on the welcome screen).
2. Type your server's address and sign in, or sign in with the code from the website's
   **My driver profile → Phone app**.
3. Allow location **Always** so your family sees you when the app is closed.

Disconnecting the server later doesn't sign you out of the app.

</details>

<details>
<summary><b>Updating</b></summary>

<br>

Pull the new image and recreate the container (`docker compose pull && docker compose up -d`,
or **Apply** in your container manager). Your data in `/data` is kept.

</details>

## What's in this repository

- **The server and website** (open source): [`backend/`](backend) (FastAPI) and
  [`frontend/`](frontend) (React), published as `ghcr.io/thepixlpirate/garagetracker`.
- **Bug reports and feature ideas** for the app, in [Issues](https://github.com/thepixlpirate/GarageTracker/issues).

## Credits

GarageTracker's server is built on [MyGarage](https://github.com/homelabforge/mygarage) by
HomelabForge (MIT license); the original license notice is kept in [LICENSE](LICENSE). Its
tracking speaks the open protocol used by [Traccar](https://www.traccar.org/) (Apache 2.0).
See [NOTICE.md](NOTICE.md).
