# Changelog

All notable changes to **Fedora Linux for Xiaomi Pad 5 (nabu)** are documented here.

---

## [Build 2026-12-31] - Kernel 7.4.0-1 & WCN3990 Wi-Fi PMF Fix

### ⚙️ Kernel & Firmware
- **Kernel 7.4.0-1 (`stable` track):**
  - **Display (`nt36523`):** Added 20 ms `vddio` settle delay before reset and HyperOS pre-sleep-out init writes for CSOT/Tianma Nabu panels.
  - **NVMEM (`qcom-spmi-sdam`):** Exposed full SDAM register range (`0x40..0xBF` / `0xE5..0xE6`) to fix `-ERANGE` (`-34`) errors in `rtc-pm8xxx` and `qcom-fg`.
  - **Input (`xiaomi_keyboard`):** Selected active pinctrl state on power-on so lid reopen before display unblank does not leave GPIO4 in suspend state.
  - **Charging (`qcom_smb5`):** Raised PMIC `FAST_CHARGE_CURRENT_CFG` to `3.0 A` and reduced APSD fallback window to `5 s` (`2500 ms × 2`).
  - **FastRPC:** Unwind mmap errors in reverse order (`INIT_MUNMAP` before HLOS SCM reassign).
- **Wi-Fi (`nabu-wifi-mfp`):** Added temporary `WCN3990` `firmware-5.bin` `mfp` bit override in `nabu-pkgs` for full 5 GHz throughput on WPA3 / PMF networks.
