#!/usr/bin/env bash
set -euo pipefail

# Base Fedora rootfs shared by all desktop builds.
# Runs as root inside the Fedora build container with /work bind-mounted.
ROOTFS=/work/rootfs
RELEASEVER="${RELEASEVER:?RELEASEVER is required}"
KERNEL_TRACK="${KERNEL_TRACK:?KERNEL_TRACK is required}"
KERNEL_CHANNEL="${KERNEL_CHANNEL:?KERNEL_CHANNEL is required}"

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

cleanup() {
    umount -lf "$ROOTFS/dev/pts" "$ROOTFS/dev" "$ROOTFS/sys" "$ROOTFS/proc" 2>/dev/null || true
}
trap cleanup EXIT

mkdir -p "$ROOTFS"/{proc,sys,dev,dev/pts,etc}
mount --bind /proc "$ROOTFS/proc"
mount --bind /sys "$ROOTFS/sys"
mount --bind /dev "$ROOTFS/dev"
mount --bind /dev/pts "$ROOTFS/dev/pts"

printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > "$ROOTFS/etc/resolv.conf"

dnf install -y --installroot="$ROOTFS" --forcearch=aarch64 \
    --use-host-config \
    --releasever="$RELEASEVER" \
    --setopt=install_weak_deps=False \
    --nogpgcheck \
    fedora-repos bash dnf5 shadow-utils

BASE_PACKAGES=(
    adwaita-icon-theme adwaita-cursor-theme hicolor-icon-theme
    google-noto-sans-fonts google-noto-color-emoji-fonts
    dejavu-sans-fonts
    fedora-flathub-remote fedora-appstream-metadata
    flatpak firefox
    sudo e2fsprogs dosfstools ntfs-3g parted psmisc zram-generator-defaults
    bash-completion nano less curl tar gzip xz bzip2 unzip zip 7zip htop
    NetworkManager NetworkManager-wifi NetworkManager-bluetooth atheros-firmware
    iw upower tuned-ppd chrony glibc-langpack-en tzdata
    vulkan-loader gstreamer1-plugins-base gstreamer1-plugins-good
    gstreamer1-plugins-bad-free gstreamer1-plugins-ugly-free
)

# Pin the exact nabu kernel from the local RPM repository. Fedora updates can
# have a newer official kernel that would otherwise win dnf version selection
# over the nabu kernel package.
KERNEL_RPM=$(find /work/nabu-rpm-repo -maxdepth 1 -name "kernel-[0-9]*.aarch64.rpm" -print | sort -V | tail -n1)
[ -n "$KERNEL_RPM" ] || { echo "ERROR: no nabu kernel RPM found in /work/nabu-rpm-repo" >&2; exit 1; }
KERNEL_BASE=$(basename "$KERNEL_RPM" .aarch64.rpm)
KERNEL_SUFFIX=${KERNEL_BASE#kernel-}
KERNEL_VERSION=${KERNEL_SUFFIX%-*}
KERNEL_RELEASE=${KERNEL_VERSION//_/-}
KERNEL_NEVRA=${KERNEL_BASE}.aarch64
KERNEL_HEADERS_NEVRA=kernel-headers-${KERNEL_SUFFIX}.aarch64
KERNEL_DEVEL_NEVRA=kernel-devel-${KERNEL_SUFFIX}.aarch64
case "$KERNEL_TRACK" in
    7.3)
        [[ "$KERNEL_VERSION" == 7.3.*_krjy ]] || {
            echo "ERROR: kernel track 7.3 does not match $KERNEL_RPM" >&2
            exit 1
        }
        ;;
    7.4)
        [[ "$KERNEL_VERSION" == 7.4.*_krjy ]] || {
            echo "ERROR: kernel track 7.4 does not match $KERNEL_RPM" >&2
            exit 1
        }
        ;;
    *)
        echo "ERROR: unknown KERNEL_TRACK '$KERNEL_TRACK'" >&2
        exit 1
        ;;
esac
for f in "kernel-${KERNEL_SUFFIX}.aarch64.rpm" \
         "kernel-headers-${KERNEL_SUFFIX}.aarch64.rpm" \
         "kernel-devel-${KERNEL_SUFFIX}.aarch64.rpm"; do
    [ -f "/work/nabu-rpm-repo/$f" ] || { echo "ERROR: missing kernel RPM: $f" >&2; exit 1; }
done
echo "Pinned kernel packages ($KERNEL_TRACK track, release $KERNEL_RELEASE): $KERNEL_NEVRA $KERNEL_HEADERS_NEVRA $KERNEL_DEVEL_NEVRA"

dnf install -y --installroot="$ROOTFS" --forcearch=aarch64 \
    --use-host-config \
    --releasever="$RELEASEVER" \
    --repofrompath="nabu,file:///work/nabu-rpm-repo" \
    --nogpgcheck \
    --setopt=install_weak_deps=False \
    --allowerasing \
    --exclude=dracut-config-rescue \
    @core "${BASE_PACKAGES[@]}" \
    systemd-ukify systemd-boot-unsigned dracut binutils \
    dbus-daemon dbus-tools systemd-pam \
    NetworkManager-wifi pipewire pipewire-pulseaudio pipewire-alsa wireplumber alsa-utils \
    pipewire-jack-audio-connection-kit pipewire-utils alsa-ucm rtkit \
    mesa-dri-drivers mesa-vulkan-drivers bluez qrtr i2c-tools usbutils pciutils \
    "$KERNEL_NEVRA" "$KERNEL_HEADERS_NEVRA" "$KERNEL_DEVEL_NEVRA" \
    xiaomi-nabu-firmware xiaomi-nabu-alsa \
    libssc iio-sensor-proxy hexagonrpcd \
    nabu-tablet-mode nabu-autobrightness nabu-torch nabu-pmac \
    camera-studio camera-bridge v4l2loopback libcamera-gstreamer libcamera-ipa \
    pipewire-plugin-libcamera pipewire-gstreamer iris-vaapi \
    libcanberra-backend-pulse libcamera-tools

chroot "$ROOTFS" rpm -q "$KERNEL_NEVRA" >/dev/null || {
    echo "ERROR: pinned kernel $KERNEL_NEVRA was not installed" >&2; exit 1;
}
if chroot "$ROOTFS" rpm -q kernel-core >/dev/null 2>&1; then
    echo "ERROR: official kernel-core is installed alongside the pinned nabu kernel" >&2; exit 1;
fi
if chroot "$ROOTFS" rpm -q nabu-gstreamer-plugin-libcamera-compat >/dev/null 2>&1; then
    echo "ERROR: legacy gstreamer1-plugin-libcamera compatibility package is installed" >&2; exit 1;
fi
for pkg in atheros-firmware libssc iio-sensor-proxy hexagonrpcd xiaomi-nabu-firmware xiaomi-nabu-alsa \
           camera-studio camera-bridge v4l2loopback libcamera-gstreamer libcamera-ipa \
           pipewire-plugin-libcamera pipewire-gstreamer iris-vaapi \
           libcanberra-backend-pulse libcamera-tools \
           dbus-daemon dbus-tools systemd-pam flatpak firefox; do
    chroot "$ROOTFS" rpm -q "$pkg" >/dev/null 2>&1 || {
        echo "ERROR: required package $pkg is not installed" >&2; exit 1;
    }
done
[ -x "$ROOTFS/usr/bin/cam" ] || {
    echo "ERROR: libcamera-tools cam binary is missing" >&2; exit 1;
}
[ -x "$ROOTFS/usr/bin/dbus-daemon" ] || {
    echo "ERROR: dbus-daemon binary is missing" >&2; exit 1;
}
[ -f "$ROOTFS/usr/lib64/security/pam_systemd.so" ] || {
    echo "ERROR: systemd-pam pam_systemd.so module is missing" >&2; exit 1;
}
for dir in \
    "$ROOTFS/lib/firmware/ath10k/WCN3990/hw1.0" \
    "$ROOTFS/lib/firmware/qca" \
    "$ROOTFS/usr/share/qcom/sm8150/xiaomi/nabu/sensors" \
    "$ROOTFS/usr/share/qcom/sm8150/xiaomi/nabu/socinfo" \
    "$ROOTFS/lib/firmware/hexagonfs/sensors" \
    "$ROOTFS/lib/firmware/hexagonfs/socinfo"; do
    [ -d "$dir" ] || { echo "ERROR: missing firmware directory: $dir" >&2; exit 1; }
done

echo "-- Validating kernel release, config, modules, and v4l2loopback"
bash /work/.github/scripts/validate-rootfs.sh kernel "$ROOTFS" "$KERNEL_RELEASE" "$KERNEL_TRACK"

# Install common root-setup-files. Desktop-specific configs are applied by
# each desktop job after the desktop packages are installed.
install -Dm644 /work/root-setup-files/nabu-dracut.conf "$ROOTFS/etc/dracut.conf.d/nabu.conf"
install -Dm755 /work/root-setup-files/nabu-uki-regenerate "$ROOTFS/usr/libexec/nabu/nabu-uki-regenerate"
install -Dm755 /work/root-setup-files/90-nabu-uki.install "$ROOTFS/usr/lib/kernel/install.d/90-nabu-uki.install"
install -Dm644 /work/root-setup-files/99-nabu-partlabel.rules "$ROOTFS/etc/udev/rules.d/99-nabu-partlabel.rules"
install -Dm644 /work/root-setup-files/60-dma-heap.rules "$ROOTFS/etc/udev/rules.d/60-dma-heap.rules"
install -Dm644 /work/root-setup-files/60-media.rules "$ROOTFS/etc/udev/rules.d/60-media.rules"
install -Dm644 /work/root-setup-files/61-dev-root.rules "$ROOTFS/etc/udev/rules.d/61-dev-root.rules"
install -Dm644 /work/root-setup-files/61-nabu-accel-matrix.rules "$ROOTFS/etc/udev/rules.d/61-nabu-accel-matrix.rules"
install -Dm644 /work/root-setup-files/qcom-iris.conf "$ROOTFS/etc/modprobe.d/qcom-iris.conf"
install -Dm644 /work/root-setup-files/nabu-dsp-boot.service "$ROOTFS/etc/systemd/system/nabu-dsp-boot.service"
install -Dm644 /work/root-setup-files/nabu-dsp.conf "$ROOTFS/etc/dracut.conf.d/nabu-dsp.conf"
install -Dm644 /work/root-setup-files/10-nabu-persist.conf "$ROOTFS/etc/systemd/system/hexagonrpcd.service.d/10-nabu-persist.conf"
install -Dm644 /work/root-setup-files/ov13b10.yaml "$ROOTFS/usr/share/libcamera/ipa/simple/ov13b10.yaml"
install -Dm644 /work/root-setup-files/ov8856.yaml "$ROOTFS/usr/share/libcamera/ipa/simple/ov8856.yaml"
install -Dm644 /work/root-setup-files/mpv.conf "$ROOTFS/etc/skel/.config/mpv/mpv.conf"
install -Dm644 /work/root-setup-files/vlcrc "$ROOTFS/etc/skel/.config/vlc/vlcrc"

install -d -m 755 "$ROOTFS/etc/yum.repos.d"
cat > "$ROOTFS/etc/yum.repos.d/nabu.repo" <<EOF
[nabu]
name=Xiaomi Pad 5 (nabu) Fedora ${KERNEL_CHANNEL} Repository
baseurl=${NABU_REPO_URL}
enabled=1
gpgcheck=0
EOF
chmod 644 "$ROOTFS/etc/yum.repos.d/nabu.repo"

[ ! -e "$ROOTFS/etc/systemd/system/hexagonrpcd.service.d/nabu-slpi.conf" ] || {
    echo "ERROR: /etc hexagonrpcd drop-in would shadow the packaged nabu-slpi.conf" >&2; exit 1;
}
for f in \
    "$ROOTFS/usr/share/libcamera/ipa/simple/ov13b10.yaml" \
    "$ROOTFS/usr/share/libcamera/ipa/simple/ov8856.yaml" \
    "$ROOTFS/etc/dracut.conf.d/nabu-dsp.conf" \
    "$ROOTFS/etc/systemd/system/hexagonrpcd.service.d/10-nabu-persist.conf"; do
    [ -f "$f" ] || { echo "ERROR: missing root setup file: $f" >&2; exit 1; }
done
NABU_REPO_FILE="$ROOTFS/etc/yum.repos.d/nabu.repo"
[ -f "$NABU_REPO_FILE" ] || { echo "ERROR: missing nabu repo file: $NABU_REPO_FILE" >&2; exit 1; }
grep -Fxq "name=Xiaomi Pad 5 (nabu) Fedora ${KERNEL_CHANNEL} Repository" "$NABU_REPO_FILE" || {
    echo "ERROR: nabu repo name does not match channel $KERNEL_CHANNEL" >&2; exit 1;
}
grep -Fxq "baseurl=${NABU_REPO_URL}" "$NABU_REPO_FILE" || {
    echo "ERROR: nabu repo baseurl does not match $NABU_REPO_URL" >&2; exit 1;
}
grep -Fxq 'enabled=1' "$NABU_REPO_FILE" || { echo "ERROR: nabu repo is not enabled" >&2; exit 1; }
grep -Fxq 'gpgcheck=0' "$NABU_REPO_FILE" || { echo "ERROR: nabu repo gpgcheck is not 0" >&2; exit 1; }

rtkit_override="$ROOTFS/etc/systemd/system/rtkit-daemon.service.d/override.conf"
[ -f "$rtkit_override" ] || { echo "ERROR: missing packaged rtkit override: $rtkit_override" >&2; exit 1; }
for required in \
    AmbientCapabilities=CAP_SYS_NICE \
    LimitRTPRIO=infinity \
    LimitRTTIME=infinity; do
    grep -Fxq "$required" "$rtkit_override" || {
        echo "ERROR: packaged rtkit override missing required setting: $required" >&2; exit 1;
    }
done

if [ -f "$ROOTFS/etc/selinux/config" ]; then
    sed -i "s/^SELINUX=.*/SELINUX=permissive/" "$ROOTFS/etc/selinux/config"
fi

printf 'PARTLABEL=linux    /         ext4  defaults,noatime,x-systemd.growfs  0 1\nPARTLABEL=esp      /boot/efi vfat  defaults,umask=0077 0 2\nPARTLABEL=persist  /mnt/vendor/persist ext4 ro,noatime,nofail 0 2\n' > "$ROOTFS/etc/fstab"
mkdir -p "$ROOTFS/mnt/vendor/persist"

mkdir -p "$ROOTFS/boot/efi"
cp -a /work/efi-template/* "$ROOTFS/boot/efi/"
chroot "$ROOTFS" /usr/libexec/nabu/nabu-uki-regenerate
bash /work/.github/scripts/validate-rootfs.sh uki "$ROOTFS" "$KERNEL_RELEASE" "$RELEASEVER"

for grp in audio video storage optical i2c input; do
    grep -q "^${grp}:" "$ROOTFS/etc/group" || chroot "$ROOTFS" groupadd --system "$grp"
done
if chroot "$ROOTFS" id user >/dev/null 2>&1; then
    chroot "$ROOTFS" usermod -aG wheel,audio,video,storage,optical,i2c,input -s /bin/bash user
else
    chroot "$ROOTFS" useradd -m -s /bin/bash -G wheel,audio,video,storage,optical,i2c,input user
fi
echo "user:123456" | chroot "$ROOTFS" chpasswd
for f in "$ROOTFS/home/user/.config/mpv/mpv.conf" \
         "$ROOTFS/home/user/.config/vlc/vlcrc"; do
    [ -f "$f" ] || { echo "ERROR: user skeleton file was not seeded: $f" >&2; exit 1; }
done

chroot "$ROOTFS" systemctl --root=/ enable NetworkManager.service bluetooth.service \
    chronyd.service nabu-dsp-boot.service nabu-tablet-mode.service \
    tqftpserv.service rmtfs.service \
    hexagonrpcd.service hexagonrpcd-suspend.service hexagonrpcd-resume.service
chroot "$ROOTFS" systemctl --root=/ enable tuned-ppd.service || true
chroot "$ROOTFS" systemctl --root=/ mask pd-mapper.service
chroot "$ROOTFS" systemctl --root=/ --global enable nabu-autobrightness.service
chroot "$ROOTFS" install -d -o user -g user -m 755 \
    /home/user/.config/systemd/user/default.target.wants
chroot "$ROOTFS" ln -sfn /usr/lib/systemd/user/nabu-camera-manager.service \
    /home/user/.config/systemd/user/default.target.wants/nabu-camera-manager.service
chroot "$ROOTFS" chown -h user:user \
    /home/user/.config/systemd/user/default.target.wants/nabu-camera-manager.service
chroot "$ROOTFS" systemctl --root=/ disable sshd.service sshd.socket || true
for unit in NetworkManager.service nabu-dsp-boot.service nabu-tablet-mode.service \
            tqftpserv.service rmtfs.service \
            hexagonrpcd.service hexagonrpcd-suspend.service hexagonrpcd-resume.service; do
    state=$(chroot "$ROOTFS" systemctl --root=/ is-enabled "$unit" 2>/dev/null || true)
    [ "$state" = "enabled" ] || {
        echo "ERROR: $unit is not enabled (state: ${state:-unknown})" >&2; exit 1;
    }
done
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

chroot "$ROOTFS" dnf clean all || true
rm -rf "$ROOTFS/var/cache/dnf/"* "$ROOTFS/var/cache/libdnf5/"* "$ROOTFS/var/tmp/"* "$ROOTFS/tmp/"*

printf 'kernel_release=%s\nkernel_nevra=%s\n' "$KERNEL_RELEASE" "$KERNEL_NEVRA" > /work/kernel-info.out
