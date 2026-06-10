#!/usr/bin/env bash
# ================================================================
#  Docker Engine Installer  ·  Multi-Distro Bash Edition
#  Supports: Ubuntu · Debian · Fedora · RHEL · CentOS · Raspberry Pi OS
#  https://docs.docker.com/engine/install/
# ================================================================

# ── Colors & styles ───────────────────────────────────────────────────────────
R=$'\033[0m'; B=$'\033[1m'; D=$'\033[2m'
CYN=$'\033[38;2;34;211;238m'; EME=$'\033[38;2;52;211;153m'
WHT=$'\033[38;2;248;250;252m'; MUT=$'\033[38;2;100;116;139m'
DRK=$'\033[38;2;30;41;59m';   RED=$'\033[38;2;248;113;113m'
YEL=$'\033[38;2;251;191;36m'; BDR=$'\033[38;2;56;189;248m'
ORG=$'\033[38;2;251;146;60m'; PNK=$'\033[38;2;232;121;249m'
EL=$'\033[2K'

# ── State & constants ─────────────────────────────────────────────────────────
N_PANEL=8
FRAMES=(⣾ ⣽ ⣻ ⢿ ⡿ ⣟ ⣯ ⣷)
STATE_DIR=$(mktemp -d)
SPINNER_PID=""
declare -a STEP_TIMES=()
SELECTED_DISTRO=""
TOTAL_STEPS=8
CLEANUP_FN=""

# ── Cleanup ───────────────────────────────────────────────────────────────────
_cleanup() { stop_spinner 2>/dev/null || true; rm -rf "$STATE_DIR"; }
trap _cleanup EXIT INT TERM

# ── Rollback helpers ──────────────────────────────────────────────────────────
rollback_apt() {
    printf '\n  %s\n' "${YEL}${B}↩  Rolling back — removing files placed by this installer…${R}"
    rm -f /etc/apt/sources.list.d/docker.sources \
          /etc/apt/sources.list.d/docker.list 2>/dev/null || true
    rm -f /etc/apt/keyrings/docker.asc 2>/dev/null || true
    apt-get remove -y --purge \
        docker-ce docker-ce-cli containerd.io \
        docker-buildx-plugin docker-compose-plugin \
        docker-ce-rootless-extras 2>/dev/null || true
    apt-get autoremove -y 2>/dev/null || true
    apt-get update -y 2>/dev/null || true
    printf '  %s\n\n' "${EME}✦  Rollback complete — system is clean.${R}"
}

rollback_dnf() {
    printf '\n  %s\n' "${YEL}${B}↩  Rolling back — removing files placed by this installer…${R}"
    dnf remove -y \
        docker-ce docker-ce-cli containerd.io \
        docker-buildx-plugin docker-compose-plugin 2>/dev/null || true
    rm -f /etc/yum.repos.d/docker-ce.repo 2>/dev/null || true
    printf '  %s\n\n' "${EME}✦  Rollback complete — system is clean.${R}"
}

# ── Utilities ─────────────────────────────────────────────────────────────────
now_ms()   { date +%s%3N; }
get_cols() { tput cols 2>/dev/null || echo 80; }
set_sub()  { printf '%s' "$1" > "$STATE_DIR/sub"; }
run_cmd()  { "$@" > "$STATE_DIR/out" 2>&1; }

rpt() {
    local n=$1 c=$2 s="" i
    for (( i=0; i<n; i++ )); do s+="$c"; done
    printf '%s' "$s"
}

# ── Architecture helpers ──────────────────────────────────────────────────────
# Returns the Docker/apt arch name for the current machine
get_arch() {
    case "$(uname -m)" in
        x86_64)         echo "amd64"   ;;
        aarch64|arm64)  echo "arm64"   ;;
        armv7l|armhf)   echo "armhf"   ;;
        ppc64le)        echo "ppc64le" ;;
        s390x)          echo "s390x"   ;;
        *)              echo "$(uname -m)" ;;
    esac
}

# Check arch is in the supported list; print error and return 1 if not
check_arch() {
    local distro="$1" arch; arch=$(get_arch)
    local ok=0
    case "$distro" in
        ubuntu)   [[ "$arch" =~ ^(amd64|arm64|armhf|ppc64le|s390x)$  ]] && ok=1 ;;
        debian)   [[ "$arch" =~ ^(amd64|arm64|armhf|ppc64le)$        ]] && ok=1 ;;
        fedora)   [[ "$arch" =~ ^(amd64|arm64|ppc64le)$              ]] && ok=1 ;;
        centos)   [[ "$arch" =~ ^(amd64|arm64|ppc64le)$              ]] && ok=1 ;;
        rhel)     [[ "$arch" =~ ^(amd64|arm64|s390x)$                ]] && ok=1 ;;
        raspbian) [[ "$arch" == "armhf"                               ]] && ok=1 ;;
    esac
    if [[ $ok -eq 0 ]]; then
        printf 'Architecture %s is not supported for %s.\n' "$arch" "$distro" > "$STATE_DIR/out"
        printf 'See: docs.docker.com/engine/install/\n' >> "$STATE_DIR/out"
        return 1
    fi
}

# ── Gradient progress bar ─────────────────────────────────────────────────────
gbar() {
    local filled=$1 width=$2
    awk -v f="$filled" -v w="$width" '
    BEGIN {
        for (i = 0; i < w; i++) {
            t = (w > 1) ? i * 1000 / (w-1) : 0
            if (t <= 500) {
                s = t*2
                r=int(99+(56-99)*s/1000); g=int(102+(189-102)*s/1000); b=int(241+(248-241)*s/1000)
            } else {
                s = (t-500)*2
                r=int(56+(52-56)*s/1000); g=int(189+(211-189)*s/1000); b=int(248+(153-248)*s/1000)
            }
            if (i < f) printf "\033[38;2;%d;%d;%dm█",r,g,b
            else        printf "\033[38;2;30;41;59m░"
        }
        printf "\033[0m"
    }' /dev/null
}

# ── Safe state-file reader (avoids race condition between spinner and cleanup) ─
_state() {
    # _state <key> <default>
    local f="$STATE_DIR/$1"
    if [[ -f "$f" ]]; then
        cat "$f" 2>/dev/null || printf '%s' "${2:-}"
    else
        printf '%s' "${2:-}"
    fi
}

# ── Step progress dots ────────────────────────────────────────────────────────
step_dots() {
    local n=$1 tot=$2 i res=""
    for (( i=1; i<=tot; i++ )); do
        [ $i -gt 1 ] && res+=" "
        if   (( i <  n )); then res+="${EME}●${R}"
        elif (( i == n )); then res+="${CYN}◉${R}"
        else                    res+="${DRK}○${R}"
        fi
    done
    printf '%s' "$res"
}

# ── Draw live panel ───────────────────────────────────────────────────────────
draw_panel() {
    local fi n tot label sub start_ms w done_flag
    fi=$(        _state "frame"     "0")
    n=$(         _state "n"         "1")
    tot=$(       _state "tot"       "8")
    label=$(     _state "label"     "")
    sub=$(       _state "sub"       "")
    w=$(         _state "cols"      "80")
    done_flag=$( _state "done_flag" "0")
    start_ms=$(  _state "start_ms"  "$(date +%s%3N)")

    local spin="${FRAMES[$((fi % 8))]}"
    local inner=$(( w - 4 ))
    local elapms=$(( $(now_ms) - start_ms ))
    local es=$(( elapms/1000 )) ed=$(( (elapms%1000)/100 ))
    local etime="${es}.${ed}s"

    local l0="${BDR}╭$(rpt $((w-2)) '─')╮${R}"
    local l1="${BDR}│${R}$(rpt $((w-2)) ' ')${BDR}│${R}"

    local sbv="step ${n} / ${tot}"
    local rv=$(( ${#sbv} + 2 + ${#etime} ))
    local lbl="$label"
    local lmax=$(( inner - 5 - rv )); [[ $lmax -lt 1 ]] && lmax=1
    [[ ${#lbl} -gt $lmax ]] && lbl="${lbl:0:$((lmax-1))}…"
    local gap=$(( inner - 5 - ${#lbl} - rv )); [[ $gap -lt 0 ]] && gap=0
    local c2="  ${CYN}${B}${spin}${R}  ${B}${WHT}${lbl}${R}$(rpt $gap ' ')${MUT}${sbv}${R}  ${MUT}${etime}${R}"
    local l2="${BDR}│${R} ${c2} ${BDR}│${R}"

    local l3
    if [[ -n "$sub" && "$sub" != "$label" ]]; then
        local pfx="     ╰─  "
        local av=$(( inner - ${#pfx} )); [[ $av -lt 1 ]] && av=1
        local st="$sub"
        [[ ${#st} -gt $av ]] && st="${st:0:$((av-1))}…"
        local sp=$(( inner - ${#pfx} - ${#st} )); [[ $sp -lt 0 ]] && sp=0
        l3="${BDR}│${R} ${DRK}${pfx}${R}${MUT}${st}${R}$(rpt $sp ' ') ${BDR}│${R}"
    else
        l3="${BDR}│${R}$(rpt $((w-2)) ' ')${BDR}│${R}"
    fi

    local l4="${BDR}│${R}$(rpt $((w-2)) ' ')${BDR}│${R}"

    local bw=$(( inner - 10 ))
    [[ $bw -lt 4 ]] && bw=4
    local fl pct ps pp
    if [[ "$done_flag" == "1" ]]; then
        fl=$bw; pct=100; ps="100%  ${EME}Complete${R}"; pp=0
    else
        local dc=$(( bw*(n-1)/tot ))
        local sc=$(( bw/tot )); [[ $sc -lt 1 ]] && sc=1
        local lc=$(( elapms*sc/8000 )); [[ $lc -ge $sc ]] && lc=$(( sc-1 ))
        fl=$(( dc+lc )); pct=$(( fl*100/bw ))
        ps="${pct}%"; pp=$(( 6-${#ps} )); [[ $pp -lt 0 ]] && pp=0
    fi
    local bstr; bstr=$(gbar "$fl" "$bw")
    local c5
    if [[ "$done_flag" == "1" ]]; then
        c5="  ${bstr}  ${B}${CYN}${ps}${R}"
    else
        c5="  ${bstr}  ${B}${CYN}${ps}${R}$(rpt $pp ' ')"
    fi
    local l5="${BDR}│${R} ${c5} ${BDR}│${R}"

    local l6="${BDR}│${R}$(rpt $((w-2)) ' ')${BDR}│${R}"

    local dots; dots=$(step_dots "$n" "$tot")
    local dp; dp=$(printf '%s' "$dots" | sed 's/\x1b\[[0-9;]*m//g')
    local nd=$(( w - 6 - ${#dp} )); [[ $nd -lt 0 ]] && nd=0
    local l7="${BDR}╰── ${R}${dots}${BDR}$(rpt $nd '─') ╯${R}"

    local out="" i
    local lines=("$l0" "$l1" "$l2" "$l3" "$l4" "$l5" "$l6" "$l7")
    for (( i=0; i<N_PANEL; i++ )); do
        out+=$'\r'"${EL}${lines[$i]}"
        (( i < N_PANEL-1 )) && out+=$'\n'
    done
    printf '%s' "$out"
    printf '\033[%dA\r' "$((N_PANEL-1))"
}

# ── Spinner ───────────────────────────────────────────────────────────────────
_spinner_loop() {
    local fi=0
    while [[ ! -f "$STATE_DIR/stop" ]]; do
        printf '%s' "$fi" > "$STATE_DIR/frame"
        draw_panel
        fi=$(( (fi+1) % 8 ))
        sleep 0.05
    done
}

start_spinner() {
    rm -f "$STATE_DIR/stop"
    _spinner_loop &
    SPINNER_PID=$!
}

stop_spinner() {
    if [[ -n "$SPINNER_PID" ]] && kill -0 "$SPINNER_PID" 2>/dev/null; then
        touch "$STATE_DIR/stop"
        wait "$SPINNER_PID" 2>/dev/null || true
        SPINNER_PID=""
    fi
}

# ── Step runner ───────────────────────────────────────────────────────────────
run_step() {
    local n=$1 tot=$2 label=$3 fn=$4

    printf '%s' "$n"          > "$STATE_DIR/n"
    printf '%s' "$tot"        > "$STATE_DIR/tot"
    printf '%s' "$label"      > "$STATE_DIR/label"
    printf '%s' "$label"      > "$STATE_DIR/sub"
    printf '%s' "$(now_ms)"   > "$STATE_DIR/start_ms"
    printf '%s' "$(get_cols)" > "$STATE_DIR/cols"
    printf '%s' "0"           > "$STATE_DIR/done_flag"
    local t0; t0=$(now_ms)

    start_spinner
    local rc=0; "$fn" || rc=$?
    stop_spinner

    local elapms=$(( $(now_ms) - t0 ))
    local es=$(( elapms/1000 )) ed=$(( (elapms%1000)/100 ))
    local etime="${es}.${ed}s"
    STEP_TIMES+=("$elapms")

    local w; w=$(< "$STATE_DIR/cols")
    local icon lbl_c
    if [[ $rc -eq 0 ]]; then
        icon="${EME}${B}✦${R}"; lbl_c="${WHT}${label}${R}"
    else
        icon="${RED}${B}✗${R}"; lbl_c="${RED}${B}${label}${R}"
    fi

    local plain="    ${n}/${tot}  ${label}"
    local dw=$(( w - ${#plain} - ${#etime} - 4 )); [[ $dw -lt 1 ]] && dw=1
    printf $'\r'"${EL}  ${icon}  ${MUT}${n}/${tot}${R}  ${lbl_c}  ${MUT}$(rpt $dw '·')${R}  ${MUT}${etime}${R}\n"
    draw_panel

    if [[ $rc -ne 0 ]]; then
        local i; for (( i=0; i<N_PANEL; i++ )); do printf '\n'; done
        printf "\n  ${RED}${B}✗  Aborted at step %s — %s${R}\n" "$n" "$label"
        if [[ -s "$STATE_DIR/out" ]]; then
            printf "  ${RED}${D}"
            tail -4 "$STATE_DIR/out"
            printf "${R}\n"
        fi
        if [[ -n "$CLEANUP_FN" ]]; then
            "$CLEANUP_FN" 2>/dev/null || true
        fi
        printf '\n'
        exit 1
    fi
}

# ── Finish panel (100% + Complete) ────────────────────────────────────────────
finish_panel() {
    stop_spinner
    printf '%s' "1"           > "$STATE_DIR/done_flag"
    printf '%s' "$(get_cols)" > "$STATE_DIR/cols"
    draw_panel
    printf '\033[%dB\r' "$((N_PANEL-1))"
    printf '\n'
}

# ── Distro picker menu ────────────────────────────────────────────────────────
print_logo() {
    local w; w=$(get_cols)
    local now; now=$(date '+%Y-%m-%d  %H:%M')
    printf '\n'
    printf '  🐋  %s%s\n' \
        "${B}${WHT}Docker Engine Installer${R}  ${MUT}·  Multi-Distro${R}" \
        "$(rpt $(( w - 42 - ${#now} )) ' ')${MUT}${now}${R}"
    printf '%s\n' "${CYN}$(rpt $w '─')${R}"
    printf '  %s\n' "${MUT}docs.docker.com/engine/install/${R}"
    printf '%s\n' "${DRK}$(rpt $w '─')${R}"
}

# Arch support matrix (shown in menu)
arch_badges() {
    local distro="$1"
    case "$distro" in
        ubuntu)   printf '%s' "${MUT}x86_64  arm64  armhf  ppc64le  s390x${R}" ;;
        debian)   printf '%s' "${MUT}x86_64  arm64  armhf  ppc64le${R}" ;;
        fedora)   printf '%s' "${MUT}x86_64  arm64  ppc64le${R}" ;;
        centos)   printf '%s' "${MUT}x86_64  arm64  ppc64le${R}" ;;
        rhel)     printf '%s' "${MUT}x86_64  arm64  s390x${R}" ;;
        raspbian) printf '%s' "${MUT}armhf (32-bit only)${R}" ;;
    esac
}

pick_distro() {
    local w; w=$(get_cols)
    print_logo

    local -a names=( "Ubuntu" "Debian" "Fedora" "RHEL" "CentOS" "Raspberry Pi OS" )
    local -a descs=(
        "22.04 LTS, 24.04 LTS and newer"
        "Debian 11 (Bullseye), 12 (Bookworm)"
        "Fedora 40, 41 and newer"
        "RHEL 8, 9"
        "CentOS Stream 8, 9"
        "Raspberry Pi OS (Bookworm)"
    )
    local -a icons=( "🔵" "🔴" "🟠" "🔴" "🟣" "🍓" )
    local -a keys=(  "ubuntu" "debian" "fedora" "rhel" "centos" "raspbian" )

    printf '\n  %s\n\n' "${B}${WHT}Select your Linux distribution:${R}"

    local i
    for (( i=0; i<${#names[@]}; i++ )); do
        local num=$(( i+1 ))
        local arches; arches=$(arch_badges "${keys[$i]}")
        printf '  %s  %s%-20s%s  %s\n' \
            "${BDR}[${B}${WHT}${num}${R}${BDR}]${R}" \
            "${icons[$i]}  ${B}${WHT}" "${names[$i]}" "${R}" \
            "${MUT}${descs[$i]}${R}"
        printf '            %s  %s\n' "${DRK}arches:${R}" "$arches"
    done

    printf '  %s  %s%-20s%s  %s\n' \
        "${BDR}[${B}${WHT}0${R}${BDR}]${R}" \
        "🚪  ${MUT}" "Exit" "${R}" \
        "${DRK}Quit the installer${R}"
    printf '\n%s\n\n' "${DRK}$(rpt $w '─')${R}"
    printf '  %s ' "${CYN}Enter choice [0-6]:${R}"

    local choice
    while true; do
        read -r choice < /dev/tty
        case "$choice" in
            0) printf '\n  %s\n\n' "${MUT}Bye!${R}"; exit 0 ;;
            1) SELECTED_DISTRO="ubuntu"   ; break ;;
            2) SELECTED_DISTRO="debian"   ; break ;;
            3) SELECTED_DISTRO="fedora"   ; break ;;
            4) SELECTED_DISTRO="rhel"     ; break ;;
            5) SELECTED_DISTRO="centos"   ; break ;;
            6) SELECTED_DISTRO="raspbian" ; break ;;
            *) printf '  %s ' "${YEL}Invalid — enter 0-6:${R}" ;;
        esac
    done

    printf '\n'
}


# ── Header & success banner ───────────────────────────────────────────────────
print_header() {
    local label="$1" url="$2" arch; arch=$(get_arch)
    local w; w=$(get_cols)
    local now; now=$(date '+%Y-%m-%d  %H:%M')
    local title="  🐋  Docker Engine Installer  ·  for ${label}  ·  ${arch}"
    local gap=$(( w - ${#title} - ${#now} + 20 )); [[ $gap -lt 1 ]] && gap=1
    printf '\n  🐋  %s%s\n' \
        "${B}${WHT}Docker Engine Installer${R}  ${MUT}·  for ${label}  ·  ${CYN}${arch}${R}" \
        "$(rpt $gap ' ')${MUT}${now}${R}"
    printf '%s\n'   "${CYN}$(rpt $w '─')${R}"
    printf '  %s\n' "${MUT}${url}${R}"
    printf '%s\n\n' "${DRK}$(rpt $w '─')${R}"
}

print_success() {
    local label="$1"
    local w; w=$(get_cols)
    local tms=0
    for t in "${STEP_TIMES[@]}"; do (( tms += t )); done
    local ts=$(( tms/1000 )) td=$(( (tms%1000)/100 ))
    local nsteps="${#STEP_TIMES[@]}"

    printf '\n%s\n\n' "${EME}$(rpt $w '─')${R}"
    printf '  %s\n' "${EME}${B}✦${R}  ${B}${WHT}Docker Engine installed successfully on ${label}!${R}"
    printf '     %s\n\n' "${MUT}${nsteps} steps · ${ts}.${td}s total${R}"
    printf '%s\n' "${EME}$(rpt $w '─')${R}"
    printf '\n  %s\n' "${B}${WHT}Optional next steps:${R}"
    printf '\n  %s  Run Docker %s\n       %s\n' \
        "${CYN}◆${R}" "${WHT}without sudo${R}" \
        "${YEL}sudo usermod -aG docker \$USER && newgrp docker${R}"
    printf '\n  %s  Enable Docker on %s\n       %s\n' \
        "${CYN}◆${R}" "${WHT}boot${R}" \
        "${YEL}sudo systemctl enable docker${R}"
    printf '\n  %s  %s\n       %s\n\n' \
        "${CYN}◆${R}" "${WHT}Post-install guide${R}" \
        "${MUT}docs.docker.com/engine/install/linux-postinstall/${R}"
}

# ════════════════════════════════════════════════════════════════════════════════
#  SHARED STEPS
# ════════════════════════════════════════════════════════════════════════════════
step_root() {
    [[ $(id -u) -eq 0 ]] || {
        printf 'Run with: sudo bash install_docker.sh\n' > "$STATE_DIR/out"
        return 1
    }
    set_sub "Running as root ✓"
}

step_verify() {
    set_sub "Running hello-world container"
    run_cmd docker run hello-world || return 1
    set_sub "hello-world ran successfully ✓"
}

# ════════════════════════════════════════════════════════════════════════════════
#  UBUNTU  ·  amd64, arm64, armhf, ppc64le, s390x
# ════════════════════════════════════════════════════════════════════════════════
ubuntu_step_os() {
    set_sub "Reading /etc/os-release"
    local id; id=$(grep -i '^ID=' /etc/os-release 2>/dev/null | cut -d= -f2 | tr -d '"')
    [[ "${id,,}" == "ubuntu" ]] || {
        printf 'Expected ubuntu, got: %s\n' "$id" > "$STATE_DIR/out"; return 1
    }
    check_arch "ubuntu" || return 1
    local cn; cn=$(. /etc/os-release && echo "${UBUNTU_CODENAME:-${VERSION_CODENAME:-unknown}}")
    set_sub "Ubuntu ${cn} · $(get_arch)"
}

ubuntu_step_conflicts() {
    local pkgs=(docker.io docker-compose docker-compose-v2 docker-doc podman-docker containerd runc)
    local found=()
    for p in "${pkgs[@]}"; do dpkg -s "$p" &>/dev/null && found+=("$p") || true; done
    if [[ ${#found[@]} -gt 0 ]]; then
        set_sub "Removing ${#found[@]} conflict(s)"
        run_cmd apt-get remove -y "${found[@]}" || return 1
    else
        set_sub "No conflicts — clean slate"
    fi
}

ubuntu_step_prereqs() {
    set_sub "Refreshing apt cache"
    run_cmd apt-get update -y || return 1
    set_sub "Installing ca-certificates & curl"
    run_cmd apt-get install -y ca-certificates curl || return 1
}

ubuntu_step_gpg() {
    set_sub "Creating /etc/apt/keyrings"
    run_cmd install -m 0755 -d /etc/apt/keyrings || return 1
    set_sub "Downloading Docker GPG key"
    run_cmd curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
        -o /etc/apt/keyrings/docker.asc || return 1
    run_cmd chmod a+r /etc/apt/keyrings/docker.asc || return 1
}

ubuntu_step_repo() {
    local cn arch
    cn=$(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") || return 1
    arch=$(get_arch)
    set_sub "Writing sources for ${cn} (${arch})"
    cat > /etc/apt/sources.list.d/docker.sources <<EOF || return 1
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: ${cn}
Components: stable
Architectures: ${arch}
Signed-By: /etc/apt/keyrings/docker.asc
EOF
    set_sub "Refreshing apt (Docker repo added)"
    run_cmd apt-get update -y || return 1
}

ubuntu_step_install() {
    set_sub "Installing docker-ce & plugins"
    run_cmd apt-get install -y \
        docker-ce docker-ce-cli containerd.io \
        docker-buildx-plugin docker-compose-plugin || return 1
    set_sub "Packages installed ✓"
}

run_ubuntu() {
    CLEANUP_FN="rollback_apt"
    local T=8
    print_header "Ubuntu" "docs.docker.com/engine/install/ubuntu/"
    draw_panel
    run_step 1 $T "Check root privileges"       step_root
    run_step 2 $T "Verify Ubuntu OS & arch"     ubuntu_step_os
    run_step 3 $T "Remove conflicting packages" ubuntu_step_conflicts
    run_step 4 $T "Install prerequisites"       ubuntu_step_prereqs
    run_step 5 $T "Add Docker GPG key"          ubuntu_step_gpg
    run_step 6 $T "Add Docker apt repository"   ubuntu_step_repo
    run_step 7 $T "Install Docker Engine"       ubuntu_step_install
    run_step 8 $T "Verify installation"         step_verify
    finish_panel; print_success "Ubuntu"
}

# ════════════════════════════════════════════════════════════════════════════════
#  DEBIAN  ·  amd64, arm64, armhf, ppc64le
# ════════════════════════════════════════════════════════════════════════════════
debian_step_os() {
    set_sub "Reading /etc/os-release"
    local id; id=$(grep -i '^ID=' /etc/os-release 2>/dev/null | cut -d= -f2 | tr -d '"')
    [[ "${id,,}" == "debian" ]] || {
        printf 'Expected debian, got: %s\n' "$id" > "$STATE_DIR/out"; return 1
    }
    check_arch "debian" || return 1
    local cn; cn=$(. /etc/os-release && echo "${VERSION_CODENAME:-unknown}")
    set_sub "Debian ${cn} · $(get_arch)"
}

debian_step_conflicts() {
    local pkgs=(docker.io docker-compose docker-compose-v2 docker-doc podman-docker containerd runc)
    local found=()
    for p in "${pkgs[@]}"; do dpkg -s "$p" &>/dev/null && found+=("$p") || true; done
    if [[ ${#found[@]} -gt 0 ]]; then
        set_sub "Removing ${#found[@]} conflict(s)"
        run_cmd apt-get remove -y "${found[@]}" || return 1
    else
        set_sub "No conflicts — clean slate"
    fi
}

debian_step_prereqs() {
    set_sub "Refreshing apt cache"
    run_cmd apt-get update -y || return 1
    set_sub "Installing ca-certificates & curl"
    run_cmd apt-get install -y ca-certificates curl || return 1
}

debian_step_gpg() {
    set_sub "Creating /etc/apt/keyrings"
    run_cmd install -m 0755 -d /etc/apt/keyrings || return 1
    set_sub "Downloading Docker GPG key"
    run_cmd curl -fsSL https://download.docker.com/linux/debian/gpg \
        -o /etc/apt/keyrings/docker.asc || return 1
    run_cmd chmod a+r /etc/apt/keyrings/docker.asc || return 1
}

debian_step_repo() {
    local cn arch
    cn=$(. /etc/os-release && echo "${VERSION_CODENAME}") || return 1
    arch=$(get_arch)
    set_sub "Writing sources for ${cn} (${arch})"
    cat > /etc/apt/sources.list.d/docker.sources <<EOF || return 1
Types: deb
URIs: https://download.docker.com/linux/debian
Suites: ${cn}
Components: stable
Architectures: ${arch}
Signed-By: /etc/apt/keyrings/docker.asc
EOF
    set_sub "Refreshing apt (Docker repo added)"
    run_cmd apt-get update -y || return 1
}

debian_step_install() {
    set_sub "Installing docker-ce & plugins"
    run_cmd apt-get install -y \
        docker-ce docker-ce-cli containerd.io \
        docker-buildx-plugin docker-compose-plugin || return 1
    set_sub "Packages installed ✓"
}

run_debian() {
    CLEANUP_FN="rollback_apt"
    local T=8
    print_header "Debian" "docs.docker.com/engine/install/debian/"
    draw_panel
    run_step 1 $T "Check root privileges"       step_root
    run_step 2 $T "Verify Debian OS & arch"     debian_step_os
    run_step 3 $T "Remove conflicting packages" debian_step_conflicts
    run_step 4 $T "Install prerequisites"       debian_step_prereqs
    run_step 5 $T "Add Docker GPG key"          debian_step_gpg
    run_step 6 $T "Add Docker apt repository"   debian_step_repo
    run_step 7 $T "Install Docker Engine"       debian_step_install
    run_step 8 $T "Verify installation"         step_verify
    finish_panel; print_success "Debian"
}

# ════════════════════════════════════════════════════════════════════════════════
#  FEDORA  ·  amd64, arm64, ppc64le
# ════════════════════════════════════════════════════════════════════════════════
fedora_step_os() {
    set_sub "Reading /etc/os-release"
    local id; id=$(grep -i '^ID=' /etc/os-release 2>/dev/null | cut -d= -f2 | tr -d '"')
    [[ "${id,,}" == "fedora" ]] || {
        printf 'Expected fedora, got: %s\n' "$id" > "$STATE_DIR/out"; return 1
    }
    check_arch "fedora" || return 1
    local ver; ver=$(grep -i '^VERSION_ID=' /etc/os-release | cut -d= -f2 | tr -d '"')
    set_sub "Fedora ${ver} · $(get_arch)"
}

fedora_step_conflicts() {
    set_sub "Removing old Docker packages"
    run_cmd dnf remove -y docker docker-client docker-client-latest \
        docker-common docker-latest docker-latest-logrotate \
        docker-logrotate docker-selinux docker-engine-selinux docker-engine 2>/dev/null || true
    set_sub "Old packages removed"
}

fedora_step_prereqs() {
    set_sub "Installing dnf-plugins-core"
    run_cmd dnf install -y dnf-plugins-core || return 1
    set_sub "dnf-plugins-core installed ✓"
}

fedora_step_repo() {
    set_sub "Adding Docker CE repo"
    run_cmd dnf config-manager --add-repo \
        https://download.docker.com/linux/fedora/docker-ce.repo || return 1
    set_sub "Docker repo added ✓"
}

fedora_step_install() {
    set_sub "Installing docker-ce & plugins"
    run_cmd dnf install -y \
        docker-ce docker-ce-cli containerd.io \
        docker-buildx-plugin docker-compose-plugin || return 1
    set_sub "Packages installed ✓"
}

fedora_step_start() {
    set_sub "Enabling & starting Docker daemon"
    run_cmd systemctl enable --now docker || return 1
    set_sub "Docker daemon running ✓"
}

run_fedora() {
    CLEANUP_FN="rollback_dnf"
    local T=7
    print_header "Fedora" "docs.docker.com/engine/install/fedora/"
    draw_panel
    run_step 1 $T "Check root privileges"   step_root
    run_step 2 $T "Verify Fedora OS & arch" fedora_step_os
    run_step 3 $T "Remove old packages"     fedora_step_conflicts
    run_step 4 $T "Install prerequisites"   fedora_step_prereqs
    run_step 5 $T "Add Docker repository"   fedora_step_repo
    run_step 6 $T "Install Docker Engine"   fedora_step_install
    run_step 7 $T "Start Docker daemon"     fedora_step_start
    finish_panel; print_success "Fedora"
}

# ════════════════════════════════════════════════════════════════════════════════
#  RHEL  ·  amd64, arm64, s390x
# ════════════════════════════════════════════════════════════════════════════════
rhel_step_os() {
    set_sub "Reading /etc/os-release"
    local id; id=$(grep -i '^ID=' /etc/os-release 2>/dev/null | cut -d= -f2 | tr -d '"')
    case "${id,,}" in
        rhel) ;;
        *) printf 'Expected rhel, got: %s\n' "$id" > "$STATE_DIR/out"; return 1 ;;
    esac
    check_arch "rhel" || return 1
    local ver; ver=$(grep -i '^VERSION_ID=' /etc/os-release | cut -d= -f2 | tr -d '"')
    set_sub "RHEL ${ver} · $(get_arch)"
}

rhel_step_conflicts() {
    set_sub "Removing old Docker packages"
    run_cmd dnf remove -y docker docker-client docker-client-latest \
        docker-common docker-latest docker-latest-logrotate \
        docker-logrotate docker-engine podman runc 2>/dev/null || true
    set_sub "Old packages removed"
}

rhel_step_prereqs() {
    set_sub "Installing yum-utils"
    run_cmd dnf install -y yum-utils || return 1
    set_sub "yum-utils installed ✓"
}

rhel_step_repo() {
    set_sub "Adding Docker CE repo"
    run_cmd dnf config-manager --add-repo \
        https://download.docker.com/linux/rhel/docker-ce.repo || return 1
    set_sub "Docker repo added ✓"
}

rhel_step_install() {
    set_sub "Installing docker-ce & plugins"
    run_cmd dnf install -y \
        docker-ce docker-ce-cli containerd.io \
        docker-buildx-plugin docker-compose-plugin || return 1
    set_sub "Packages installed ✓"
}

rhel_step_start() {
    set_sub "Enabling & starting Docker daemon"
    run_cmd systemctl enable --now docker || return 1
    set_sub "Docker daemon running ✓"
}

run_rhel() {
    CLEANUP_FN="rollback_dnf"
    local T=7
    print_header "RHEL" "docs.docker.com/engine/install/rhel/"
    draw_panel
    run_step 1 $T "Check root privileges"  step_root
    run_step 2 $T "Verify RHEL OS & arch"  rhel_step_os
    run_step 3 $T "Remove old packages"    rhel_step_conflicts
    run_step 4 $T "Install prerequisites"  rhel_step_prereqs
    run_step 5 $T "Add Docker repository"  rhel_step_repo
    run_step 6 $T "Install Docker Engine"  rhel_step_install
    run_step 7 $T "Start Docker daemon"    rhel_step_start
    finish_panel; print_success "RHEL"
}

# ════════════════════════════════════════════════════════════════════════════════
#  CENTOS STREAM  ·  amd64, arm64, ppc64le
# ════════════════════════════════════════════════════════════════════════════════
centos_step_os() {
    set_sub "Reading /etc/os-release"
    local id; id=$(grep -i '^ID=' /etc/os-release 2>/dev/null | cut -d= -f2 | tr -d '"')
    case "${id,,}" in
        centos|"centos stream") ;;
        *) printf 'Expected centos, got: %s\n' "$id" > "$STATE_DIR/out"; return 1 ;;
    esac
    check_arch "centos" || return 1
    local ver; ver=$(grep -i '^VERSION_ID=' /etc/os-release | cut -d= -f2 | tr -d '"')
    set_sub "CentOS Stream ${ver} · $(get_arch)"
}

centos_step_conflicts() {
    set_sub "Removing old Docker packages"
    run_cmd dnf remove -y docker docker-client docker-client-latest \
        docker-common docker-latest docker-latest-logrotate \
        docker-logrotate docker-engine podman runc 2>/dev/null || true
    set_sub "Old packages removed"
}

centos_step_prereqs() {
    set_sub "Installing yum-utils"
    run_cmd dnf install -y yum-utils || return 1
    set_sub "yum-utils installed ✓"
}

centos_step_repo() {
    set_sub "Adding Docker CE repo"
    run_cmd dnf config-manager --add-repo \
        https://download.docker.com/linux/centos/docker-ce.repo || return 1
    set_sub "Docker repo added ✓"
}

centos_step_install() {
    set_sub "Installing docker-ce & plugins"
    run_cmd dnf install -y \
        docker-ce docker-ce-cli containerd.io \
        docker-buildx-plugin docker-compose-plugin || return 1
    set_sub "Packages installed ✓"
}

centos_step_start() {
    set_sub "Enabling & starting Docker daemon"
    run_cmd systemctl enable --now docker || return 1
    set_sub "Docker daemon running ✓"
}

run_centos() {
    CLEANUP_FN="rollback_dnf"
    local T=7
    print_header "CentOS Stream" "docs.docker.com/engine/install/centos/"
    draw_panel
    run_step 1 $T "Check root privileges"     step_root
    run_step 2 $T "Verify CentOS OS & arch"   centos_step_os
    run_step 3 $T "Remove old packages"       centos_step_conflicts
    run_step 4 $T "Install prerequisites"     centos_step_prereqs
    run_step 5 $T "Add Docker repository"     centos_step_repo
    run_step 6 $T "Install Docker Engine"     centos_step_install
    run_step 7 $T "Start Docker daemon"       centos_step_start
    finish_panel; print_success "CentOS Stream"
}

# ════════════════════════════════════════════════════════════════════════════════
#  RASPBERRY PI OS  ·  armhf (32-bit only)
# ════════════════════════════════════════════════════════════════════════════════
raspi_step_os() {
    set_sub "Reading /etc/os-release"
    local id; id=$(grep -i '^ID=' /etc/os-release 2>/dev/null | cut -d= -f2 | tr -d '"')
    # Must be raspbian or plain debian — Ubuntu also has ID_LIKE=debian so check ID directly
    case "${id,,}" in
        raspbian|debian) ;;
        *)
            printf 'Not Raspberry Pi OS (ID=%s).\nSelect Ubuntu (1) or Debian (2) instead.\n' \
                "$id" > "$STATE_DIR/out"
            return 1 ;;
    esac
    # Extra guard: reject Ubuntu even if it reports ID=debian
    local name; name=$(grep -i '^NAME=' /etc/os-release 2>/dev/null | cut -d= -f2 | tr -d '"')
    if [[ "${name,,}" == *ubuntu* ]]; then
        printf 'Detected Ubuntu, not Raspberry Pi OS.\nChoose option 1 (Ubuntu) instead.\n' \
            > "$STATE_DIR/out"
        return 1
    fi
    check_arch "raspbian" || return 1
    local cn; cn=$(. /etc/os-release && echo "${VERSION_CODENAME:-unknown}")
    set_sub "Raspberry Pi OS (${cn}) · $(get_arch)"
}

raspi_step_conflicts() {
    local pkgs=(docker.io docker-compose docker-compose-v2 docker-doc podman-docker containerd runc)
    local found=()
    for p in "${pkgs[@]}"; do dpkg -s "$p" &>/dev/null && found+=("$p") || true; done
    if [[ ${#found[@]} -gt 0 ]]; then
        set_sub "Removing ${#found[@]} conflict(s)"
        run_cmd apt-get remove -y "${found[@]}" || return 1
    else
        set_sub "No conflicts — clean slate"
    fi
}

raspi_step_prereqs() {
    set_sub "Refreshing apt cache"
    run_cmd apt-get update -y || return 1
    set_sub "Installing ca-certificates & curl"
    run_cmd apt-get install -y ca-certificates curl || return 1
}

raspi_step_gpg() {
    set_sub "Creating /etc/apt/keyrings"
    run_cmd install -m 0755 -d /etc/apt/keyrings || return 1
    set_sub "Downloading Docker GPG key"
    run_cmd curl -fsSL https://download.docker.com/linux/raspbian/gpg \
        -o /etc/apt/keyrings/docker.asc || return 1
    run_cmd chmod a+r /etc/apt/keyrings/docker.asc || return 1
}

raspi_step_repo() {
    local cn arch
    cn=$(. /etc/os-release && echo "${VERSION_CODENAME}") || return 1
    arch=$(get_arch)
    set_sub "Writing sources for ${cn} (${arch})"
    cat > /etc/apt/sources.list.d/docker.list <<EOF || return 1
deb [arch=${arch} signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/raspbian ${cn} stable
EOF
    set_sub "Refreshing apt (Docker repo added)"
    run_cmd apt-get update -y || return 1
}

raspi_step_install() {
    set_sub "Installing docker-ce & plugins"
    run_cmd apt-get install -y \
        docker-ce docker-ce-cli containerd.io \
        docker-buildx-plugin docker-compose-plugin || return 1
    set_sub "Packages installed ✓"
}

run_raspbian() {
    CLEANUP_FN="rollback_apt"
    local T=8
    print_header "Raspberry Pi OS" "docs.docker.com/engine/install/raspberry-pi-os/"
    draw_panel
    run_step 1 $T "Check root privileges"       step_root
    run_step 2 $T "Verify Raspberry Pi OS"      raspi_step_os
    run_step 3 $T "Remove conflicting packages" raspi_step_conflicts
    run_step 4 $T "Install prerequisites"       raspi_step_prereqs
    run_step 5 $T "Add Docker GPG key"          raspi_step_gpg
    run_step 6 $T "Add Docker apt repository"   raspi_step_repo
    run_step 7 $T "Install Docker Engine"       raspi_step_install
    run_step 8 $T "Verify installation"         step_verify
    finish_panel; print_success "Raspberry Pi OS"
}

# ── Main ──────────────────────────────────────────────────────────────────────
main() {
    pick_distro
    case "$SELECTED_DISTRO" in
        ubuntu)   run_ubuntu   ;;
        debian)   run_debian   ;;
        fedora)   run_fedora   ;;
        rhel)     run_rhel     ;;
        centos)   run_centos   ;;
        raspbian) run_raspbian ;;
    esac
}

main
