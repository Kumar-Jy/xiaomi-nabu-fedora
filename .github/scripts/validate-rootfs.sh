#!/usr/bin/env bash
set -euo pipefail

# Validate a built nabu Fedora rootfs inside the rootfs build container.
# Modes:
#   validate-rootfs.sh kernel <rootfs> <kernel-release> <kernel-track>
#   validate-rootfs.sh uki    <rootfs> <kernel-release> <releasever>

MODE="${1:?mode required: kernel or uki}"
ROOTFS="${2:?rootfs path required}"
KERNEL_RELEASE="${3:?kernel release required}"
FOURTH_ARG="${4:-}"

fail() {
    echo "ERROR: $*" >&2
    exit 1
}

kernel_config_line() {
    grep -qx "$1" "$KERNEL_CONFIG"
}

check_kernel_mod() {
    local mod="$1" cfg="$2" kind="$3"
    if [ "$kind" = "builtin" ]; then
        kernel_config_line "${cfg}=y" || fail "required built-in driver $mod is missing (${cfg}=y)"
        echo "  $mod: built-in (${cfg}=y)"
        return 0
    fi
    kernel_config_line "${cfg}=m" || fail "kernel $KERNEL_RELEASE is not configured for module $mod (${cfg}=m)"
    chroot "$ROOTFS" modinfo -k "$KERNEL_RELEASE" "$mod" >/dev/null 2>&1 \
        || fail "required kernel module missing for $KERNEL_RELEASE: $mod"
    chroot "$ROOTFS" modinfo -k "$KERNEL_RELEASE" -F vermagic "$mod" \
        | grep -q "^${KERNEL_RELEASE} " \
        || fail "module $mod vermagic does not match $KERNEL_RELEASE"
    echo "  $mod: module present"
}

validate_kernel() {
    local track="$FOURTH_ARG"
    [ -n "$track" ] || fail "kernel track argument is required"
    local modules_dir="$ROOTFS/usr/lib/modules"
    mapfile -t installed_kernels < <(
        find "$modules_dir" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort -V
    )
    if [ "${#installed_kernels[@]}" -ne 1 ] || [ "${installed_kernels[0]}" != "$KERNEL_RELEASE" ]; then
        fail "expected only kernel $KERNEL_RELEASE in rootfs /lib/modules, found: ${installed_kernels[*]:-none}"
    fi

    KERNEL_CONFIG="$modules_dir/$KERNEL_RELEASE/config"
    [ -f "$KERNEL_CONFIG" ] || KERNEL_CONFIG="$ROOTFS/boot/config-$KERNEL_RELEASE"
    [ -f "$KERNEL_CONFIG" ] || fail "installed kernel config not found for $KERNEL_RELEASE"

    local cfg
    for cfg in \
        CONFIG_MODULES=y \
        CONFIG_VIDEO_QCOM_IRIS=m \
        CONFIG_VIDEO_QCOM_CAMSS=m \
        CONFIG_VIDEO_OV13B10=m \
        CONFIG_VIDEO_OV8856=m \
        CONFIG_VIDEO_CN3927=m \
        CONFIG_TOUCHSCREEN_NT36523_SPI=m \
        CONFIG_DRM_PANEL_NOVATEK_NT36523=y \
        CONFIG_SND_SOC_CS35L41_I2C=m \
        CONFIG_SND_SOC_WCD934X=m \
        CONFIG_DRM_MSM=y \
        CONFIG_QCOM_BMS=y; do
        kernel_config_line "$cfg" || fail "kernel $KERNEL_RELEASE config missing required option: $cfg"
    done

    if [ "$track" = "7.4" ]; then
        for cfg in \
            CONFIG_RUST=y \
            CONFIG_ANDROID_BINDER_IPC_RUST=y \
            'CONFIG_ANDROID_BINDER_DEVICES="binder,hwbinder,vndbinder"'; do
            kernel_config_line "$cfg" || fail "7.4 kernel $KERNEL_RELEASE config missing required option: $cfg"
        done
    fi

    check_kernel_mod qcom_iris CONFIG_VIDEO_QCOM_IRIS module
    check_kernel_mod qcom_camss CONFIG_VIDEO_QCOM_CAMSS module
    check_kernel_mod ov13b10 CONFIG_VIDEO_OV13B10 module
    check_kernel_mod ov8856 CONFIG_VIDEO_OV8856 module
    check_kernel_mod cn3927 CONFIG_VIDEO_CN3927 module
    check_kernel_mod nt36523_ts CONFIG_TOUCHSCREEN_NT36523_SPI module
    check_kernel_mod panel_novatek_nt36523 CONFIG_DRM_PANEL_NOVATEK_NT36523 builtin
    check_kernel_mod snd_soc_cs35l41_i2c CONFIG_SND_SOC_CS35L41_I2C module
    check_kernel_mod snd_soc_wcd934x CONFIG_SND_SOC_WCD934X module
    check_kernel_mod msm CONFIG_DRM_MSM builtin

    chroot "$ROOTFS" rpm -qR v4l2loopback | grep -qx "kernel-$KERNEL_RELEASE" \
        || fail "v4l2loopback does not require exact kernel-$KERNEL_RELEASE"
    chroot "$ROOTFS" rpm -qR camera-bridge | grep -qx v4l2loopback \
        || fail "camera-bridge does not require v4l2loopback"
    chroot "$ROOTFS" rpm -qR camera-studio | grep -qx libcamera-tools \
        || fail "camera-studio does not require libcamera-tools"
    chroot "$ROOTFS" rpm -q libcanberra-backend-pulse libcamera-tools >/dev/null \
        || fail "required audio/camera runtime packages are missing"
    [ -x "$ROOTFS/usr/bin/cam" ] || fail "libcamera-tools cam binary is missing"
    [ -f "$ROOTFS/usr/lib64/libcanberra-0.30/libcanberra-pulse.so" ] \
        || fail "libcanberra PulseAudio backend library is missing"
    chroot "$ROOTFS" rpm -q dbus-daemon dbus-tools systemd-pam >/dev/null \
        || fail "required session startup packages are missing"
    [ -x "$ROOTFS/usr/bin/dbus-daemon" ] || fail "dbus-daemon binary is missing"
    [ -f "$ROOTFS/usr/lib64/security/pam_systemd.so" ] \
        || fail "systemd-pam pam_systemd.so module is missing"

    local v4l2_module expected_v4l2
    expected_v4l2="/usr/lib/modules/$KERNEL_RELEASE/extra/v4l2loopback.ko"
    v4l2_module=$(chroot "$ROOTFS" modinfo -k "$KERNEL_RELEASE" -n v4l2loopback)
    case "$v4l2_module" in
        "$expected_v4l2"|"/lib/modules/$KERNEL_RELEASE/extra/v4l2loopback.ko") ;;
        *) fail "v4l2loopback module resolved to unexpected path: $v4l2_module" ;;
    esac
    [ -f "$ROOTFS$v4l2_module" ] || fail "missing v4l2loopback module file $v4l2_module"
    [ "$(readlink -f "$ROOTFS$v4l2_module")" = "$(readlink -f "$ROOTFS$expected_v4l2")" ] \
        || fail "v4l2loopback module does not resolve to $expected_v4l2"
    [ -f "$ROOTFS$expected_v4l2" ] || fail "missing v4l2loopback module file $expected_v4l2"
    chroot "$ROOTFS" modinfo -k "$KERNEL_RELEASE" -F vermagic v4l2loopback \
        | grep -q "^${KERNEL_RELEASE} " \
        || fail "v4l2loopback module vermagic does not match $KERNEL_RELEASE"
    echo "  v4l2loopback: $expected_v4l2 (vermagic $KERNEL_RELEASE)"
    echo "==> Kernel $KERNEL_RELEASE validation passed ($track track)"
}

section_text() {
    local section="$1"
    printf '%s\n' "$UKI_INSPECT" | awk -v sec="$section" '
        $0 == "." sec ":" { found = 1; next }
        found && /^\./ { exit }
        found && /^  text:[[:space:]]*$/ { intext = 1; next }
        intext && /^[^[:space:]]/ { exit }
        intext {
            sub(/^[[:space:]]+/, "")
            sub(/[[:space:]]+$/, "")
            print
        }
    '
}

validate_uki() {
    local releasever="$FOURTH_ARG"
    local uki_path="/boot/efi/EFI/fedora/fedora-linux-nabu.efi"
    [ -f "$ROOTFS$uki_path" ] || fail "UKI not found at $uki_path"

    local ukify_cmd=""
    if chroot "$ROOTFS" sh -c 'command -v ukify >/dev/null 2>&1'; then
        ukify_cmd="ukify"
    elif [ -x "$ROOTFS/usr/lib/systemd/systemd-ukify" ]; then
        ukify_cmd="/usr/lib/systemd/systemd-ukify"
    else
        fail "ukify is not installed in target rootfs"
    fi

    UKI_INSPECT=$(chroot "$ROOTFS" "$ukify_cmd" inspect "$uki_path")
    local section
    for section in sbat osrel cmdline dtb uname linux initrd; do
        printf '%s\n' "$UKI_INSPECT" | grep -q "^\.${section}:" \
            || fail "UKI is missing required .$section section"
    done

    local uname_value cmdline_text osrel_text
    uname_value=$(section_text uname)
    [ "$uname_value" = "$KERNEL_RELEASE" ] \
        || fail "UKI .uname is '$uname_value', expected '$KERNEL_RELEASE'"

    cmdline_text=$(section_text cmdline)
    printf '%s\n' "$cmdline_text" | grep -q 'root=PARTLABEL=linux' \
        || fail "UKI cmdline does not contain root=PARTLABEL=linux: $cmdline_text"

    osrel_text=$(section_text osrel)
    printf '%s\n' "$osrel_text" | grep -qx 'ID=fedora' \
        || fail "UKI .osrel is not Fedora"
    if [[ "$releasever" =~ ^[0-9]+$ ]]; then
        printf '%s\n' "$osrel_text" | grep -qx "VERSION_ID=$releasever" \
            || fail "UKI .osrel does not match Fedora releasever $releasever"
    fi

    echo "  UKI: $uki_path (uname $uname_value, sections sbat/osrel/cmdline/dtb/linux/initrd)"
    echo "==> UKI validation passed"
}

case "$MODE" in
    kernel) validate_kernel ;;
    uki) validate_uki ;;
    *) fail "unknown mode '$MODE' (expected kernel or uki)" ;;
esac
