#!/usr/bin/env bash
set -euo pipefail

# Desktop-specific rootfs setup on top of the shared Fedora base image.
# Runs as root inside the Fedora build container with /work bind-mounted and
# the base ext4 image mounted at /work/rootfs.
ROOTFS=/work/rootfs
DESKTOP="${DESKTOP:?DESKTOP is required}"
RELEASEVER="${RELEASEVER:?RELEASEVER is required}"
KERNEL_TRACK="${KERNEL_TRACK:?KERNEL_TRACK is required}"
KERNEL_CHANNEL="${KERNEL_CHANNEL:?KERNEL_CHANNEL is required}"
KERNEL_RELEASE="${KERNEL_RELEASE:?KERNEL_RELEASE is required}"
KERNEL_NEVRA="${KERNEL_NEVRA:?KERNEL_NEVRA is required}"

case "$KERNEL_CHANNEL" in
    stable) EXPECTED_TRACK=7.4 ;;
    lts) EXPECTED_TRACK=7.3 ;;
    *) echo "ERROR: unknown KERNEL_CHANNEL '$KERNEL_CHANNEL'" >&2; exit 1 ;;
esac
[ "$KERNEL_TRACK" = "$EXPECTED_TRACK" ] || {
    echo "ERROR: KERNEL_CHANNEL '$KERNEL_CHANNEL' does not match KERNEL_TRACK '$KERNEL_TRACK' (expected $EXPECTED_TRACK)" >&2
    exit 1
}
NABU_REPO_URL="https://kumar-jy.github.io/nabu-pkgs/${KERNEL_CHANNEL}/"

files_equal() {
    local a b
    IFS= read -r -d '' a < "$1" || true
    IFS= read -r -d '' b < "$2" || true
    [ "$a" = "$b" ]
}

cleanup() {
    umount -lf "$ROOTFS/dev/pts" "$ROOTFS/dev" "$ROOTFS/sys" "$ROOTFS/proc" 2>/dev/null || true
}
trap cleanup EXIT

mount --bind /proc "$ROOTFS/proc"
mount --bind /sys "$ROOTFS/sys"
mount --bind /dev "$ROOTFS/dev"
mount --bind /dev/pts "$ROOTFS/dev/pts"

printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > "$ROOTFS/etc/resolv.conf"

if [ "$DESKTOP" = "kde" ]; then
    DESKTOP_PACKAGES=(
        kcm-plasmalogin plasma-desktop plasma-login-manager
        plasma-setup plasma-workspace kwin plasma-keyboard
        kscreen kscreenlocker plasma-breeze breeze-icon-theme breeze-gtk aurorae
        kde-settings kde-settings-plasmalogin kde-settings-pulseaudio
        kde-gtk-config polkit-kde
        plasma-nm plasma-pa bluedevil plasma-systemmonitor powerdevil
        plasma-browser-integration kinfocenter kwalletmanager5 pam-kwallet
        plasma-discover plasma-discover-notifier
        plasma-discover-flatpak plasma-discover-packagekit
        plasma-discover-offline-updates flatpak flatpak-kcm
        konsole dolphin ark kwrite kate spectacle gwenview okular kcalc
        kde-connect kdeplasma-addons kdegraphics-thumbnailers
        qt6-qtimageformats qt6-qtsvg kio-extras kio-fuse xdg-user-dirs
        xdg-desktop-portal xdg-desktop-portal-kde
    )
    DESKTOP_PACKAGES+=(plasma-keyboard-full-layout)
elif [ "$DESKTOP" = "plasma-mobile" ]; then
    DESKTOP_PACKAGES=(
        plasma-mobile plasma-mobile-sounds plasma-setup plasma-settings
        plasma-login-manager kcm-plasmalogin kde-settings-plasmalogin
        plasma-workspace kwin plasma-keyboard
        kscreen plasma-breeze breeze-icon-theme
        kde-settings kde-settings-pulseaudio
        plasma-nm plasma-pa bluedevil powerdevil kio-extras kio-fuse
        plasma-discover plasma-discover-notifier
        plasma-discover-flatpak plasma-discover-packagekit
        plasma-discover-offline-updates flatpak flatpak-kcm
        xdg-desktop-portal xdg-desktop-portal-kde polkit-kde
        angelfish qmlkonsole plasma-camera kclock koko
        dolphin okular kalk krecorder
        qt6-qtimageformats qt6-qtsvg xdg-user-dirs
    )
    DESKTOP_PACKAGES+=(plasma-keyboard-full-layout)
elif [ "$DESKTOP" = "gnome" ]; then
    DESKTOP_PACKAGES=(
        gdm gnome-shell gnome-session-wayland-session
        gnome-settings-daemon gnome-control-center
        gnome-keyring gnome-keyring-pam gnome-backgrounds
        gnome-shell-extension-background-logo
        gnome-software gnome-software-fedora-langpacks flatpak
        evolution-data-server loupe evince gnome-calculator
        gnome-system-monitor gnome-disk-utility gnome-tweaks file-roller
        gvfs-mtp gvfs-smb gvfs-fuse xdg-user-dirs
        dconf polkit nautilus ptyxis gnome-text-editor
        xdg-desktop-portal xdg-desktop-portal-gnome
        xdg-desktop-portal-gtk
        xdg-user-dirs-gtk glib-networking gnome-bluetooth
    )
else
    echo "ERROR: unknown DESKTOP '$DESKTOP'" >&2
    exit 1
fi

DNF_REPO_ARGS=()
if [ "$DESKTOP" = "kde" ] || [ "$DESKTOP" = "plasma-mobile" ]; then
    DNF_REPO_ARGS+=(--repofrompath="nabu,${NABU_REPO_URL}")
fi

dnf install -y --installroot="$ROOTFS" --forcearch=aarch64 \
    --use-host-config \
    --releasever="$RELEASEVER" \
    "${DNF_REPO_ARGS[@]}" \
    --nogpgcheck \
    --allowerasing \
    --exclude=kernel-core \
    --exclude=dracut-config-rescue \
    "${DESKTOP_PACKAGES[@]}"

chroot "$ROOTFS" rpm -q "${DESKTOP_PACKAGES[@]}" >/dev/null || {
    echo "ERROR: desktop package set for $DESKTOP is incomplete" >&2; exit 1;
}
chroot "$ROOTFS" rpm -q "$KERNEL_NEVRA" >/dev/null || {
    echo "ERROR: pinned kernel $KERNEL_NEVRA is missing after desktop install" >&2; exit 1;
}
if chroot "$ROOTFS" rpm -q kernel-core >/dev/null 2>&1; then
    echo "ERROR: official kernel-core was installed by the desktop package set" >&2; exit 1;
fi
if chroot "$ROOTFS" rpm -q nabu-gstreamer-plugin-libcamera-compat >/dev/null 2>&1; then
    echo "ERROR: legacy gstreamer1-plugin-libcamera compatibility package is installed" >&2; exit 1;
fi

echo "-- Validating kernel after desktop package installation"
bash /work/.github/scripts/validate-rootfs.sh kernel "$ROOTFS" "$KERNEL_RELEASE" "$KERNEL_TRACK"

if [ "$DESKTOP" = "kde" ] || [ "$DESKTOP" = "plasma-mobile" ]; then
    chroot "$ROOTFS" rpm -q plasma-keyboard plasma-keyboard-full-layout >/dev/null 2>&1 || {
        echo "ERROR: KDE-based full-size keyboard packages are not installed" >&2; exit 1;
    }
    for f in \
        /usr/local/bin/plasma-keyboard-nabu \
        /usr/local/share/applications/org.kde.plasma.keyboard.nabu.desktop \
        /usr/local/share/plasma/keyboard/layouts/en_US/main.qml \
        /usr/local/share/plasma/keyboard/layouts/th_TH/main.qml \
        /usr/local/share/plasma/keyboard/layouts/hi_IN/main.qml \
        /usr/local/share/plasma/keyboard/layouts/hi_IN_inscript/main.qml; do
        [ -f "$ROOTFS$f" ] || {
            echo "ERROR: missing KDE-based full-size keyboard file: $f" >&2; exit 1;
        }
    done
fi
if [ "$DESKTOP" = "plasma-mobile" ]; then
    for pkg in plasma-mobile plasma-mobile-sounds plasma-setup plasma-settings \
               plasma-login-manager plasma-discover plasma-discover-flatpak \
               flatpak flatpak-kcm angelfish qmlkonsole plasma-camera kclock koko; do
        chroot "$ROOTFS" rpm -q "$pkg" >/dev/null 2>&1 || {
            echo "ERROR: required Plasma Mobile package $pkg is not installed" >&2; exit 1;
        }
    done
    [ -f "$ROOTFS/usr/share/wayland-sessions/plasma-mobile.desktop" ] || {
        echo "ERROR: Plasma Mobile Wayland session file is missing" >&2; exit 1;
    }
fi

if [ "$DESKTOP" = "gnome" ]; then
    install -Dm644 /work/root-setup-files/monitors.xml "$ROOTFS/etc/skel/.config/monitors.xml"
    if awk -F: '$1=="gdm"{found=1} END{exit !found}' "$ROOTFS/etc/passwd"; then
        GDM_UID=$(awk -F: '$1=="gdm"{print $3}' "$ROOTFS/etc/passwd")
        GDM_GID=$(awk -F: '$1=="gdm"{print $4}' "$ROOTFS/etc/passwd")
        install -d -m 700 -o "$GDM_UID" -g "$GDM_GID" "$ROOTFS/var/lib/gdm/.config"
        install -m 644 -o "$GDM_UID" -g "$GDM_GID" /work/root-setup-files/monitors.xml "$ROOTFS/var/lib/gdm/.config/monitors.xml"
    fi
    install -Dm644 /work/root-setup-files/monitors.xml "$ROOTFS/home/user/.config/monitors.xml"
    chroot "$ROOTFS" chown user:user /home/user/.config/monitors.xml
elif [ "$DESKTOP" = "kde" ] || [ "$DESKTOP" = "plasma-mobile" ]; then
    install -Dm644 /work/root-setup-files/kwinoutputconfig.json "$ROOTFS/etc/skel/.config/kwinoutputconfig.json"
    install -Dm644 /work/root-setup-files/kwinrc "$ROOTFS/etc/skel/.config/kwinrc"
    install -Dm644 /work/root-setup-files/plasmakeyboardrc "$ROOTFS/etc/skel/.config/plasmakeyboardrc"
    if awk -F: '$1=="plasmalogin"{found=1} END{exit !found}' "$ROOTFS/etc/passwd"; then
        PLASMALOGIN_UID=$(awk -F: '$1=="plasmalogin"{print $3}' "$ROOTFS/etc/passwd")
        PLASMALOGIN_GID=$(awk -F: '$1=="plasmalogin"{print $4}' "$ROOTFS/etc/passwd")
        install -d -m 750 -o "$PLASMALOGIN_UID" -g "$PLASMALOGIN_GID" \
            "$ROOTFS/var/lib/plasmalogin" "$ROOTFS/var/lib/plasmalogin/.config"
        install -m 644 -o "$PLASMALOGIN_UID" -g "$PLASMALOGIN_GID" \
            /work/root-setup-files/kwinoutputconfig.json \
            "$ROOTFS/var/lib/plasmalogin/.config/kwinoutputconfig.json"
    else
        install -Dm644 /work/root-setup-files/kwinoutputconfig.json \
            "$ROOTFS/var/lib/plasmalogin/.config/kwinoutputconfig.json"
    fi
    for f in \
        "$ROOTFS/etc/skel/.config/kwinoutputconfig.json" \
        "$ROOTFS/var/lib/plasmalogin/.config/kwinoutputconfig.json"; do
        [ -f "$f" ] || { echo "ERROR: KDE display config was not seeded: $f" >&2; exit 1; }
        files_equal "$f" /work/root-setup-files/kwinoutputconfig.json || {
            echo "ERROR: KDE display config differs from source: $f" >&2; exit 1;
        }
    done
    for f in kwinrc plasmakeyboardrc; do
        [ -f "$ROOTFS/etc/skel/.config/$f" ] || {
            echo "ERROR: KDE keyboard config was not seeded: $f" >&2; exit 1;
        }
        files_equal "$ROOTFS/etc/skel/.config/$f" "/work/root-setup-files/$f" || {
            echo "ERROR: KDE keyboard config differs from source: $f" >&2; exit 1;
        }
    done
    for f in \
        "$ROOTFS/usr/lib/systemd/system/plasmalogin.service" \
        "$ROOTFS/usr/lib/systemd/user/plasma-login-kwin_wayland.service" \
        "$ROOTFS/usr/share/applications/org.kde.plasma.keyboard.desktop" \
        "$ROOTFS/usr/share/kde-settings/kde-profile/default/xdg/kwinrc"; do
        [ -f "$f" ] || { echo "ERROR: missing KDE greeter or virtual-keyboard file: $f" >&2; exit 1; }
    done
    grep -qx 'VirtualKeyboardEnabled=true' \
        "$ROOTFS/usr/share/kde-settings/kde-profile/default/xdg/kwinrc" || {
        echo "ERROR: Fedora KDE profile does not enable the virtual keyboard" >&2; exit 1;
    }
    grep -qxF 'InputMethod[$e]=/usr/share/applications/org.kde.plasma.keyboard.desktop' \
        "$ROOTFS/usr/share/kde-settings/kde-profile/default/xdg/kwinrc" || {
        echo "ERROR: Fedora KDE profile does not configure plasma-keyboard" >&2; exit 1;
    }
    if [ "$DESKTOP" = "plasma-mobile" ]; then
        install -d "$ROOTFS/etc/plasmalogin.conf.d"
        printf '[Greeter]\nPreselectedSession=plasma-mobile.desktop\n' \
            > "$ROOTFS/etc/plasmalogin.conf.d/10-nabu-mobile.conf"
        grep -qx 'PreselectedSession=plasma-mobile.desktop' \
            "$ROOTFS/etc/plasmalogin.conf.d/10-nabu-mobile.conf" || {
            echo "ERROR: Plasma Mobile session was not preselected" >&2; exit 1;
        }
    fi

    install -Dm644 /work/root-setup-files/kwinoutputconfig.json "$ROOTFS/home/user/.config/kwinoutputconfig.json"
    install -Dm644 /work/root-setup-files/kwinrc "$ROOTFS/home/user/.config/kwinrc"
    install -Dm644 /work/root-setup-files/plasmakeyboardrc "$ROOTFS/home/user/.config/plasmakeyboardrc"
    chroot "$ROOTFS" chown -R user:user /home/user/.config
    rm -rf "$ROOTFS/home/user/.local/share/plasma/keyboard"
fi

if [ "$DESKTOP" = "gnome" ] && [ -f "$ROOTFS/etc/skel/.config/monitors.xml" ]; then
    [ -f "$ROOTFS/home/user/.config/monitors.xml" ] || {
        echo "ERROR: user monitors.xml was not seeded" >&2; exit 1;
    }
fi
if [ "$DESKTOP" = "kde" ] || [ "$DESKTOP" = "plasma-mobile" ]; then
    [ -f "$ROOTFS/home/user/.config/kwinoutputconfig.json" ] || {
        echo "ERROR: user kwinoutputconfig.json was not seeded" >&2; exit 1;
    }
    files_equal "$ROOTFS/home/user/.config/kwinoutputconfig.json" \
        /work/root-setup-files/kwinoutputconfig.json || {
        echo "ERROR: user kwinoutputconfig.json differs from source" >&2; exit 1;
    }
    for f in kwinrc plasmakeyboardrc; do
        files_equal "$ROOTFS/home/user/.config/$f" "/work/root-setup-files/$f" || {
            echo "ERROR: user $f differs from source" >&2; exit 1;
        }
    done
    [ ! -e "$ROOTFS/home/user/.local/share/plasma/keyboard" ] || {
        echo "ERROR: per-user Plasma Keyboard layout override must not exist" >&2; exit 1;
    }
fi

if [ "$DESKTOP" = "kde" ] || [ "$DESKTOP" = "plasma-mobile" ]; then
    DM_UNIT=plasmalogin.service
    DM_TARGET=/usr/lib/systemd/system/plasmalogin.service
else
    DM_UNIT=gdm.service
    DM_TARGET=/usr/lib/systemd/system/gdm.service
fi
chroot "$ROOTFS" systemctl --root=/ enable "$DM_UNIT"

for unit in NetworkManager.service nabu-dsp-boot.service nabu-tablet-mode.service \
            "$DM_UNIT" \
            tqftpserv.service rmtfs.service \
            hexagonrpcd.service hexagonrpcd-suspend.service hexagonrpcd-resume.service; do
    state=$(chroot "$ROOTFS" systemctl --root=/ is-enabled "$unit" 2>/dev/null || true)
    [ "$state" = "enabled" ] || {
        echo "ERROR: $unit is not enabled (state: ${state:-unknown})" >&2; exit 1;
    }
done
dm_link="$ROOTFS/etc/systemd/system/display-manager.service"
[ -L "$dm_link" ] || {
    echo "ERROR: missing display-manager.service symlink: $dm_link" >&2; exit 1;
}
dm_resolved=$(chroot "$ROOTFS" readlink -f /etc/systemd/system/display-manager.service 2>/dev/null || true)
[ "$dm_resolved" = "$DM_TARGET" ] || {
    echo "ERROR: display-manager.service resolves to '${dm_resolved:-nothing}', expected $DM_TARGET" >&2; exit 1;
}
state=$(chroot "$ROOTFS" systemctl --root=/ is-enabled pd-mapper.service 2>/dev/null || true)
[ "$state" = "masked" ] || {
    echo "ERROR: pd-mapper.service is not masked (state: ${state:-unknown})" >&2; exit 1;
}
for unit in sshd.service sshd.socket; do
    state=$(chroot "$ROOTFS" systemctl --root=/ is-enabled "$unit" 2>/dev/null || true)
    [ "$state" != "enabled" ] || { echo "ERROR: $unit must be disabled" >&2; exit 1; }
done
camera_user_link="$ROOTFS/home/user/.config/systemd/user/default.target.wants/nabu-camera-manager.service"
[ -L "$camera_user_link" ] || {
    echo "ERROR: missing user-enabled nabu-camera-manager.service symlink: $camera_user_link" >&2; exit 1;
}
[ "$(readlink "$camera_user_link")" = "/usr/lib/systemd/user/nabu-camera-manager.service" ] || {
    echo "ERROR: nabu-camera-manager.service user symlink has unexpected target" >&2; exit 1;
}
camera_global_link="$ROOTFS/etc/systemd/user/default.target.wants/nabu-camera-manager.service"
if [ -e "$camera_global_link" ] || [ -L "$camera_global_link" ]; then
    echo "ERROR: nabu-camera-manager.service must not be globally enabled" >&2; exit 1;
fi
link="$ROOTFS/etc/systemd/user/graphical-session.target.wants/nabu-autobrightness.service"
[ -L "$link" ] || {
    echo "ERROR: missing globally enabled user unit symlink: $link" >&2; exit 1;
}
for grp in wheel audio video storage optical i2c input; do
    chroot "$ROOTFS" id -nG user | tr ' ' '\n' | grep -qx "$grp" || {
        echo "ERROR: user account is not in group $grp" >&2; exit 1;
    }
done

bash /work/.github/scripts/validate-rootfs.sh uki "$ROOTFS" "$KERNEL_RELEASE" "$RELEASEVER"

mkdir -p /work/efi
cp -a "$ROOTFS/boot/efi/EFI/"* /work/efi/
rm -rf "$ROOTFS/boot/efi/"*

chroot "$ROOTFS" dnf clean all || true
rm -rf "$ROOTFS/var/cache/dnf/"* "$ROOTFS/var/cache/libdnf5/"* "$ROOTFS/var/tmp/"* "$ROOTFS/tmp/"*
