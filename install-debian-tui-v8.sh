#!/data/data/com.termux/files/usr/bin/bash

BIN="$PREFIX/bin/debian"
PY="$HOME/.debian-control-v8.py"

cat > "$PY" <<'PYTHON'
#!/data/data/com.termux/files/usr/bin/python
# -*- coding: utf-8 -*-

import curses
import os
import re
import signal
import subprocess
import time
import unicodedata

START = os.path.expanduser("~/start-linux.sh")
LOG = os.path.expanduser("~/debian-xfce.log")

REFRESH_INTERVAL = 1.0
ENV_INTERVAL = 5.0

COLS = 80
ROWS = 24
LAST_SIZE = (0, 0)
LAST_DATA = {}
LAST_ENV = {}
LAST_ENV_TIME = 0

OLD_TERM = None


# ============================================================
# 基础工具
# ============================================================

def run(command, timeout=2):
    try:
        p = subprocess.run(
            command,
            shell=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=timeout
        )
        return p.stdout.strip()
    except Exception:
        return ""


def debian(command, timeout=3):
    try:
        p = subprocess.run(
            ["proot-distro", "login", "debian", "--", "sh", "-c", command],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=timeout
        )
        return p.stdout.strip()
    except Exception:
        return ""


def width(text):
    """计算终端真实显示宽度。"""
    n = 0

    for ch in str(text):
        if unicodedata.combining(ch):
            continue

        if unicodedata.east_asian_width(ch) in ("W", "F"):
            n += 2
        else:
            n += 1

    return n


def cut(text, max_width):
    """按照终端显示宽度截断。"""
    out = ""
    used = 0

    for ch in str(text):
        w = 0 if unicodedata.combining(ch) else (
            2 if unicodedata.east_asian_width(ch) in ("W", "F") else 1
        )

        if used + w > max_width:
            break

        out += ch
        used += w

    return out


def pad(text, target):
    text = cut(str(text), target)
    return text + " " * max(0, target - width(text))


def center(text, target):
    text = cut(str(text), target)
    gap = target - width(text)

    left = gap // 2
    right = gap - left

    return " " * left + text + " " * right


# ============================================================
# 系统状态
# ============================================================

def xfce_online():
    return bool(run("pgrep -f 'xfce4-session'"))


def x11_online():
    tmp = os.environ.get("TMPDIR", "")
    return os.path.exists(os.path.join(tmp, ".X11-unix", "X0"))


def pulse_online():
    return bool(run("pgrep -f 'pulseaudio'"))


def cpu_usage():
    # 使用 load average / CPU 核心数，避免每秒额外 sleep
    try:
        load = float(open("/proc/loadavg").read().split()[0])
        cores = os.cpu_count() or 1
        return f"{min(load / cores * 100, 999):.0f}%"
    except Exception:
        return "未知"


def memory():
    total = 0
    available = 0

    try:
        with open("/proc/meminfo") as f:
            for line in f:
                if line.startswith("MemTotal:"):
                    total = int(line.split()[1])
                elif line.startswith("MemAvailable:"):
                    available = int(line.split()[1])

        used = total - available

        return f"{used / 1024 / 1024:.1f} / {total / 1024 / 1024:.1f} GB"
    except Exception:
        return "未知"


def swap():
    total = 0
    free = 0

    try:
        with open("/proc/meminfo") as f:
            for line in f:
                if line.startswith("SwapTotal:"):
                    total = int(line.split()[1])
                elif line.startswith("SwapFree:"):
                    free = int(line.split()[1])

        return f"{(total-free)/1024/1024:.1f} / {total/1024/1024:.1f} GB"
    except Exception:
        return "未知"


def storage():
    try:
        s = os.statvfs(os.path.expanduser("~"))

        total = s.f_blocks * s.f_frsize
        free = s.f_bavail * s.f_frsize
        used = total - free

        return f"{used/1024**3:.0f} / {total/1024**3:.0f} GB"
    except Exception:
        return "未知"


def uptime():
    try:
        seconds = int(float(open("/proc/uptime").read().split()[0]))

        days, seconds = divmod(seconds, 86400)
        hours, seconds = divmod(seconds, 3600)
        minutes, seconds = divmod(seconds, 60)

        if days:
            return f"{days}天 {hours:02d}:{minutes:02d}:{seconds:02d}"

        return f"{hours:02d}:{minutes:02d}:{seconds:02d}"
    except Exception:
        return "未知"


def process_count():
    value = run(
        "ps -ef | grep -E "
        "'proot|xfce|xfwm|xfdesktop|xfce4-panel' "
        "| grep -v grep | wc -l"
    )

    return value or "0"


def xfce_pid():
    return run("pgrep -f 'xfce4-session' | head -1") or "-"


# ============================================================
# Debian 环境
# ============================================================

def environment():
    global LAST_ENV
    global LAST_ENV_TIME

    now = time.monotonic()

    if LAST_ENV and now - LAST_ENV_TIME < ENV_INTERVAL:
        return LAST_ENV

    raw = debian(
        r'''
printf 'USER=%s\n' "${USER:-root}"
printf 'HOME=%s\n' "${HOME:-/root}"
printf 'SHELL=%s\n' "${SHELL:-/bin/bash}"
printf 'TERM=%s\n' "${TERM:-unknown}"
printf 'LANG=%s\n' "${LANG:-C.UTF-8}"
printf 'DISPLAY=%s\n' "${DISPLAY:-:0}"
printf 'HOSTNAME=%s\n' "$(hostname)"
printf 'ARCH=%s\n' "$(uname -m)"
printf 'KERNEL=%s\n' "$(uname -r)"
'''
    )

    result = {}

    for line in raw.splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            result[key] = value

    if not result:
        result = {
            "USER": "root",
            "HOME": "/root",
            "SHELL": "/bin/bash",
            "TERM": os.environ.get("TERM", "unknown"),
            "LANG": "C.UTF-8",
            "DISPLAY": os.environ.get("DISPLAY", ":0"),
            "HOSTNAME": "localhost",
            "ARCH": "aarch64",
            "KERNEL": "PRoot"
        }

    LAST_ENV = result
    LAST_ENV_TIME = now

    return result


def os_name():
    value = debian(
        '. /etc/os-release 2>/dev/null; '
        'printf "%s" "${PRETTY_NAME:-Debian Linux}"'
    )

    return value or "Debian Linux"


def proot_version():
    text = run("proot --help 2>&1 | head -1")

    match = re.search(r'(\d+\.\d+(?:\.\d+)?)', text)

    if match:
        return match.group(1)

    return "未知"


# ============================================================
# 数据
# ============================================================

def collect():
    env = environment()

    return {
        "debian": xfce_online(),
        "xfce": xfce_online(),
        "x11": x11_online(),
        "pulse": pulse_online(),

        "cpu": cpu_usage(),
        "memory": memory(),
        "swap": swap(),
        "storage": storage(),
        "process": process_count(),

        "user": env.get("USER", "root"),
        "home": env.get("HOME", "/root"),
        "shell": env.get("SHELL", "/bin/bash"),
        "term": env.get("TERM", "unknown"),
        "lang": env.get("LANG", "C.UTF-8"),
        "display": env.get("DISPLAY", ":0"),
        "host": env.get("HOSTNAME", "localhost"),
        "arch": env.get("ARCH", "aarch64"),
        "kernel": env.get("KERNEL", "PRoot"),

        "os": os_name(),
        "proot": proot_version(),
        "uptime": uptime(),
        "pid": xfce_pid(),
    }


# ============================================================
# curses UI
# ============================================================

def colors():
    curses.start_color()
    curses.use_default_colors()

    curses.init_pair(1, curses.COLOR_CYAN, -1)
    curses.init_pair(2, curses.COLOR_GREEN, -1)
    curses.init_pair(3, curses.COLOR_RED, -1)
    curses.init_pair(4, curses.COLOR_YELLOW, -1)
    curses.init_pair(5, curses.COLOR_WHITE, -1)
    curses.init_pair(6, curses.COLOR_BLUE, -1)


def safe_add(win, y, x, text, attr=0):
    try:
        max_y, max_x = win.getmaxyx()

        if y < 0 or y >= max_y:
            return

        if x < 0 or x >= max_x:
            return

        available = max_x - x - 1

        if available <= 0:
            return

        text = cut(text, available)

        win.addstr(y, x, text, attr)

    except curses.error:
        pass


def box_line(win, y, x, w, char="─"):
    safe_add(
        win,
        y,
        x,
        char * max(0, w),
        curses.color_pair(1)
    )


def section(win, y, x, w, title):
    safe_add(
        win,
        y,
        x,
        "─" * w,
        curses.color_pair(6)
    )

    title = f" {title} "

    safe_add(
        win,
        y,
        x + 2,
        title,
        curses.color_pair(1) | curses.A_BOLD
    )


def status(win, y, x, label, online):
    if online:
        text = f"{label:<8} ● 在线"
        attr = curses.color_pair(2)
    else:
        text = f"{label:<8} ● 离线"
        attr = curses.color_pair(3)

    safe_add(win, y, x, text, attr)


def field(win, y, x, label, value, max_width):
    label_text = f"{label:<9}"

    remaining = max_width - 10

    value = cut(value, remaining)

    safe_add(
        win,
        y,
        x,
        label_text,
        curses.color_pair(5)
    )

    safe_add(
        win,
        y,
        x + 10,
        value,
        curses.color_pair(1)
    )


def draw_header(win, width):
    title = "Debian Linux 控制中心"

    safe_add(
        win,
        0,
        0,
        center(title, width),
        curses.color_pair(1) | curses.A_BOLD
    )

    subtitle = "ARM64  •  PRoot  •  XFCE"

    if width >= 45:
        safe_add(
            win,
            1,
            0,
            center(subtitle, width),
            curses.color_pair(6)
        )


def draw_single(win, data, width, height):
    y = 3

    section(win, y, 1, width - 2, "系统状态")
    y += 1

    status(win, y, 2, "Debian", data["debian"])
    y += 1

    status(win, y, 2, "XFCE", data["xfce"])
    y += 1

    status(win, y, 2, "X11", data["x11"])
    y += 1

    status(win, y, 2, "音频", data["pulse"])
    y += 2

    section(win, y, 1, width - 2, "资源状态")
    y += 1

    field(win, y, 2, "CPU", data["cpu"], width - 4)
    y += 1

    field(win, y, 2, "内存", data["memory"], width - 4)
    y += 1

    field(win, y, 2, "Swap", data["swap"], width - 4)
    y += 1

    field(win, y, 2, "存储", data["storage"], width - 4)
    y += 1

    field(win, y, 2, "进程", data["process"], width - 4)
    y += 2

    section(win, y, 1, width - 2, "系统环境")
    y += 1

    env_fields = [
        ("用户", data["user"]),
        ("主机", data["host"]),
        ("架构", data["arch"]),
        ("系统", data["os"]),
        ("Shell", data["shell"]),
        ("DISPLAY", data["display"]),
        ("LANG", data["lang"]),
        ("PRoot", data["proot"]),
    ]

    for label, value in env_fields:
        if y >= height - 5:
            break

        field(win, y, 2, label, value, width - 4)
        y += 1

    return y


def draw_dual(win, data, width, height):
    gap = 3

    left_width = (width - gap) // 2
    right_width = width - gap - left_width

    left_x = 1
    right_x = left_width + gap

    top = 3

    section(win, top, left_x, left_width - 2, "系统状态")
    section(win, top, right_x, right_width - 1, "系统环境")

    y = top + 1

    status(win, y, left_x + 1, "Debian", data["debian"])
    y += 1

    status(win, y, left_x + 1, "XFCE", data["xfce"])
    y += 1

    status(win, y, left_x + 1, "X11", data["x11"])
    y += 1

    status(win, y, left_x + 1, "音频", data["pulse"])
    y += 2

    section(
        win,
        y,
        left_x,
        left_width - 2,
        "资源状态"
    )

    y += 1

    field(win, y, left_x + 1, "CPU", data["cpu"], left_width - 4)
    y += 1

    field(win, y, left_x + 1, "内存", data["memory"], left_width - 4)
    y += 1

    field(win, y, left_x + 1, "Swap", data["swap"], left_width - 4)
    y += 1

    field(win, y, left_x + 1, "存储", data["storage"], left_width - 4)
    y += 1

    field(win, y, left_x + 1, "进程", data["process"], left_width - 4)

    # 右侧
    y2 = top + 1

    env_fields = [
        ("用户", data["user"]),
        ("主机", data["host"]),
        ("架构", data["arch"]),
        ("系统", data["os"]),
        ("Kernel", data["kernel"]),
        ("Shell", data["shell"]),
        ("TERM", data["term"]),
        ("DISPLAY", data["display"]),
        ("LANG", data["lang"]),
    ]

    for label, value in env_fields:
        field(
            win,
            y2,
            right_x + 1,
            label,
            value,
            right_width - 3
        )
        y2 += 1

    y2 += 1

    section(
        win,
        y2,
        right_x,
        right_width - 1,
        "运行信息"
    )

    y2 += 1

    field(
        win,
        y2,
        right_x + 1,
        "运行时间",
        data["uptime"],
        right_width - 3
    )

    y2 += 1

    field(
        win,
        y2,
        right_x + 1,
        "XFCE PID",
        data["pid"],
        right_width - 3
    )

    y2 += 1

    field(
        win,
        y2,
        right_x + 1,
        "PRoot",
        data["proot"],
        right_width - 3
    )


def draw_controls(win, width, height):
    control_y = height - 5

    if control_y < 6:
        return

    section(
        win,
        control_y,
        1,
        width - 2,
        "控制操作"
    )

    controls = (
        "① 启动桌面   "
        "② Debian终端   "
        "③ 系统详情   "
        "④ 关闭"
    )

    safe_add(
        win,
        control_y + 1,
        2,
        controls,
        curses.color_pair(5)
    )

    controls2 = "⑤ XFCE日志     R 刷新     Q 退出"

    safe_add(
        win,
        control_y + 2,
        2,
        controls2,
        curses.color_pair(5)
    )


def draw_input(win, width, height):
    row = height - 2

    safe_add(
        win,
        row,
        0,
        "─" * width,
        curses.color_pair(1)
    )

    safe_add(
        win,
        row + 1,
        2,
        "输入 > ",
        curses.color_pair(1) | curses.A_BOLD
    )

    try:
        win.move(row + 1, 9)
    except curses.error:
        pass


def draw(win, data):
    global LAST_SIZE
    global LAST_DATA

    height, width = win.getmaxyx()

    # 太小的时候给出提示
    if width < 42 or height < 18:
        win.erase()

        safe_add(
            win,
            max(0, height // 2 - 1),
            2,
            "终端空间太小",
            curses.color_pair(4) | curses.A_BOLD
        )

        safe_add(
            win,
            max(0, height // 2),
            2,
            f"当前：{width} × {height}",
            curses.color_pair(5)
        )

        safe_add(
            win,
            max(0, height // 2 + 1),
            2,
            "请放大 Termux 窗口。",
            curses.color_pair(5)
        )

        win.refresh()

        LAST_SIZE = (width, height)
        LAST_DATA = data.copy()

        return

    size_changed = (width, height) != LAST_SIZE

    if size_changed:
        win.erase()

    draw_header(win, width)

    # 72 列以上双栏
    if width >= 72:
        draw_dual(win, data, width, height)
    else:
        draw_single(win, data, width, height)

    draw_controls(win, width, height)
    draw_input(win, width, height)

    win.refresh()

    LAST_SIZE = (width, height)
    LAST_DATA = data.copy()


# ============================================================
# 操作
# ============================================================

def start_desktop():
    if xfce_online():
        return

    if not os.path.isfile(START):
        return

    try:
        log = open(LOG, "a")

        subprocess.Popen(
            [START],
            stdout=log,
            stderr=log,
            start_new_session=True
        )

    except Exception:
        pass


def shell_screen(stdscr):
    curses.endwin()

    print()
    print("  Debian 终端")
    print("  ----------------------------------------")
    print("  输入 exit 返回控制中心。")
    print()

    subprocess.call([
        "proot-distro",
        "login",
        "debian",
        "--",
        "bash"
    ])

    stdscr.clear()
    stdscr.refresh()


def detail_screen(stdscr):
    curses.endwin()

    os.system("clear")

    print()
    print("  Debian 系统详情")
    print("  ========================================")
    print()
    print("  系统       :", os_name())
    print("  架构       :", run("uname -m"))
    print("  Kernel     :", run("uname -r"))
    print("  PRoot      :", proot_version())
    print("  CPU        :", cpu_usage())
    print("  内存       :", memory())
    print("  Swap       :", swap())
    print("  存储       :", storage())
    print("  运行时间   :", uptime())
    print()
    print("  XFCE       :", "在线" if xfce_online() else "离线")
    print("  X11        :", "在线" if x11_online() else "离线")
    print("  PulseAudio :", "在线" if pulse_online() else "离线")
    print()

    input("  按 Enter 返回...")

    stdscr.clear()
    stdscr.refresh()


def log_screen(stdscr):
    curses.endwin()

    os.system("clear")

    print()
    print("  XFCE 日志")
    print("  ========================================")
    print()

    if os.path.isfile(LOG):
        try:
            with open(LOG, errors="replace") as f:
                lines = f.readlines()

            for line in lines[-70:]:
                print(line.rstrip())

        except Exception as e:
            print("读取日志失败：", e)

    else:
        print("暂无 XFCE 日志。")

    print()
    input("  按 Enter 返回...")

    stdscr.clear()
    stdscr.refresh()


def shutdown():
    curses.endwin()

    os.system("clear")

    print()
    print("  关闭 Debian 桌面")
    print("  ========================================")
    print()
    print("  只关闭 XFCE 相关进程。")
    print("  Debian 文件不会删除。")
    print()

    answer = input("  确定关闭？[y/N] ")

    if answer.lower() == "y":
        targets = [
            "xfce4-session",
            "xfwm4",
            "xfdesktop",
            "xfce4-panel"
        ]

        for target in targets:
            subprocess.run(
                ["pkill", "-f", target],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL
            )

        time.sleep(1)

        print()
        print("  [ OK ] XFCE 已关闭")
        time.sleep(1)

    curses.initscr()


# ============================================================
# 主程序
# ============================================================

def main(stdscr):
    global LAST_SIZE
    global LAST_DATA

    colors()

    curses.curs_set(1)
    stdscr.keypad(True)
    stdscr.nodelay(True)

    last_update = 0

    while True:
        now = time.monotonic()

        # 每秒检查一次状态
        if now - last_update >= REFRESH_INTERVAL:
            data = collect()

            # 尺寸改变时 curses 本身也可能收到 resize
            try:
                draw(stdscr, data)
            except curses.error:
                pass

            last_update = now

        key = stdscr.getch()

        if key == -1:
            time.sleep(0.03)
            continue

        # 处理终端尺寸变化
        if key == curses.KEY_RESIZE:
            LAST_SIZE = (0, 0)
            stdscr.clear()
            continue

        if key in (ord("1"),):
            start_desktop()

        elif key in (ord("2"),):
            shell_screen(stdscr)
            LAST_SIZE = (0, 0)

        elif key in (ord("3"),):
            detail_screen(stdscr)
            LAST_SIZE = (0, 0)

        elif key in (ord("4"),):
            shutdown()
            LAST_SIZE = (0, 0)

        elif key in (ord("5"),):
            log_screen(stdscr)
            LAST_SIZE = (0, 0)

        elif key in (ord("r"), ord("R")):
            LAST_DATA = {}
            LAST_SIZE = (0, 0)

        elif key in (ord("q"), ord("Q")):
            break


def run_app():
    try:
        curses.wrapper(main)

    except KeyboardInterrupt:
        pass

    finally:
        print("\033[?25h\033[0m")


if __name__ == "__main__":
    run_app()
PYTHON

chmod +x "$PY"

cat > "$BIN" <<'LAUNCHER'
#!/data/data/com.termux/files/usr/bin/bas
exec python "$HOME/.debian-control-v8.py" "$@"
LAUNCHER

chmod +x "$BIN"

echo
echo "=============================================="
echo " Debian Linux 控制中心 V8 安装完成"
echo "=============================================="
echo
echo "运行：debian"
echo
