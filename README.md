# Termux Debian TUI Control Center (V8)

A lightweight, responsive terminal user interface (TUI) built with Python's `curses` library to monitor and manage a PRoot Debian + XFCE + Termux:X11 desktop environment on Android.

## ✨ Features

- **Real-Time Service Monitoring**: Tracks online/offline status for Debian, XFCE session, Termux:X11 (`X0` socket), and PulseAudio.
- **System Resource Dashboard**: Displays live CPU load percentage, RAM usage, Swap usage, storage capacity, and active desktop process counts.
- **Responsive Dual/Single-Column Layout**: Automatically switches between a dual-column dashboard (`>= 72` columns) and a compact single-column view for smaller mobile terminal screens, with full East Asian wide-character alignment.
- **One-Key Desktop Management**:
  - `[1]` Launch XFCE desktop session in the background
  - `[2]` Enter an interactive Debian `bash` shell
  - `[3]` View detailed system & kernel diagnostics
  - `[4]` Gracefully stop XFCE desktop processes
  - `[5]` Inspect recent XFCE startup logs
  - `[R]` Force refresh / `[Q]` Quit

## 📋 Prerequisites

- **Termux** on Android (ARM64 / `aarch64`)
- `python` installed in Termux (`pkg install python`)
- `proot-distro` with a `debian` rootfs installed (`proot-distro install debian`)
- A desktop startup script located at `~/start-linux.sh` (executable)

## 🚀 Installation & Usage

1. Run the installer script in Termux:
   ```bash
   chmod +x install-debian-tui-v8.sh
   ./install-debian-tui-v8.sh
   ```

2. Launch the TUI control center from anywhere in Termux:
   ```bash
   debian
   ```

## 📄 License

MIT License
