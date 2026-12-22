#!/usr/bin/env bash
set -euo pipefail

VIRTUAL_SINK="dual_stereo_sink"
VIRTUAL_DESC="Dual Stereo (L/R)"
LEFT_UNIT="shivam-dual-stereo-left"
RIGHT_UNIT="shivam-dual-stereo-right"
LEFT_NODE="dual_stereo_left"
RIGHT_NODE="dual_stereo_right"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/shivam-dual-stereo"
CONFIG_FILE="$STATE_DIR/config.json"
RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp}/shivam-dual-stereo"

mkdir -p "$STATE_DIR" "$RUNTIME_DIR"

valid_sink_name() {
  [[ "${1:-}" =~ ^[A-Za-z0-9._:-]+$ ]]
}

# Python helper for inspecting PipeWire/Pulse sinks and managing config safely.
py_helper() {
  python3 - "$VIRTUAL_SINK" "$CONFIG_FILE" "$@" <<'PYEOF'
import json
import os
import re
import subprocess
import sys

virtual_sink = sys.argv[1]
config_file = sys.argv[2]
cmd = sys.argv[3] if len(sys.argv) > 3 else "status"
args = sys.argv[4:]

def run(argv):
    res = subprocess.run(argv, capture_output=True, text=True)
    return res.returncode, res.stdout, res.stderr

def load_config():
    try:
        with open(config_file, "r", encoding="utf-8") as f:
            data = json.load(f)
            if isinstance(data, dict):
                return data
    except Exception:
        pass
    return {}

def save_config(cfg):
    os.makedirs(os.path.dirname(config_file), exist_ok=True)
    tmp = config_file + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(cfg, f, indent=2)
    os.replace(tmp, config_file)

def parse_sinks():
    rc, out, _ = run(["pactl", "-f", "json", "list", "sinks"])
    if rc == 0 and out.strip():
        try:
            raw = json.loads(out)
        except Exception:
            raw = []
    else:
        raw = []

    sinks = []
    for item in raw:
        name = str(item.get("name") or "")
        if not name or name == virtual_sink:
            continue
        props = item.get("properties") or {}
        desc = str(item.get("description") or props.get("device.description") or name)
        addr = str(props.get("api.bluez5.address") or "")
        is_bt = name.startswith("bluez_output.") or bool(addr)
        short_addr = ""
        if addr:
            parts = addr.strip().split(":")
            short_addr = ":".join(parts[-2:]) if len(parts) >= 2 else addr[-5:]
        elif is_bt:
            m = re.search(r"([0-9A-Fa-f]{2})_([0-9A-Fa-f]{2})\.\d+$", name)
            if m:
                short_addr = f"{m.group(1).upper()}:{m.group(2).upper()}"
        vol_dict = item.get("volume") or {}
        vol_pcts = []
        for ch_info in vol_dict.values():
            vp = ch_info.get("value_percent", "")
            m = re.search(r"(\d+)", str(vp))
            if m:
                vol_pcts.append(int(m.group(1)))
        volume = round(sum(vol_pcts) / len(vol_pcts)) if vol_pcts else 100
        muted = bool(item.get("mute", False))
        state = str(item.get("state") or "UNKNOWN")
        sinks.append({
            "name": name,
            "description": desc,
            "address": addr,
            "shortAddr": short_addr,
            "isBluetooth": is_bt,
            "connected": True,
            "volume": max(0, min(150, volume)),
            "muted": muted,
            "state": state,
        })
    # Sort Bluetooth sinks first, then alphabetically by description/name
    sinks.sort(key=lambda s: (
        0 if s["isBluetooth"] else 1,
        s["description"].lower(),
        s["name"],
    ))
    return sinks, raw

def virtual_sink_info(raw):
    for item in raw:
        if item.get("name") == virtual_sink:
            vol_dict = item.get("volume") or {}
            vol_pcts = []
            for ch_info in vol_dict.values():
                m = re.search(r"(\d+)", str(ch_info.get("value_percent", "")))
                if m:
                    vol_pcts.append(int(m.group(1)))
            volume = round(sum(vol_pcts) / len(vol_pcts)) if vol_pcts else 100
            return True, max(0, min(150, volume)), bool(item.get("mute", False))
    return False, 100, False

def auto_select(sinks, cfg):
    names = {s["name"] for s in sinks}
    left = str(cfg.get("leftSink") or "")
    right = str(cfg.get("rightSink") or "")
    changed = False

    # Prefer a pair of Bluetooth sinks if not configured or missing
    bt = [s["name"] for s in sinks if s["isBluetooth"]]
    all_names = [s["name"] for s in sinks]
    preferred = bt if len(bt) >= 2 else all_names

    if not left or left not in names:
        for cand in preferred:
            if cand != right:
                left = cand
                changed = True
                break
        else:
            if left and left not in names:
                pass
    if not right or right not in names or right == left:
        for cand in preferred:
            if cand != left:
                right = cand
                changed = True
                break

    if changed:
        cfg["leftSink"] = left
        cfg["rightSink"] = right
        save_config(cfg)
    return left, right

def get_default_sink():
    rc, out, _ = run(["pactl", "get-default-sink"])
    return out.strip() if rc == 0 else ""

def unit_active(unit):
    rc, out, _ = run(["systemctl", "--user", "is-active", unit])
    return rc == 0 and out.strip() == "active"

def get_status():
    cfg = load_config()
    sinks, raw = parse_sinks()
    left, right = auto_select(sinks, cfg)
    names = {s["name"]: s for s in sinks}
    vs_exists, vs_vol, vs_muted = virtual_sink_info(raw)
    left_up = unit_active("shivam-dual-stereo-left")
    right_up = unit_active("shivam-dual-stereo-right")
    active = vs_exists and left_up and right_up
    delay_target = str(cfg.get("delayTarget") or "none")
    if delay_target not in ("none", "left", "right"):
        delay_target = "none"
    try:
        delay_ms = max(0, min(300, int(cfg.get("delayMs", 0))))
    except Exception:
        delay_ms = 0
    mono = bool(cfg.get("monoPerSpeaker", True))
    return {
        "active": active,
        "virtualSinkExists": vs_exists,
        "virtualSink": virtual_sink,
        "defaultSink": get_default_sink(),
        "leftSink": left,
        "rightSink": right,
        "leftConnected": left in names,
        "rightConnected": right in names,
        "leftVol": names[left]["volume"] if left in names else 0,
        "rightVol": names[right]["volume"] if right in names else 0,
        "leftMuted": names[left]["muted"] if left in names else False,
        "rightMuted": names[right]["muted"] if right in names else False,
        "masterVol": vs_vol,
        "masterMuted": vs_muted,
        "monoPerSpeaker": mono,
        "delayTarget": delay_target,
        "delayMs": delay_ms,
        "previousDefaultSink": str(cfg.get("previousDefaultSink") or ""),
        "sinks": sinks,
        "error": "",
    }

if cmd == "status":
    print(json.dumps(get_status()))
elif cmd == "set":
    cfg = load_config()
    sinks, _ = parse_sinks()
    auto_select(sinks, cfg)
    key = args[0]
    val = args[1] if len(args) > 1 else ""
    if key == "leftSink":
        if cfg.get("rightSink") == val:
            cfg["rightSink"] = cfg.get("leftSink", "")
        cfg["leftSink"] = val
    elif key == "rightSink":
        if cfg.get("leftSink") == val:
            cfg["leftSink"] = cfg.get("rightSink", "")
        cfg["rightSink"] = val
    elif key == "swap":
        cfg["leftSink"], cfg["rightSink"] = cfg.get("rightSink", ""), cfg.get("leftSink", "")
    elif key == "monoPerSpeaker":
        cfg["monoPerSpeaker"] = val.lower() in ("1", "true", "yes", "on")
    elif key == "delay":
        target = val if val in ("none", "left", "right") else "none"
        ms = max(0, min(300, int(args[2]))) if len(args) > 2 else 0
        cfg["delayTarget"] = target
        cfg["delayMs"] = ms
    elif key == "previousDefaultSink":
        if val and val != virtual_sink:
            cfg["previousDefaultSink"] = val
    save_config(cfg)
    print(json.dumps(get_status()))
elif cmd == "list-moveable-inputs":
    rc, out, _ = run(["pactl", "-f", "json", "list", "sink-inputs"])
    if rc == 0 and out.strip():
        try:
            items = json.loads(out)
        except Exception:
            items = []
        for it in items:
            idx = it.get("index")
            props = it.get("properties") or {}
            node_name = str(props.get("node.name") or "")
            media_name = str(props.get("media.name") or "")
            app_name = str(props.get("application.name") or "")
            # Never move our own dual stereo loopbacks
            if (
                node_name.startswith("output.dual_stereo_")
                or node_name.startswith("input.dual_stereo_")
                or "Dual Stereo" in media_name
                or "Dual Stereo" in app_name
            ):
                continue
            if idx is not None:
                print(idx)
elif cmd == "find-virtual-modules":
    rc, out, _ = run(["pactl", "list", "short", "modules"])
    if rc == 0 and out.strip():
        for line in out.splitlines():
            parts = line.split("\t")
            if len(parts) >= 3 and f"sink_name={virtual_sink}" in parts[2]:
                if parts[0].strip().isdigit():
                    print(parts[0].strip())
PYEOF
}

stop_loopbacks() {
  systemctl --user stop "$LEFT_UNIT" "$RIGHT_UNIT" >/dev/null 2>&1 || true
  systemctl --user reset-failed "$LEFT_UNIT" "$RIGHT_UNIT" >/dev/null 2>&1 || true
  # Remove any stale links just in case
  sleep 0.1
}

wait_for_port() {
  local mode="$1" port="$2" tries=20
  while (( tries > 0 )); do
    if [[ "$mode" == "out" ]]; then
      if pw-link -o 2>/dev/null | grep -Fxq "$port"; then return 0; fi
    else
      if pw-link -i 2>/dev/null | grep -Fxq "$port"; then return 0; fi
    fi
    sleep 0.1
    tries=$((tries - 1))
  done
  return 1
}

link_safe() {
  local src="$1" dst="$2"
  pw-link "$src" "$dst" >/dev/null 2>&1 || true
}

start_loopbacks() {
  local status_json left_sink right_sink mono delay_target delay_ms
  status_json="$(py_helper status)"
  left_sink="$(printf '%s' "$status_json" | jq -r '.leftSink')"
  right_sink="$(printf '%s' "$status_json" | jq -r '.rightSink')"
  mono="$(printf '%s' "$status_json" | jq -r '.monoPerSpeaker')"
  delay_target="$(printf '%s' "$status_json" | jq -r '.delayTarget')"
  delay_ms="$(printf '%s' "$status_json" | jq -r '.delayMs')"

  if ! valid_sink_name "$left_sink" || ! valid_sink_name "$right_sink"; then
    echo "Invalid speaker sink selection" >&2
    return 1
  fi
  if [[ "$left_sink" == "$right_sink" ]]; then
    echo "Left and Right speakers must be different devices" >&2
    return 1
  fi

  local left_delay="0" right_delay="0"
  if [[ "$delay_target" == "left" && "$delay_ms" -gt 0 ]]; then
    left_delay="$(awk -v ms="$delay_ms" 'BEGIN { printf "%.3f", ms / 1000.0 }')"
  elif [[ "$delay_target" == "right" && "$delay_ms" -gt 0 ]]; then
    right_delay="$(awk -v ms="$delay_ms" 'BEGIN { printf "%.3f", ms / 1000.0 }')"
  fi

  stop_loopbacks

  local left_cap_props right_cap_props left_play_props right_play_props
  left_cap_props="{ node.name = \"input.${LEFT_NODE}\", media.name = \"Dual Stereo Left Input\", node.description = \"Dual Stereo Left\", stream.capture.sink = true, node.autoconnect = false, node.dont-reconnect = true, stream.dont-remix = true, node.dont-fallback = true }"
  left_play_props="{ node.name = \"output.${LEFT_NODE}\", media.name = \"Dual Stereo Left Output\", node.description = \"Dual Stereo Left\", target.object = \"${left_sink}\", node.autoconnect = false, node.dont-reconnect = true, stream.dont-remix = true, node.dont-fallback = true }"

  right_cap_props="{ node.name = \"input.${RIGHT_NODE}\", media.name = \"Dual Stereo Right Input\", node.description = \"Dual Stereo Right\", stream.capture.sink = true, node.autoconnect = false, node.dont-reconnect = true, stream.dont-remix = true, node.dont-fallback = true }"
  right_play_props="{ node.name = \"output.${RIGHT_NODE}\", media.name = \"Dual Stereo Right Output\", node.description = \"Dual Stereo Right\", target.object = \"${right_sink}\", node.autoconnect = false, node.dont-reconnect = true, stream.dont-remix = true, node.dont-fallback = true }"

  systemd-run --user --collect --quiet --unit="$LEFT_UNIT" \
    pw-loopback -n "$LEFT_NODE" -c 2 -m '[ FL, FR ]' -d "$left_delay" \
    -i "$left_cap_props" -o "$left_play_props"

  systemd-run --user --collect --quiet --unit="$RIGHT_UNIT" \
    pw-loopback -n "$RIGHT_NODE" -c 2 -m '[ FL, FR ]' -d "$right_delay" \
    -i "$right_cap_props" -o "$right_play_props"

  # Wait for loopback ports and speaker ports
  wait_for_port out "${VIRTUAL_SINK}:monitor_FL"
  wait_for_port out "${VIRTUAL_SINK}:monitor_FR"
  wait_for_port in "input.${LEFT_NODE}:input_FL"
  wait_for_port in "input.${RIGHT_NODE}:input_FL"
  wait_for_port out "output.${LEFT_NODE}:output_FL"
  wait_for_port out "output.${RIGHT_NODE}:output_FL"
  wait_for_port in "${left_sink}:playback_FL"
  wait_for_port in "${right_sink}:playback_FL"

  # Explicit stereo split links:
  # Left speaker gets ONLY monitor_FL (duplicated to both FL+FR if monoPerSpeaker=true)
  link_safe "${VIRTUAL_SINK}:monitor_FL" "input.${LEFT_NODE}:input_FL"
  if [[ "$mono" == "true" ]]; then
    link_safe "${VIRTUAL_SINK}:monitor_FL" "input.${LEFT_NODE}:input_FR"
  fi
  link_safe "output.${LEFT_NODE}:output_FL" "${left_sink}:playback_FL"
  link_safe "output.${LEFT_NODE}:output_FR" "${left_sink}:playback_FR"

  # Right speaker gets ONLY monitor_FR (duplicated to both FL+FR if monoPerSpeaker=true)
  if [[ "$mono" == "true" ]]; then
    link_safe "${VIRTUAL_SINK}:monitor_FR" "input.${RIGHT_NODE}:input_FL"
    link_safe "${VIRTUAL_SINK}:monitor_FR" "input.${RIGHT_NODE}:input_FR"
  else
    link_safe "${VIRTUAL_SINK}:monitor_FR" "input.${RIGHT_NODE}:input_FR"
  fi
  link_safe "output.${RIGHT_NODE}:output_FL" "${right_sink}:playback_FL"
  link_safe "output.${RIGHT_NODE}:output_FR" "${right_sink}:playback_FR"
}

ensure_virtual_sink() {
  if pactl list short sinks 2>/dev/null | awk '{print $2}' | grep -Fxq "$VIRTUAL_SINK"; then
    return 0
  fi
  pactl load-module module-null-sink \
    "sink_name=${VIRTUAL_SINK}" \
    "sink_properties=device.description=\"Dual_Stereo_(L/R)\" device.icon_name=audio-speakers" \
    channels=2 \
    channel_map=front-left,front-right >/dev/null
  # Wait for sink to appear in PipeWire graph
  wait_for_port out "${VIRTUAL_SINK}:monitor_FL"
}

move_streams_to() {
  local target="$1"
  local idx
  while IFS= read -r idx; do
    [[ -n "$idx" ]] && pactl move-sink-input "$idx" "$target" >/dev/null 2>&1 || true
  done < <(py_helper list-moveable-inputs)
}

cmd_enable() {
  local status_json left_conn right_conn cur_default
  status_json="$(py_helper status)"
  left_conn="$(printf '%s' "$status_json" | jq -r '.leftConnected')"
  right_conn="$(printf '%s' "$status_json" | jq -r '.rightConnected')"
  if [[ "$left_conn" != "true" || "$right_conn" != "true" ]]; then
    printf '%s\n' "$status_json" | jq --arg err "Connect both speakers before enabling Dual Stereo." '.error = $err'
    return 1
  fi

  cur_default="$(pactl get-default-sink 2>/dev/null || true)"
  if [[ -n "$cur_default" && "$cur_default" != "$VIRTUAL_SINK" ]]; then
    py_helper set previousDefaultSink "$cur_default" >/dev/null
  fi

  ensure_virtual_sink
  start_loopbacks
  pactl set-default-sink "$VIRTUAL_SINK" >/dev/null 2>&1 || true
  pactl set-sink-mute "$VIRTUAL_SINK" 0 >/dev/null 2>&1 || true
  move_streams_to "$VIRTUAL_SINK"
  py_helper status
}

cmd_disable() {
  local status_json prev_sink fallback_sink restore_sink
  status_json="$(py_helper status)"
  prev_sink="$(printf '%s' "$status_json" | jq -r '.previousDefaultSink')"
  fallback_sink="$(printf '%s' "$status_json" | jq -r '.leftSink // (.sinks[0].name // "")')"

  restore_sink=""
  if [[ -n "$prev_sink" ]] && pactl list short sinks 2>/dev/null | awk '{print $2}' | grep -Fxq "$prev_sink"; then
    restore_sink="$prev_sink"
  elif [[ -n "$fallback_sink" ]] && pactl list short sinks 2>/dev/null | awk '{print $2}' | grep -Fxq "$fallback_sink"; then
    restore_sink="$fallback_sink"
  fi

  stop_loopbacks

  if [[ -n "$restore_sink" ]]; then
    pactl set-default-sink "$restore_sink" >/dev/null 2>&1 || true
    move_streams_to "$restore_sink"
  fi

  local mod_id
  while IFS= read -r mod_id; do
    [[ -n "$mod_id" ]] && pactl unload-module "$mod_id" >/dev/null 2>&1 || true
  done < <(py_helper find-virtual-modules)

  py_helper status
}

ensure_test_wav() {
  local side="$1"
  local out_wav="$RUNTIME_DIR/test-${side}.wav"
  if [[ -s "$out_wav" ]]; then
    printf '%s\n' "$out_wav"
    return 0
  fi

  local src_oga=""
  if [[ "$side" == "left" && -f /usr/share/sounds/freedesktop/stereo/audio-channel-front-left.oga ]]; then
    src_oga="/usr/share/sounds/freedesktop/stereo/audio-channel-front-left.oga"
  elif [[ "$side" == "right" && -f /usr/share/sounds/freedesktop/stereo/audio-channel-front-right.oga ]]; then
    src_oga="/usr/share/sounds/freedesktop/stereo/audio-channel-front-right.oga"
  fi

  if [[ -n "$src_oga" ]] && command -v ffmpeg >/dev/null 2>&1; then
    if [[ "$side" == "left" ]]; then
      ffmpeg -v error -y -i "$src_oga" -af "pan=stereo|c0=c0|c1=0*c0" -ar 48000 -f wav "$out_wav"
    else
      ffmpeg -v error -y -i "$src_oga" -af "pan=stereo|c0=0*c0|c1=c0" -ar 48000 -f wav "$out_wav"
    fi
  else
    python3 - "$side" "$out_wav" <<'PYEOF'
import math, struct, sys, wave
side, path = sys.argv[1], sys.argv[2]
rate = 48000
freq = 440.0 if side == "left" else 554.37
dur = 0.55
with wave.open(path, "w") as w:
    w.setnchannels(2)
    w.setsampwidth(2)
    w.setframerate(rate)
    frames = []
    n = int(rate * dur)
    for i in range(n):
        t = i / rate
        env = min(1.0, i / (rate * 0.02)) * min(1.0, (n - i) / (rate * 0.08))
        val = int(22000 * env * math.sin(2.0 * math.pi * freq * t))
        if side == "left":
            frames.append(struct.pack("<hh", val, 0))
        else:
            frames.append(struct.pack("<hh", 0, val))
    w.writeframes(b"".join(frames))
PYEOF
  fi
  printf '%s\n' "$out_wav"
}

play_side() {
  local side="$1" active="$2" left_sink="$3" right_sink="$4"
  local wav
  wav="$(ensure_test_wav "$side")"
  if [[ "$active" == "true" ]]; then
    # Test through the real Dual Stereo virtual sink!
    pw-play --target="$VIRTUAL_SINK" "$wav" >/dev/null 2>&1 || true
  else
    # Preview directly on the chosen physical speaker so user can identify L vs R
    local target="$left_sink"
    [[ "$side" == "right" ]] && target="$right_sink"
    if valid_sink_name "$target"; then
      local mono_wav="$RUNTIME_DIR/test-direct-${side}.wav"
      if [[ ! -s "$mono_wav" ]] && command -v ffmpeg >/dev/null 2>&1; then
        local src_oga="/usr/share/sounds/freedesktop/stereo/audio-channel-front-${side}.oga"
        if [[ -f "$src_oga" ]]; then
          ffmpeg -v error -y -i "$src_oga" -af "pan=stereo|c0=c0|c1=c0" -ar 48000 -f wav "$mono_wav"
        fi
      fi
      if [[ -s "$mono_wav" ]]; then
        pw-play --target="$target" "$mono_wav" >/dev/null 2>&1 || true
      else
        pw-play --target="$target" "$wav" >/dev/null 2>&1 || true
      fi
    fi
  fi
}

cmd_test() {
  local side="${1:-both}"
  local status_json active left_sink right_sink
  status_json="$(py_helper status)"
  active="$(printf '%s' "$status_json" | jq -r '.active')"
  left_sink="$(printf '%s' "$status_json" | jq -r '.leftSink')"
  right_sink="$(printf '%s' "$status_json" | jq -r '.rightSink')"

  case "$side" in
    left)
      play_side left "$active" "$left_sink" "$right_sink"
      ;;
    right)
      play_side right "$active" "$left_sink" "$right_sink"
      ;;
    both)
      play_side left "$active" "$left_sink" "$right_sink"
      sleep 0.25
      play_side right "$active" "$left_sink" "$right_sink"
      ;;
    *)
      echo "Unknown test side: $side" >&2
      return 1
      ;;
  esac
}

case "${1:-status}" in
  status)
    py_helper status
    ;;
  enable)
    cmd_enable
    ;;
  disable)
    cmd_disable
    ;;
  toggle)
    if [[ "$(py_helper status | jq -r '.active')" == "true" ]]; then
      cmd_disable
    else
      cmd_enable
    fi
    ;;
  swap)
    active="$(py_helper status | jq -r '.active')"
    py_helper set swap >/dev/null
    if [[ "$active" == "true" ]]; then
      start_loopbacks
    fi
    py_helper status
    ;;
  set-left)
    target="${2:-}"
    valid_sink_name "$target" || { echo "Invalid sink name" >&2; exit 1; }
    active="$(py_helper status | jq -r '.active')"
    py_helper set leftSink "$target" >/dev/null
    if [[ "$active" == "true" ]]; then
      start_loopbacks
    fi
    py_helper status
    ;;
  set-right)
    target="${2:-}"
    valid_sink_name "$target" || { echo "Invalid sink name" >&2; exit 1; }
    active="$(py_helper status | jq -r '.active')"
    py_helper set rightSink "$target" >/dev/null
    if [[ "$active" == "true" ]]; then
      start_loopbacks
    fi
    py_helper status
    ;;
  set-mono)
    val="${2:-true}"
    active="$(py_helper status | jq -r '.active')"
    py_helper set monoPerSpeaker "$val" >/dev/null
    if [[ "$active" == "true" ]]; then
      start_loopbacks
    fi
    py_helper status
    ;;
  set-delay)
    target="${2:-none}"
    ms="${3:-0}"
    [[ "$ms" =~ ^[0-9]+$ ]] || { echo "Invalid delay ms" >&2; exit 1; }
    active="$(py_helper status | jq -r '.active')"
    py_helper set delay "$target" "$ms" >/dev/null
    if [[ "$active" == "true" ]]; then
      start_loopbacks
    fi
    py_helper status
    ;;
  set-volume)
    which_sink="${2:-master}"
    vol="${3:-100}"
    [[ "$vol" =~ ^[0-9]+$ ]] || { echo "Invalid volume" >&2; exit 1; }
    if (( vol > 150 )); then vol=150; fi
    status_json="$(py_helper status)"
    sink=""
    case "$which_sink" in
      master) sink="$VIRTUAL_SINK" ;;
      left) sink="$(printf '%s' "$status_json" | jq -r '.leftSink')" ;;
      right) sink="$(printf '%s' "$status_json" | jq -r '.rightSink')" ;;
      *) echo "Invalid volume target" >&2; exit 1 ;;
    esac
    if valid_sink_name "$sink"; then
      pactl set-sink-volume "$sink" "${vol}%" >/dev/null 2>&1 || true
    fi
    py_helper status
    ;;
  test)
    cmd_test "${2:-both}"
    ;;
  *)
    echo "Usage: $0 {status|enable|disable|toggle|swap|set-left|set-right|set-mono|set-delay|set-volume|test}" >&2
    exit 1
    ;;
esac
