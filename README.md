<div align="center">

<img src="https://raw.githubusercontent.com/docker/docs/main/assets/images/engine.svg" width="80" alt="Docker Engine" />

# Docker Engine Installer

**One command to install Docker on any major Linux distribution.**  
Automatic architecture detection · Interactive distro picker · Auto-rollback on failure

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)
[![Shell](https://img.shields.io/badge/Shell-Bash-green.svg)](https://www.gnu.org/software/bash/)
[![Distros](https://img.shields.io/badge/Distros-6-orange.svg)](#supported-distributions)

</div>

---

## ⚡ Quick Install

```bash
curl -fsSL https://raw.githubusercontent.com/dino1816/docker-installer/main/install.sh -o install.sh && sudo bash install.sh
```

> Downloads the script and runs it interactively — no piping into bash, so your keyboard input works correctly.

---

## 📋 What It Does

When you run the command, you get an interactive menu to pick your distro:

```
  🐋  Docker Engine Installer  ·  Multi-Distro

  Select your Linux distribution:

  [1]  🔵  Ubuntu              22.04 LTS, 24.04 LTS and newer
            arches:  x86_64  arm64  armhf  ppc64le  s390x

  [2]  🔴  Debian              Debian 11 (Bullseye), 12 (Bookworm)
            arches:  x86_64  arm64  armhf  ppc64le

  [3]  🟠  Fedora              Fedora 40, 41 and newer
            arches:  x86_64  arm64  ppc64le

  [4]  🔴  RHEL                RHEL 8, 9
            arches:  x86_64  arm64  s390x

  [5]  🟣  CentOS              CentOS Stream 8, 9
            arches:  x86_64  arm64  ppc64le

  [6]  🍓  Raspberry Pi OS     Raspberry Pi OS (Bookworm)
            arches:  armhf (32-bit only)

  [0]  🚪  Exit

  Enter choice [0-6]:
```

The installer then runs the correct steps for your distro with a live animated progress panel.

---

## ✅ Supported Distributions

| Distro | x86_64 / amd64 | arm64 / aarch64 | arm (32-bit) | ppc64le | s390x |
|--------|:--------------:|:---------------:|:------------:|:-------:|:-----:|
| **Ubuntu** | ✅ | ✅ | ✅ | ✅ | ✅ |
| **Debian** | ✅ | ✅ | ✅ | ✅ | — |
| **Fedora** | ✅ | ✅ | — | ✅ | — |
| **RHEL** | ✅ | ✅ | — | — | ✅ |
| **CentOS Stream** | ✅ | ✅ | — | ✅ | — |
| **Raspberry Pi OS** | — | — | ✅ | — | — |

---

## 🔧 Features

- **Interactive distro picker** — select your OS from a numbered menu
- **Auto architecture detection** — detects `x86_64`, `arm64`, `armhf`, `ppc64le`, `s390x` automatically and validates support before doing anything
- **Live progress panel** — animated spinner, gradient progress bar, step counter and elapsed time
- **OS verification** — confirms you picked the right distro before touching anything; wrong pick = clear error message
- **Auto-rollback on failure** — if any step fails, all files and packages placed by the installer are removed automatically, leaving your system clean
- **No Python required** — pure Bash + standard tools (`curl`, `awk`, `sed`)

---

## 📦 What Gets Installed

- `docker-ce` — Docker Engine
- `docker-ce-cli` — Docker CLI
- `containerd.io` — Container runtime
- `docker-buildx-plugin` — BuildKit support
- `docker-compose-plugin` — Docker Compose v2

---

## 🚀 Post-Install (Optional)

Run Docker without `sudo`:
```bash
sudo usermod -aG docker $USER && newgrp docker
```

Enable Docker on boot:
```bash
sudo systemctl enable docker
```

Full post-install guide: [docs.docker.com/engine/install/linux-postinstall](https://docs.docker.com/engine/install/linux-postinstall/)

---

## 📄 License

[MIT](LICENSE) — free to use, modify and distribute.

