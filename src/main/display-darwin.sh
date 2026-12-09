#!/bin/bash
# Display power for a Mac console: off, on, or auto-blank 1 minute after keyboard use.
MODE="${1:-}"
PIDFILE=/tmp/agmon-dpms.pid
MODEFILE=/tmp/agmon-display.mode
WATCH=/tmp/agmon-dpms.sh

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

write_watch() {
  cat > "$WATCH" << 'EOS'
#!/bin/bash
echo $$ > /tmp/agmon-dpms.pid
chmod 644 /tmp/agmon-dpms.pid 2>/dev/null || true
prev=999999
armed=0
while true; do
  idle=$(ioreg -c IOHIDSystem 2>/dev/null | awk '/HIDIdleTime/ { printf "%d", $NF / 1000000000; exit }')
  case "$idle" in
    ""|*[!0-9]*)
      sleep 2
      continue
      ;;
  esac
  if [ "$idle" -lt "$prev" ] && [ "$idle" -lt 3 ]; then
    armed=1
  fi
  if [ "$armed" -eq 1 ] && [ "$idle" -ge 60 ]; then
    pmset displaysleepnow >/dev/null 2>&1 || true
    armed=0
  fi
  prev=$idle
  sleep 2
done
EOS
  chmod 755 "$WATCH"
}

start_watch() {
  write_watch
  perl -MPOSIX=setsid -e 'fork and exit; setsid; fork and exit; exec @ARGV or die $!' /bin/bash "$WATCH"
  sleep 0.4
  watch_alive
}

case "$MODE" in
  off)
    stop_watch
    pkill -x caffeinate >/dev/null 2>&1 || true
    pmset -a displaysleep 0 >/dev/null 2>&1 || true
    pmset displaysleepnow || exit 1
    write_mode off
    echo SCREEN_OFF
    ;;
  on)
    stop_watch
    pkill -x caffeinate >/dev/null 2>&1 || true
    pmset -a displaysleep 0 || exit 1
    caffeinate -u -t 1
    write_mode on
    echo SCREEN_ON
    ;;
  auto)
    stop_watch
    pkill -x caffeinate >/dev/null 2>&1 || true
    pmset -a displaysleep 0 || exit 1
    start_watch || exit 1
    write_mode auto
    echo SCREEN_AUTO
    ;;
  get)
    if watch_alive; then
      echo MODE_AUTO
      exit 0
    fi
    if [ -f "$MODEFILE" ]; then
      m=$(cat "$MODEFILE" 2>/dev/null || true)
      case "$m" in
        off) echo MODE_OFF; exit 0 ;;
        on) echo MODE_ON; exit 0 ;;
        auto) echo MODE_UNKNOWN; exit 0 ;;
      esac
    fi
    mins=$(pmset -g 2>/dev/null | awk '/displaysleep/ { print $2; exit }')
    if [ "$mins" = "0" ]; then
      echo MODE_ON
    else
      echo MODE_UNKNOWN
    fi
    ;;
  *)
    echo "bad display mode" >&2
    exit 1
    ;;
esac
