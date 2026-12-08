#!/usr/bin/env bash
set -Eeuo pipefail

if [[ "$(id -u)" -eq 0 ]]; then
    echo "Please run this script as a regular user, not directly as root." >&2
    exit 1
fi

echo "Admin rights are required to perform system configuration, please enter your sudo password once:"
sudo -v || exit 1

( while true; do sudo -n true 2>/dev/null || exit; sleep 60; done ) &
SUDO_KEEPALIVE_PID=$!
trap 'kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true' EXIT

run_root() {
    sudo "$@"
}

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

IS_NVIDIA=0
if lsmod | grep -qE '^(nvidia|nouveau)'; then
    IS_NVIDIA=1
fi

install_software() {
    if [[ "${LANG:-}" == *zh_CN* ]]; then
        run_root zypper --non-interactive in kmscon-pango
        run_root zypper --non-interactive in --no-recommends fcitx5-rime os-update rebootmgr
        run_root flatpak install flathub com.tencent.WeChat

    fi
    run_root sed -i -E \
    's/^[[:space:]]*enabled[[:space:]]*=.*/enabled=0/; s/^[[:space:]]*autorefresh[[:space:]]*=.*/autorefresh=0/' \
    /etc/zypp/services.d/openSUSE.service
    run_root zypper mr -da
    run_root zypper ar -p 98 -cfg 'https://mirrors.cernet.edu.cn/opensuse/tumbleweed/repo/oss/' mirror-oss
    run_root zypper ar -p 98 -cfg 'https://mirrors.cernet.edu.cn/opensuse/tumbleweed/repo/non-oss/' mirror-non-oss
    run_root zypper ar -p 98 -cfg 'https://mirrors.cernet.edu.cn/opensuse/update/tumbleweed/' mirror-factory-update

    run_root zypper ar -cfp 90 'https://mirrors.ustc.edu.cn/packman/suse/openSUSE_Tumbleweed' packman-essentials
    run_root rpm --import https://packages.microsoft.com/keys/microsoft.asc &&
    echo -e "[code]\nname=Visual Studio Code\nbaseurl=https://packages.microsoft.com/yumrepos/vscode\nenabled=1\nautorefresh=1\ntype=rpm-md\ngpgcheck=1\ngpgkey=https://packages.microsoft.com/keys/microsoft.asc" | run_root tee /etc/zypp/repos.d/vscode.repo > /dev/null
    run_root zypper addrepo https://download.opensuse.org/repositories/X11:common:Factory/openSUSE_Tumbleweed/X11:common:Factory.repo
    run_root zypper addrepo --refresh --name 'Noctalia Project' https://download.opensuse.org/repositories/home:neifua:Noctalia/openSUSE_Tumbleweed/home:neifua:Noctalia.repo
    run_root zypper addrepo https://download.opensuse.org/repositories/git:contrib-fedora:-profile:factory/openSUSE_Factory/git:contrib-fedora:-profile:factory.repo

    run_root zypper --non-interactive in firefox git fish ghostty wl-clipboard fastfetch steam gamemode mangohud adw-gtk3-theme papirus-icon-theme google-noto-fonts google-noto-coloremoji-fonts google-noto-sans-cjk-fonts fira-code-fonts mihomo ddcutil power-profiles-daemon qalculate-data upower oo7 seahorse eza noctalia-greeter xdg-desktop-portal-gtk xorg-x11-fonts-core xwayland-satellite flatpak code bibata-cursor-theme luciole clamav lynis playerctl distribution-logos-openSUSE-icons cockpit-ws-selinux cockpit-snapshots
    run_root zypper --non-interactive in --no-recommends bluez niri noctalia xdg-desktop-portal-hyprland
    run_root flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
    run_root flatpak remote-modify flathub --url=https://mirrors.cernet.edu.cn/flathub
    run_root flatpak install flathub com.usebottles.bottles
    run_root flatpak install flathub io.github.linx_systems.ClamUI
    run_root flatpak install org.gtk.Gtk3theme.adw-gtk3 
    run_root flatpak install org.gtk.Gtk3theme.adw-gtk3-dark
    run_root flatpak override --user --filesystem=~/Games com.usebottles.bottles
    run_root zypper remove ibus vim-data-common
    run_root zypper dist-upgrade --from packman-essentials --allow-vendor-change

    if [[ "$IS_NVIDIA" -eq 1 ]]; then
        run_root zypper in openSUSE-repos-NVIDIA
        run_root zypper --non-interactive in nvidia-open-driver-G07-signed-kmp-meta
    fi
}

fix_fstab() {
    run_root cp -a /etc/fstab "/etc/fstab.bak.$(date +%F)"
    run_root gawk -i inplace '
        BEGIN { OFS=" " }
        /^[[:space:]]*#/ { print; next }
        NF < 4 { print; next }
        {
            if ($3 == "btrfs") {
                keep = ""
                n = split($4, a, ",")
                for (i = 1; i <= n; i++)
                    if (a[i] ~ /^subvol=/ || a[i] ~ /^subvolid=/) keep = keep "," a[i]
                $4 = "defaults,noatime,compress=zstd:1" keep
            } else if ($3 == "ext4") {
                $4 = "defaults,noatime"
            }
            print
        }
    ' /etc/fstab
    run_root mount -a
}

user_set() {
    if [[ -d "$SCRIPT_DIR/home_base" ]]; then
        cp -rf "$SCRIPT_DIR/home_base/." "$HOME/"
    fi
    if [[ "${LANG:-}" == *zh_CN* && -d "$SCRIPT_DIR/home_add_zh" ]]; then
        cp -rf "$SCRIPT_DIR/home_add_zh/." "$HOME/"
        flatpak override --user --env=QT_IM_MODULES="wayland;fcitx" --env=QT_IM_MODULE=text-input-unstable-v3 --env=QT_QPA_PLATFORM=wayland --filesystem=~/.local/share/fcitx5:ro --filesystem=xdg-config/fcitx5:ro com.tencent.WeChat
    fi

    systemctl --user enable --now oo7-daemon

    gsettings set org.gnome.desktop.interface gtk-theme 'adw-gtk3'
    gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'

    local profile="$HOME/.profile"
    local marker="# >>> NVIDIA Wayland/GBM environment variables >>>"
    local end_marker="# <<< NVIDIA Wayland/GBM environment variables <<<"
    if [[ "$IS_NVIDIA" -eq 1 ]] && ! grep -qF "$marker" "$profile" 2>/dev/null; then
        cat >> "$profile" <<EOF

${marker}
export LIBVA_DRIVER_NAME=nvidia
export __GLX_VENDOR_LIBRARY_NAME=nvidia
export GBM_BACKEND=nvidia-drm
export NVD_BACKEND=direct
export __GL_SHADER_DISK_CACHE_SIZE=48000000000
export CUDA_DISABLE_PERF_BOOST=1
${end_marker}
EOF
    fi
}

sys_set() {
    run_root mkdir -p /root/.config
    run_root ln -sfn "$HOME/.config/gtk-3.0" /root/.config/gtk-3.0
    run_root ln -sfn "$HOME/.config/gtk-4.0" /root/.config/gtk-4.0
    run_root ln -sfn "$HOME/.nanorc" /root/.nanorc

    if [[ "${LANG:-}" == *zh_CN* ]]; then
        run_root ln -sf /usr/lib/systemd/system/kmsconvt@.service \
            /etc/systemd/system/autovt@.service
        run_root mkdir -p /etc/kmscon
        printf 'mouse\nmulti-monitor=largest\nfont-engine=pango\nfont-name=Fira Code, Noto Sans Mono CJK SC, Symbols Nerd Font Mono\nfont-size=20\n' |
            run_root tee /etc/kmscon/kmscon.conf >/dev/null
    fi

    run_root chsh -s "$(command -v fish)" "$USER"
    run_root systemctl enable --now freshclam.timer
    run_root systemctl enable --now cockpit.socket
    run_root systemctl enable --now clamd
    run_root setcap cap_net_bind_service,cap_net_admin=+ep /usr/bin/mihomo
    run_root setsebool -P antivirus_can_scan_system on
    run_root systemctl enable --now os-update.timer
    run_root plymouth-set-default-theme -R bgrt
}

firewall_set() {
    run_root firewall-cmd --permanent --zone=home --set-target=REJECT
    run_root firewall-cmd --permanent --zone=home --add-rich-rule='rule family="ipv4" source address="192.168.0.0/16" accept'
    run_root firewall-cmd --permanent --zone=home --add-rich-rule='rule service name="ssh" accept limit value="3/m"'
    run_root firewall-cmd --permanent --zone=home --add-service=http
    run_root firewall-cmd --permanent --zone=home --add-service=https
    run_root firewall-cmd --permanent --zone=home --add-port=53317/tcp
    run_root firewall-cmd --permanent --zone=home --add-port=53317/udp
    run_root systemctl enable --now firewalld
    run_root firewall-cmd --reload
    run_root firewall-cmd --set-default-zone=home
}

greetd_set() {
    run_root sed -i \
        's|^[[:space:]]*command[[:space:]]*=.*$|command = "env XCURSOR_THEME=Bibata-Modern-Classic XCURSOR_SIZE=24 /usr/bin/noctalia-greeter-session"|' \
        /etc/greetd/config.toml
    run_root mkdir -p /etc/systemd/system/multi-user.target.wants
    run_root ln -sf /usr/lib/systemd/system/greetd.service \
        /etc/systemd/system/multi-user.target.wants/greetd.service
    run_root systemctl daemon-reload
    run_root systemctl enable greetd
}

read -p "Do you want to do basic setup?(y/N) " ans
    case "$ans" in
        y|Y)
            echo ">>> Start basic setup."
            install_software
            fix_fstab
            user_set
            sys_set
            firewall_set
            greetd_set
            ;;
        *) echo ">>> skipped basic setup." ;;
    esac

echo
read -r -p "Press Enter to reboot, or press Ctrl C to cancel..."
run_root reboot
