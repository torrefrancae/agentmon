#!/bin/bash
# Display power for a Linux console: off, on, or auto-blank 1 minute after a key.
MODE="${1:-}"
PIDFILE=/tmp/agmon-dpms.pid
MODEFILE=/tmp/agmon-display.mode
PYFILE=/tmp/agmon-dpms.py

stop_watch() {
  if [ -f "$PIDFILE" ]; then
    old=$(cat "$PIDFILE" 2>/dev/null || true)
    if [ -n "${old:-}" ]; then
      kill "$old" 2>/dev/null || true
      sleep 0.2
      kill -9 "$old" 2>/dev/null || true
    fi
    rm -f "$PIDFILE"
  fi
}

write_mode() {
  printf '%s\n' "$1" > "$MODEFILE"
  chmod 644 "$MODEFILE" 2>/dev/null || true
}

watch_alive() {
  [ -f "$PIDFILE" ] || return 1
  old=$(cat "$PIDFILE" 2>/dev/null || true)
  [ -n "${old:-}" ] || return 1
  ps -p "$old" >/dev/null 2>&1
}

session_env() {
  PID=""
  for comm in gnome-shell Xorg Xwayland sway hyprland kwin_wayland plasmashell xfce4-session; do
    PID=$(pgrep -n "$comm" 2>/dev/null || true)
    if [ -n "$PID" ]; then
      break
    fi
  done
  if [ -z "$PID" ]; then
    return 1
  fi
  USER_NAME=$(ps -o user= -p "$PID" | awk '{print $1}')
  UID_NUM=$(id -u "$USER_NAME" 2>/dev/null || true)
  grab() {
    tr '\0' '\n' < "/proc/$PID/environ" 2>/dev/null | sed -n "s/^$1=//p" | head -1
  }
  DISPLAY_V=$(grab DISPLAY)
  XAUTH_V=$(grab XAUTHORITY)
  WAYLAND_V=$(grab WAYLAND_DISPLAY)
  DBUS_V=$(grab DBUS_SESSION_BUS_ADDRESS)
  RUNTIME_V=$(grab XDG_RUNTIME_DIR)
  if [ -z "${DISPLAY_V:-}" ]; then
    DISPLAY_V=:0
  fi
  if [ -z "${RUNTIME_V:-}" ] && [ -n "${UID_NUM:-}" ]; then
    RUNTIME_V="/run/user/$UID_NUM"
  fi
  if [ -z "${DBUS_V:-}" ] && [ -n "${RUNTIME_V:-}" ]; then
    DBUS_V="unix:path=$RUNTIME_V/bus"
  fi
  if [ -z "${XAUTH_V:-}" ] && [ -n "${USER_NAME:-}" ]; then
    for cand in "/run/user/${UID_NUM}/gdm/Xauthority" "/home/$USER_NAME/.Xauthority"; do
      if [ -f "$cand" ]; then
        XAUTH_V=$cand
        break
      fi
    done
  fi
  return 0
}

run_user() {
  if [ -z "${USER_NAME:-}" ] || [ "$(id -un)" = "$USER_NAME" ]; then
    env \
      DISPLAY="${DISPLAY_V:-:0}" \
      ${XAUTH_V:+XAUTHORITY="$XAUTH_V"} \
      WAYLAND_DISPLAY="${WAYLAND_V:-}" \
      DBUS_SESSION_BUS_ADDRESS="${DBUS_V:-}" \
      XDG_RUNTIME_DIR="${RUNTIME_V:-}" \
      "$@"
    return $?
  fi
  sudo -u "$USER_NAME" env \
    DISPLAY="${DISPLAY_V:-:0}" \
    ${XAUTH_V:+XAUTHORITY="$XAUTH_V"} \
    WAYLAND_DISPLAY="${WAYLAND_V:-}" \
    DBUS_SESSION_BUS_ADDRESS="${DBUS_V:-}" \
    XDG_RUNTIME_DIR="${RUNTIME_V:-}" \
    "$@"
}

blank_now() {
  session_env || true
  if run_user xset dpms force off >/dev/null 2>&1; then
    return 0
  fi
  if run_user hyprctl dispatch dpms off >/dev/null 2>&1; then
    return 0
  fi
  if run_user swaymsg "output * dpms off" >/dev/null 2>&1; then
    return 0
  fi
  if run_user kscreen-doctor --dpms off >/dev/null 2>&1; then
    return 0
  fi
  if run_user gdbus call --session --dest org.gnome.ScreenSaver --object-path /org/gnome/ScreenSaver --method org.gnome.ScreenSaver.SetActive true >/dev/null 2>&1; then
    return 0
  fi
  if setterm --blank force </dev/tty1 >/dev/tty1 2>/dev/null; then
    return 0
  fi
  return 1
}

wake_now() {
  session_env || true
  hit=0
  run_user xset dpms force on >/dev/null 2>&1 && hit=1
  run_user xset s reset >/dev/null 2>&1 || true
  run_user hyprctl dispatch dpms on >/dev/null 2>&1 && hit=1
  run_user swaymsg "output * dpms on" >/dev/null 2>&1 && hit=1
  run_user kscreen-doctor --dpms on >/dev/null 2>&1 && hit=1
  run_user gdbus call --session --dest org.gnome.ScreenSaver --object-path /org/gnome/ScreenSaver --method org.gnome.ScreenSaver.SetActive false >/dev/null 2>&1 && hit=1
  setterm --blank poke --blank 0 </dev/tty1 >/dev/tty1 2>/dev/null && hit=1
  [ "$hit" -eq 1 ]
}

disable_idle() {
  session_env || true
  run_user xset +dpms >/dev/null 2>&1 || true
  run_user xset dpms 0 0 0 >/dev/null 2>&1 || true
  run_user xset s off >/dev/null 2>&1 || true
  run_user gsettings set org.gnome.desktop.session idle-delay 0 >/dev/null 2>&1 || true
  run_user gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-ac-timeout 0 >/dev/null 2>&1 || true
  run_user gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-battery-timeout 0 >/dev/null 2>&1 || true
}

arm_fallback() {
  session_env || true
  hit=0
  if run_user xset +dpms >/dev/null 2>&1 && run_user xset dpms 60 60 60 >/dev/null 2>&1; then
    run_user xset s 60 >/dev/null 2>&1 || true
    hit=1
  fi
  if run_user gsettings set org.gnome.desktop.session idle-delay 60 >/dev/null 2>&1; then
    run_user gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-ac-type blank >/dev/null 2>&1 || true
    run_user gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-ac-timeout 60 >/dev/null 2>&1 || true
    run_user gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-battery-type blank >/dev/null 2>&1 || true
    run_user gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-battery-timeout 60 >/dev/null 2>&1 || true
    hit=1
  fi
  [ "$hit" -eq 1 ]
}

write_watch_py() {
  cat > "$PYFILE" << 'AGMON_PY'
import os
import select
import struct
import subprocess
import sys
import time

PIDFILE = "/tmp/agmon-dpms.pid"


def keyboards():
    found = []
    root = "/sys/class/input"
    try:
        names = os.listdir(root)
    except OSError:
        return found
    for ev in names:
        if not ev.startswith("event"):
            continue
        name_path = os.path.join(root, ev, "device", "name")
        try:
            with open(name_path, "r", encoding="utf-8", errors="replace") as fh:
                name = fh.read().strip().lower()
        except OSError:
            continue
        if "keyboard" in name or "kbd" in name or "keypad" in name:
            found.append("/dev/input/" + ev)
    return found


def run_user(args):
    user = os.environ.get("AGMON_USER", "")
    env_kv = ["DISPLAY=" + os.environ.get("AGMON_DISPLAY", ":0")]
    for key, env_name in (
        ("XAUTHORITY", "AGMON_XAUTH"),
        ("WAYLAND_DISPLAY", "AGMON_WAYLAND"),
        ("DBUS_SESSION_BUS_ADDRESS", "AGMON_DBUS"),
        ("XDG_RUNTIME_DIR", "AGMON_RUNTIME"),
    ):
        value = os.environ.get(env_name, "")
        if value:
            env_kv.append(key + "=" + value)
    if user and user != "root" and os.geteuid() == 0:
        cmd = ["sudo", "-u", user, "env", *env_kv, *args]
    else:
        cmd = ["env", *env_kv, *args]
    try:
        return subprocess.call(
            cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        ) == 0
    except OSError:
        return False


def try_cmds(cmds):
    for cmd in cmds:
        if run_user(cmd):
            return True
    return False


def blank():
    return try_cmds(
        [
            ["xset", "dpms", "force", "off"],
            ["hyprctl", "dispatch", "dpms", "off"],
            ["swaymsg", "output * dpms off"],
            ["kscreen-doctor", "--dpms", "off"],
            [
                "gdbus",
                "call",
                "--session",
                "--dest",
                "org.gnome.ScreenSaver",
                "--object-path",
                "/org/gnome/ScreenSaver",
                "--method",
                "org.gnome.ScreenSaver.SetActive",
                "true",
            ],
        ]
    )


def wake():
    return try_cmds(
        [
            ["xset", "dpms", "force", "on"],
            ["hyprctl", "dispatch", "dpms", "on"],
            ["swaymsg", "output * dpms on"],
            ["kscreen-doctor", "--dpms", "on"],
            [
                "gdbus",
                "call",
                "--session",
                "--dest",
                "org.gnome.ScreenSaver",
                "--object-path",
                "/org/gnome/ScreenSaver",
                "--method",
                "org.gnome.ScreenSaver.SetActive",
                "false",
            ],
        ]
    )


def saw_key(blob):
    if not blob:
        return False
    if len(blob) % 24 == 0:
        size, fmt = 24, "llHHi"
    elif len(blob) % 16 == 0:
        size, fmt = 16, "IIHHi"
    else:
        size, fmt = 24, "llHHi"
        blob = blob[: len(blob) - (len(blob) % 24)]
        if not blob:
            return False
    hit = False
    for off in range(0, len(blob), size):
        fields = struct.unpack_from(fmt, blob, off)
        if fields[2] == 1 and fields[4] in (0, 1, 2):
            hit = True
    return hit


def daemonize():
    if os.fork() > 0:
        os._exit(0)
    os.setsid()
    if os.fork() > 0:
        os._exit(0)
    null = os.open("/dev/null", os.O_RDWR)
    for slot in (0, 1, 2):
        os.dup2(null, slot)
    os.close(null)
    with open(PIDFILE, "w", encoding="utf-8") as fh:
        fh.write(str(os.getpid()))
    os.chmod(PIDFILE, 0o644)


def main():
    kbds = keyboards()
    if not kbds:
        sys.exit(2)
    fds = []
    for path in kbds:
        try:
            fds.append(os.open(path, os.O_RDONLY | os.O_NONBLOCK))
        except OSError:
            continue
    if not fds:
        sys.exit(2)
    daemonize()
    deadline = None
    blanked = False
    while True:
        timeout = 1.0
        if deadline is not None:
            timeout = max(0.2, deadline - time.time())
        try:
            ready, _, _ = select.select(fds, [], [], timeout)
        except (OSError, ValueError):
            time.sleep(1)
            continue
        now = time.time()
        activity = False
        for fd in ready:
            try:
                blob = os.read(fd, 4096)
            except OSError:
                continue
            if blob and saw_key(blob):
                activity = True
        if activity:
            if blanked:
                wake()
                blanked = False
            deadline = now + 60
        if deadline is not None and now >= deadline and not blanked:
            blank()
            blanked = True
            deadline = None


if __name__ == "__main__":
    main()
AGMON_PY
  chmod 755 "$PYFILE"
}

start_keyboard_watch() {
  if ! command -v python3 >/dev/null 2>&1; then
    return 1
  fi
  session_env || true
  export AGMON_USER="${USER_NAME:-}"
  export AGMON_DISPLAY="${DISPLAY_V:-:0}"
  export AGMON_XAUTH="${XAUTH_V:-}"
  export AGMON_WAYLAND="${WAYLAND_V:-}"
  export AGMON_DBUS="${DBUS_V:-}"
  export AGMON_RUNTIME="${RUNTIME_V:-}"
  write_watch_py
  python3 "$PYFILE"
  status=$?
  if [ "$status" -ne 0 ]; then
    return 1
  fi
  sleep 0.4
  watch_alive
}

HOLD_FILE="/var/lib/et-debian/agentmon-screen-off"
COVER_PY="/tmp/agmon-screen-off.py"
COVER_PID="/tmp/agmon-screen-off.pid"
COVER_LOG="/tmp/agmon-screen-off.log"

cover_alive() {
  [ -f "$COVER_PID" ] || return 1
  old=$(cat "$COVER_PID" 2>/dev/null || true)
  [ -n "${old:-}" ] || return 1
  ps -p "$old" >/dev/null 2>&1 || return 1
  tr '\0' ' ' < "/proc/$old/cmdline" 2>/dev/null | grep -q 'agmon-screen-off.py'
}

stop_cover() {
  if [ -f "$COVER_PID" ]; then
    old=$(cat "$COVER_PID" 2>/dev/null || true)
    if [ -n "${old:-}" ]; then
      kill "$old" >/dev/null 2>&1 || true
      sleep 0.3
      kill -9 "$old" >/dev/null 2>&1 || true
    fi
    rm -f "$COVER_PID"
  fi
  rm -f "$HOLD_FILE"
}

start_cover() {
  session_env || return 1
  command -v python3 >/dev/null 2>&1 || return 1
  mkdir -p /var/lib/et-debian
  : > "$HOLD_FILE"
  cat > "$COVER_PY" << 'PY'
import fcntl
import os
import select
import signal
import struct
import subprocess
import sys

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("Gtk", "3.0")
from gi.repository import Gdk, GLib, Gtk

WARN = "screen is off, turn on in agentmon and/or press window key to disable screen off"
HOLD = "/var/lib/et-debian/agentmon-screen-off"
STATE = "/tmp/agmon-screen-off.state"
PIDF = "/tmp/agmon-screen-off.pid"
EVENT = struct.Struct("llHHI")
EV_KEY = 1
SUPER = {125, 126}
released = False
settled = False
lit = False
hide_id = 0
fds = {}
failed = {}


def write_state(text):
    try:
        with open(STATE, "w", encoding="ascii") as handle:
            handle.write(text + "\n")
    except OSError:
        pass


def ungrab_keys():
    for fd in list(fds.values()):
        try:
            fcntl.ioctl(fd, 0x40044590, 0)
        except OSError:
            pass


def panel_off():
    script = "/usr/local/sbin/et-debian-panel-off"
    if os.path.isfile(script) and os.access(script, os.X_OK):
        subprocess.call([script], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return
    root = "/sys/class/backlight"
    try:
        names = os.listdir(root)
    except OSError:
        return
    for name in names:
        node = os.path.join(root, name)
        try:
            with open(os.path.join(node, "brightness"), "w", encoding="ascii") as handle:
                handle.write("0\n")
            power = os.path.join(node, "bl_power")
            if os.path.exists(power):
                with open(power, "w", encoding="ascii") as handle:
                    handle.write("4\n")
        except OSError:
            pass


def panel_on():
    script = "/usr/local/sbin/et-debian-panel-on"
    if os.path.isfile(script) and os.access(script, os.X_OK):
        env = os.environ.copy()
        env["ET_DEBIAN_PANEL_ON_MODE"] = "backlight"
        subprocess.call([script], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return
    root = "/sys/class/backlight"
    try:
        names = os.listdir(root)
    except OSError:
        return
    for name in names:
        node = os.path.join(root, name)
        try:
            power = os.path.join(node, "bl_power")
            if os.path.exists(power):
                with open(power, "w", encoding="ascii") as handle:
                    handle.write("0\n")
            max_path = os.path.join(node, "max_brightness")
            saved = "/var/lib/et-debian/backlight-" + name + ".saved"
            val = ""
            if os.path.isfile(saved):
                with open(saved, "r", encoding="ascii", errors="replace") as handle:
                    val = handle.read().strip()
            if not val:
                with open(max_path, "r", encoding="ascii") as handle:
                    val = handle.read().strip() or "1"
            with open(os.path.join(node, "brightness"), "w", encoding="ascii") as handle:
                handle.write(val + "\n")
        except OSError:
            pass


def do_release():
    global released
    if released:
        return False
    released = True
    ungrab_keys()
    panel_on()
    try:
        os.remove(HOLD)
    except OSError:
        pass
    write_state("on")
    Gtk.main_quit()
    return False


def release(*_args):
    GLib.idle_add(do_release)


signal.signal(signal.SIGTERM, release)
signal.signal(signal.SIGINT, release)

black = Gdk.RGBA()
black.parse("#000000")
ink = Gdk.RGBA()
ink.parse("#d0d0d0")

css = Gtk.CssProvider()
css.load_from_data(
    b"window, box { background-color: #000000; }"
    b"label { color: #d0d0d0; font-size: 44px; }"
)
Gtk.StyleContext.add_provider_for_screen(
    Gdk.Screen.get_default(),
    css,
    Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
)

win = Gtk.Window(type=Gtk.WindowType.TOPLEVEL)
win.set_title("agmon-screen-off")
win.set_decorated(False)
win.set_app_paintable(True)
rgba = win.get_screen().get_rgba_visual()
if rgba is not None:
    win.set_visual(rgba)
win.set_keep_above(True)
win.set_skip_taskbar_hint(True)
win.set_skip_pager_hint(True)
win.set_accept_focus(True)
win.override_background_color(Gtk.StateFlags.NORMAL, black)
win.stick()
win.fullscreen()
box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
box.override_background_color(Gtk.StateFlags.NORMAL, black)
box.set_valign(Gtk.Align.CENTER)
box.set_halign(Gtk.Align.CENTER)
label = Gtk.Label(label=WARN)
label.set_line_wrap(True)
label.set_justify(Gtk.Justification.CENTER)
label.set_max_width_chars(36)
label.set_width_chars(36)
label.override_color(Gtk.StateFlags.NORMAL, ink)
label.set_opacity(0)
box.pack_start(label, False, False, 0)
win.add(box)


def hide_warn():
    global hide_id, lit
    hide_id = 0
    lit = False
    label.set_opacity(0)
    write_state("dark")
    panel_off()
    print("DARK", flush=True)
    return False


def raise_cover():
    win.set_keep_above(True)
    win.present()
    gdk_win = win.get_window()
    if gdk_win is not None:
        gdk_win.raise_()
        try:
            seat = gdk_win.get_display().get_default_seat()
            seat.grab(gdk_win, Gdk.SeatCapabilities.KEYBOARD, True, None, None, None)
        except Exception:
            pass


def show_warn():
    global hide_id, lit
    if released or not settled:
        return False
    if not lit:
        panel_on()
        lit = True
        raise_cover()
        label.set_opacity(1)
        write_state("warn")
        print("LIT", flush=True)
        GLib.timeout_add(200, sample_self, "warn")
    if hide_id:
        GLib.source_remove(hide_id)
    hide_id = GLib.timeout_add_seconds(60, hide_warn)
    return False


def on_code(code):
    if code in SUPER:
        GLib.idle_add(do_release)
        return
    GLib.idle_add(show_warn)


def on_key(_widget, event):
    if event.keyval in (Gdk.KEY_Super_L, Gdk.KEY_Super_R):
        do_release()
        return True
    show_warn()
    return True


def on_map(_widget, *_args):
    try:
        gdk_win = win.get_window()
        if gdk_win is not None:
            seat = gdk_win.get_display().get_default_seat()
            seat.grab(gdk_win, Gdk.SeatCapabilities.KEYBOARD, True, None, None, None)
            print("GRAB_OK", flush=True)
            try:
                import cairo
                width = max(win.get_allocated_width(), 1)
                height = max(win.get_allocated_height(), 1)
                gdk_win.set_opaque_region(cairo.Region(cairo.RectangleInt(0, 0, width, height)))
            except Exception as exc:
                print("OPAQUE", exc, flush=True)
    except Exception as exc:
        print("GRAB_FAIL", exc, flush=True)
    return False


def keyboard_paths():
    found = []
    root = "/sys/class/input"
    try:
        names = os.listdir(root)
    except OSError:
        return found
    for ev in names:
        if not ev.startswith("event"):
            continue
        name_path = os.path.join(root, ev, "device", "name")
        try:
            with open(name_path, "r", encoding="utf-8", errors="replace") as handle:
                name = handle.read().strip().lower()
        except OSError:
            continue
        if "keyboard" in name or "kbd" in name or "keypad" in name:
            found.append("/dev/input/" + ev)
    return found


def refresh_keys():
    for path in keyboard_paths():
        if path in fds or path in failed:
            continue
        try:
            fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
            try:
                while os.read(fd, EVENT.size * 64):
                    pass
            except OSError:
                pass
            try:
                fcntl.ioctl(fd, 0x40044590, 1)
                print("GRABBED", path, flush=True)
            except OSError as exc:
                print("GRAB_DEV_FAIL", path, exc, flush=True)
            fds[path] = fd
            print("KEY", path, flush=True)
        except OSError as exc:
            failed[path] = True
            print("OPEN_FAIL", path, exc, flush=True)


def paint_black(widget, cr):
    try:
        import cairo
        cr.set_operator(cairo.OPERATOR_SOURCE)
    except Exception:
        pass
    cr.set_source_rgba(0, 0, 0, 1)
    cr.paint()
    try:
        import cairo
        cr.set_operator(cairo.OPERATOR_OVER)
    except Exception:
        pass
    child = widget.get_child()
    if child is not None:
        widget.propagate_draw(child, cr)
    return True


def sample_self(tag):
    gdk_win = win.get_window()
    if gdk_win is None:
        print("SELF", tag, "nowin", flush=True)
        return False
    width = gdk_win.get_width()
    height = gdk_win.get_height()
    if width < 40 or height < 40:
        print("SELF", tag, "small", width, height, flush=True)
        return False
    pixbuf = Gdk.pixbuf_get_from_window(gdk_win, width // 2 - 120, height // 2 - 40, 240, 80)
    if pixbuf is None:
        print("SELF", tag, "nopix", flush=True)
        return False
    pixels = pixbuf.get_pixels()
    channels = pixbuf.get_n_channels()
    stride = pixbuf.get_rowstride()
    black = gray = other = 0
    for y in range(pixbuf.get_height()):
        for x in range(pixbuf.get_width()):
            index = y * stride + x * channels
            red, green, blue = pixels[index], pixels[index + 1], pixels[index + 2]
            if red < 12 and green < 12 and blue < 12:
                black += 1
            elif max(red, green, blue) - min(red, green, blue) < 24 and 40 <= red <= 200:
                gray += 1
            else:
                other += 1
    print(f"SELF {tag} black={black} gray={gray} other={other}", flush=True)
    return False


win.connect("draw", paint_black)
win.connect("key-press-event", on_key)
win.connect("map-event", on_map)
win.connect("delete-event", lambda *_args: True)
win.show_all()
win.present()
GLib.timeout_add(500, sample_self, "up")
with open(PIDF, "w", encoding="ascii") as handle:
    handle.write(str(os.getpid()) + "\n")
write_state("dark")
print("COVER", flush=True)


def settle():
    global settled
    if released:
        return False
    settled = True
    panel_off()
    write_state("dark")
    print("DARK", flush=True)
    return False


GLib.timeout_add(200, settle)
step_busy = False


def evdev_step():
    global step_busy
    if released:
        return False
    if step_busy:
        return True
    step_busy = True
    refresh_keys()
    if fds:
        try:
            ready, _, _ = select.select(list(fds.values()), [], [], 0)
        except (OSError, ValueError):
            ready = []
        for fd in ready:
            try:
                data = os.read(fd, EVENT.size * 64)
            except OSError:
                data = b""
            if not data:
                for path, one in list(fds.items()):
                    if one == fd:
                        fds.pop(path, None)
                        break
                try:
                    os.close(fd)
                except OSError:
                    pass
                continue
            for offset in range(0, len(data) - EVENT.size + 1, EVENT.size):
                _sec, _usec, typ, code, value = EVENT.unpack_from(data, offset)
                if typ == EV_KEY and value == 1:
                    on_code(code)
    step_busy = False
    return True


GLib.timeout_add(80, evdev_step)
Gtk.main()
sys.exit(0)
PY
  chmod 755 "$COVER_PY"
  run_user xdotool key Escape >/dev/null 2>&1 || true
  rm -f "$COVER_PID" "$COVER_LOG"
  setsid env \
    DISPLAY="${DISPLAY_V:-:0}" \
    ${XAUTH_V:+XAUTHORITY="$XAUTH_V"} \
    WAYLAND_DISPLAY="${WAYLAND_V:-}" \
    DBUS_SESSION_BUS_ADDRESS="${DBUS_V:-}" \
    XDG_RUNTIME_DIR="${RUNTIME_V:-}" \
    python3 "$COVER_PY" >"$COVER_LOG" 2>&1 </dev/null &
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    if cover_alive && grep -q '^COVER$' "$COVER_LOG" 2>/dev/null; then
      return 0
    fi
    sleep 0.15
  done
  echo "screen cover failed" >&2
  tail -n 40 "$COVER_LOG" >&2 || true
  stop_cover
  return 1
}

case "$MODE" in
  off)
    stop_watch
    stop_cover
    disable_idle
    if start_cover; then
      write_mode off
      echo SCREEN_OFF
      exit 0
    fi
    if blank_now; then
      write_mode off
      echo SCREEN_OFF
      exit 0
    fi
    echo "screen off failed" >&2
    exit 1
    ;;
  on)
    stop_watch
    stop_cover
    if [ -x /usr/local/sbin/et-debian-panel-on ]; then
      ET_DEBIAN_PANEL_ON_MODE=backlight /usr/local/sbin/et-debian-panel-on >/dev/null 2>&1 || true
    fi
    disable_idle
    wake_now || true
    write_mode on
    echo SCREEN_ON
    ;;
  auto)
    stop_watch
    stop_cover
    if start_keyboard_watch; then
      disable_idle
      write_mode auto
      echo SCREEN_AUTO
    elif arm_fallback; then
      write_mode auto
      echo SCREEN_AUTO
    else
      echo "screen auto failed" >&2
      exit 1
    fi
    ;;
  get)
    if cover_alive; then
      echo MODE_OFF
      exit 0
    fi
    if watch_alive; then
      echo MODE_AUTO
      exit 0
    fi
    if [ -f "$MODEFILE" ]; then
      m=$(cat "$MODEFILE" 2>/dev/null || true)
      case "$m" in
        on) echo MODE_ON; exit 0 ;;
        off|auto) echo MODE_UNKNOWN; exit 0 ;;
      esac
    fi
    echo MODE_UNKNOWN
    ;;
  *)
    echo "bad display mode" >&2
    exit 1
    ;;
esac
