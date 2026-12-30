#!/usr/bin/env bash
# probe.sh —— 采集 Linux/SteamOS 主机画像（OS / CPU / 内存 / GPU / 显示器 / Steam / Proton），输出 probe.json。
#
# 用途：Skill Phase 1「主机画像」（Linux/SteamOS 目标机），产物 probe.json；与 scripts/probe.ps1 同构，另有 Linux 字段。
# 运行环境：bash + coreutils；JSON 读写优先 jq，无 jq 回落 python3，两者都无 → 提示并 exit 2。不要求 root。
#
# 参数：
#   -o, --out FILE   输出 JSON 路径，默认 probe.json（相对当前目录）。
#   --what-if        只校验并打印将写入的内容，不写文件。
#   -h, --help       显示帮助。
#
# 退出码：
#   0 = 成功（或 --what-if 校验通过）
#   1 = 执行失败（参数非法、无法写出 JSON 等）
#   2 = 缺少 jq 与 python3（无法读写 JSON）
#
# 输出字段：
#   schema, capturedAt, isWindows(false),
#   os{distro,version,kernel,caption,build,ubr,displayVersion},
#   cpu{name,cores,logicalProcessors,maxClockMHz},
#   memory{totalBytes,totalGB},
#   gpus[{name,driverVersion,driverDate,adapterRamBytes,pnpDeviceId,status,source}],
#   displays[{width,height,refreshRateHz,source,gpu}],
#   steam{installPath,libraryFolders,libraries},
#   proton{versions,paths},
#   steamDeck(bool),
#   warnings[]
#
# 说明：
#   采集不到的字段写 null（或空数组），原因记入 warnings；不编造任何数据。
set -euo pipefail

usage() {
  cat <<'EOF'
用法: probe.sh [-o OUT] [--what-if]

采集 Linux/SteamOS 主机画像并写出 probe.json（与 probe.ps1 同构，另含 steam/proton/steamDeck 字段）。
采集不到的字段写 null 并记入 warnings；不要求 root。

选项:
  -o, --out FILE   输出 JSON 路径，默认 probe.json（相对当前目录）
  --what-if        只打印将写入的内容，不写文件
  -h, --help       显示本帮助

退出码: 0 成功 / 1 失败 / 2 缺少 jq 与 python3
EOF
}

OUT="probe.json"
WHAT_IF=0

while [ $# -gt 0 ]; do
  case "$1" in
    -o|--out)
      [ $# -ge 2 ] || { echo "[错误] $1 缺少参数" >&2; exit 1; }
      OUT="$2"; shift 2 ;;
    --what-if) WHAT_IF=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "[错误] 未知参数: $1" >&2; usage >&2; exit 1 ;;
  esac
done

# ---------- JSON 依赖：优先 jq，回落 python3，两者都无 → exit 2 ----------
JSON_TOOL=""
if command -v jq >/dev/null 2>&1; then
  JSON_TOOL=jq
elif command -v python3 >/dev/null 2>&1; then
  JSON_TOOL=python3
else
  echo "[错误] 需要 jq 或 python3 来读写 JSON，但两者都未安装。" >&2
  echo "        安装其一后重试（Debian/Ubuntu: sudo apt-get install -y jq；Arch/SteamOS: sudo pacman -S jq），" >&2
  echo "        或改走执行通道 C：在有 jq/python3 的机器上运行本脚本并把输出贴回。" >&2
  exit 2
fi

json_quote() {
  if [ "$JSON_TOOL" = jq ]; then
    jq -Rn --arg v "$1" '$v'
  else
    python3 -c 'import json,sys; sys.stdout.write(json.dumps(sys.argv[1], ensure_ascii=False))' "$1"
  fi
}

json_quote_or_null() {
  if [ -z "${1:-}" ]; then printf 'null'; else json_quote "$1"; fi
}

lower() { printf '%s' "${1:-}" | tr 'A-Z' 'a-z'; }

trim() { printf '%s' "${1:-}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'; }

os_release_value() {
  local key="$1" line=""
  [ -r /etc/os-release ] || return 0
  line=$(grep -m1 "^${key}=" /etc/os-release 2>/dev/null || true)
  line=${line#"$key="}
  case "$line" in
    \"*\") line=${line#\"}; line=${line%\"} ;;
    \'*\') line=${line#\'}; line=${line%\'} ;;
  esac
  printf '%s' "$line"
}

TMPDIR_WORK=$(mktemp -d "${TMPDIR:-/tmp}/probe-sh.XXXXXX") || { echo "[错误] 无法创建临时目录" >&2; exit 1; }
cleanup() { rm -rf -- "$TMPDIR_WORK"; }
trap cleanup EXIT

WARNINGS_FILE="$TMPDIR_WORK/warnings"
GPUS_FILE="$TMPDIR_WORK/gpus"
DISPLAYS_FILE="$TMPDIR_WORK/displays"
: > "$WARNINGS_FILE"; : > "$GPUS_FILE"; : > "$DISPLAYS_FILE"

add_warning() {
  [ -n "${1:-}" ] && printf '%s\n' "$1" >> "$WARNINGS_FILE"
}

NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# ---------- OS ----------
OS_CAPTION=""
OS_DISTRO=""
OS_VERSION=""
OS_CODENAME=""
OS_KERNEL=""
if [ -r /etc/os-release ]; then
  OS_CAPTION=$(os_release_value PRETTY_NAME)
  OS_DISTRO=$(os_release_value ID)
  OS_VERSION=$(os_release_value VERSION_ID)
  if [ -z "$OS_VERSION" ]; then OS_VERSION=$(os_release_value VERSION); fi
  OS_CODENAME=$(os_release_value VERSION_CODENAME)
else
  add_warning "未能读取 /etc/os-release，os 字段部分写 null。"
fi
OS_KERNEL=$(uname -r 2>/dev/null || true)

# ---------- CPU ----------
CPU_NAME=""
CPU_CORES=""
CPU_LOGICAL=""
CPU_MAXMHZ=""
if [ -r /proc/cpuinfo ]; then
  CPU_NAME=$(grep -m1 '^model name' /proc/cpuinfo 2>/dev/null | sed 's/^[^:]*:[[:space:]]*//' || true)
  if [ -z "$CPU_NAME" ]; then
    CPU_NAME=$(grep -m1 '^Hardware' /proc/cpuinfo 2>/dev/null | sed 's/^[^:]*:[[:space:]]*//' || true)
  fi
  CPU_LOGICAL=$(nproc 2>/dev/null || grep -c '^processor' /proc/cpuinfo || true)
  CPU_CORES=$(awk '
    /^physical id/ { p = $4 }
    /^core id/ { c = $4; k = p ":" c; if (!(k in seen)) { seen[k] = 1; n++ } }
    END { if (n > 0) print n }
  ' /proc/cpuinfo 2>/dev/null || true)
  CPU_MAXMHZ=$(awk -F: '
    /^cpu MHz/ { v = $2 + 0; if (v > m) m = v }
    END { if (m > 0) printf "%.0f\n", m }
  ' /proc/cpuinfo 2>/dev/null || true)
  if [ -z "$CPU_NAME" ]; then
    add_warning "未能从 /proc/cpuinfo 读取 CPU 型号，cpu.name 写 null。"
  fi
else
  add_warning "未能读取 /proc/cpuinfo，cpu 字段写 null。"
fi

# ---------- 内存 ----------
MEM_TOTAL_BYTES=""
MEM_TOTAL_GB=""
if [ -r /proc/meminfo ]; then
  MT_KB=$(awk '/^MemTotal:/ { print $2; exit }' /proc/meminfo 2>/dev/null || true)
  if [ -n "$MT_KB" ]; then
    MEM_TOTAL_BYTES=$(( MT_KB * 1024 ))
    MEM_TOTAL_GB=$(awk -v b="$MEM_TOTAL_BYTES" 'BEGIN { printf "%.2f", b / 1024 / 1024 / 1024 }')
  else
    add_warning "未能从 /proc/meminfo 读取 MemTotal，memory 字段写 null。"
  fi
else
  add_warning "未能读取 /proc/meminfo，memory 字段写 null。"
fi

# ---------- GPU ----------
NVSMI_OK=0
if command -v nvidia-smi >/dev/null 2>&1; then
  NVSMI_OUT=""
  if NVSMI_OUT=$(nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv,noheader 2>/dev/null); then
    if [ -n "$NVSMI_OUT" ]; then
      NVSMI_OK=1
      while IFS=',' read -r gname gdrv gmem; do
        [ -z "${gname:-}" ] && continue
        gname=$(trim "$gname")
        gdrv=$(trim "${gdrv:-}")
        gmem=$(trim "${gmem:-}")
        mem_bytes=""
        if printf '%s' "$gmem" | grep -qi 'MiB'; then
          mnum=$(printf '%s' "$gmem" | awk '{ print $1 + 0 }')
          if [ -n "$mnum" ]; then
            mem_bytes=$(awk -v m="$mnum" 'BEGIN { printf "%.0f", m * 1024 * 1024 }')
          fi
        fi
        printf '{"name":%s,"driverVersion":%s,"driverDate":null,"adapterRamBytes":%s,"pnpDeviceId":null,"status":"detected","source":"nvidia-smi"}\n' \
          "$(json_quote_or_null "$gname")" \
          "$(json_quote_or_null "$gdrv")" \
          "${mem_bytes:-null}" >> "$GPUS_FILE"
      done <<< "$NVSMI_OUT"
    fi
  fi
fi

if command -v lspci >/dev/null 2>&1; then
  LSPCI_OUT=$(lspci -nn 2>/dev/null | grep -Ei 'VGA compatible controller|3D controller|Display controller' || true)
  if [ -n "$LSPCI_OUT" ]; then
    while IFS= read -r line; do
      [ -z "$line" ] && continue
      if [ "$NVSMI_OK" = 1 ] && printf '%s' "$line" | grep -qi 'nvidia'; then
        continue
      fi
      devdesc=$(printf '%s' "$line" | sed 's/^[^ ]* //')
      printf '{"name":%s,"driverVersion":null,"driverDate":null,"adapterRamBytes":null,"pnpDeviceId":null,"status":"detected","source":"lspci"}\n' \
        "$(json_quote_or_null "$devdesc")" >> "$GPUS_FILE"
    done <<< "$LSPCI_OUT"
  fi
fi

if [ ! -s "$GPUS_FILE" ]; then
  for devdir in /sys/class/drm/card[0-9]*/device; do
    [ -d "$devdir" ] || continue
    vendor=$(cat "$devdir/vendor" 2>/dev/null || true)
    device=$(cat "$devdir/device" 2>/dev/null || true)
    [ -z "$vendor" ] && continue
    printf '{"name":null,"driverVersion":null,"driverDate":null,"adapterRamBytes":null,"pnpDeviceId":%s,"status":"detected","source":"/sys/class/drm"}\n' \
      "$(json_quote_or_null "${vendor}:${device}")" >> "$GPUS_FILE"
  done
fi

if [ ! -s "$GPUS_FILE" ]; then
  add_warning "未能获取 GPU 信息（nvidia-smi / lspci / /sys/class/drm 均不可用），gpus 写空数组。"
fi

# ---------- 显示器 ----------
if command -v xrandr >/dev/null 2>&1 && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
  XRANDR_OUT=$(xrandr --current 2>/dev/null || true)
  if [ -n "$XRANDR_OUT" ]; then
    while read -r _o w h r; do
      [ -z "${w:-}" ] && continue
      if [ -z "${r:-}" ] || [ "$r" = "null" ]; then rjson="null"; else rjson="$r"; fi
      printf '{"width":%s,"height":%s,"refreshRateHz":%s,"source":"xrandr","gpu":null}\n' "$w" "$h" "$rjson" >> "$DISPLAYS_FILE"
    done < <(printf '%s\n' "$XRANDR_OUT" | awk '
      / connected/ { out = $1; next }
      out != "" && /\*/ {
        if (match($0, /[0-9]+x[0-9]+/)) {
          res = substr($0, RSTART, RLENGTH)
          split(res, wh, "x")
          rate = ""
          n = split($0, a, /[ \t]+/)
          for (i = 1; i <= n; i++) {
            if (a[i] ~ /\*/) {
              rate = a[i]
              gsub(/\*/, "", rate)
              gsub(/[+]/, "", rate)
              break
            }
          }
          print out, wh[1], wh[2], (rate == "" ? "null" : rate)
          out = ""
        }
      }')
  fi
fi

if [ ! -s "$DISPLAYS_FILE" ]; then
  for modesfile in /sys/class/drm/card[0-9]*-*/modes; do
    [ -r "$modesfile" ] || continue
    conn=$(cat "$(dirname "$modesfile")/status" 2>/dev/null || true)
    [ "$conn" = "connected" ] || continue
    first=$(head -n 1 "$modesfile" 2>/dev/null || true)
    case "$first" in
      [0-9]*x[0-9]*)
        w=${first%x*}
        h=${first#*x}
        printf '{"width":%s,"height":%s,"refreshRateHz":null,"source":"/sys/class/drm","gpu":null}\n' "$w" "$h" >> "$DISPLAYS_FILE"
        ;;
    esac
  done
fi

if [ ! -s "$DISPLAYS_FILE" ]; then
  add_warning "未能获取当前显示器分辨率与刷新率，字段写 null。"
  printf '{"width":null,"height":null,"refreshRateHz":null,"source":"unavailable","gpu":null}\n' >> "$DISPLAYS_FILE"
fi

# ---------- Steam ----------
HOMEDIR="${HOME:-}"
STEAM_ROOT=""
STEAM_LIBFOLDERS=""
STEAM_FLATPAK=0
STEAM_LIBS=()
if [ -n "$HOMEDIR" ]; then
  for cand in \
    "$HOMEDIR/.local/share/Steam" \
    "$HOMEDIR/.steam/steam" \
    "$HOMEDIR/.steam/root" \
    "$HOMEDIR/.steam/debian-installation" \
    "$HOMEDIR/.var/app/com.valvesoftware.Steam/data/Steam"; do
    if [ -d "$cand" ]; then
      STEAM_ROOT=$(realpath "$cand" 2>/dev/null || printf '%s' "$cand")
      case "$cand" in
        "$HOMEDIR/.var/app/com.valvesoftware.Steam"*) STEAM_FLATPAK=1 ;;
      esac
      break
    fi
  done
fi

if [ -n "$STEAM_ROOT" ]; then
  STEAM_LIBS+=("$STEAM_ROOT")
  if [ -f "$STEAM_ROOT/steamapps/libraryfolders.vdf" ]; then
    STEAM_LIBFOLDERS="$STEAM_ROOT/steamapps/libraryfolders.vdf"
    while IFS= read -r lp; do
      [ -n "$lp" ] || continue
      if [ -d "$lp" ]; then
        dup=0
        for ex in "${STEAM_LIBS[@]}"; do
          rp=$(realpath "$lp" 2>/dev/null || printf '%s' "$lp")
          [ "$ex" = "$rp" ] && { dup=1; break; }
        done
        [ "$dup" = 0 ] && STEAM_LIBS+=("$(realpath "$lp" 2>/dev/null || printf '%s' "$lp")")
      fi
    done < <(sed -n 's/^[ \t]*"path"[ \t]*"\(.*\)"[ \t]*$/\1/p; s/^[ \t]*"[0-9][0-9]*"[ \t]*"\([^"]*\)"[ \t]*$/\1/p' "$STEAM_LIBFOLDERS" | sed 's/\\\\/\\/g')
  fi
else
  add_warning "未找到 Steam 安装目录（steam 字段写 null）。"
fi

# ---------- Proton ----------
PROTON_VERSIONS_FILE="$TMPDIR_WORK/proton_versions"
PROTON_PATHS_FILE="$TMPDIR_WORK/proton_paths"
: > "$PROTON_VERSIONS_FILE"; : > "$PROTON_PATHS_FILE"
add_proton_dir() {
  local d="$1" name
  [ -d "$d" ] || return 0
  name=$(basename "$d")
  printf '%s\n' "$name" >> "$PROTON_VERSIONS_FILE"
  printf '%s\n' "$d" >> "$PROTON_PATHS_FILE"
}
if [ -n "$HOMEDIR" ]; then
  for root in \
    "$STEAM_ROOT" \
    "$HOMEDIR/.local/share/Steam" \
    "$HOMEDIR/.steam/steam" \
    "$HOMEDIR/.steam/root" \
    "$HOMEDIR/.var/app/com.valvesoftware.Steam/data/Steam"; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    # 官方 Proton 安装在 steamapps/common/Proton*
    for d in "$root/steamapps/common"/Proton*; do
      [ -d "$d" ] || continue
      add_proton_dir "$d"
    done
    # 社区工具（GE-Proton 等）在 compatibilitytools.d/*
    for d in "$root/compatibilitytools.d"/*; do
      [ -d "$d" ] || continue
      add_proton_dir "$d"
    done
  done
fi
# 去重（按版本名与路径）
PROTON_VERSIONS_SORTED=$(sort -u "$PROTON_VERSIONS_FILE" 2>/dev/null || true)
PROTON_PATHS_SORTED=$(sort -u "$PROTON_PATHS_FILE" 2>/dev/null || true)

# ---------- Steam Deck / SteamOS 启发式 ----------
STEAM_DECK=false
if [ -r /etc/os-release ] && grep -qi 'steamos' /etc/os-release 2>/dev/null; then
  STEAM_DECK=true
fi
for fn in /sys/devices/virtual/dmi/id/product_name /sys/devices/virtual/dmi/id/board_name; do
  if [ -r "$fn" ]; then
    dmi=$(cat "$fn" 2>/dev/null || true)
    case "$dmi" in
      *"Steam Deck"*|Jupiter|Galileo) STEAM_DECK=true ;;
    esac
  fi
done

# ---------- 组装 JSON ----------
json_array_from_objects() { # file of compact JSON lines
  local file="$1" first=1 line=""
  printf '['
  while IFS= read -r line || [ -n "$line" ]; do
    [ -z "$line" ] && continue
    [ "$first" = 1 ] || printf ','
    first=0
    printf '%s' "$line"
  done < "$file"
  printf ']'
}

json_array_from_lines() { # file of raw strings -> JSON string array
  local file="$1" first=1 line=""
  printf '['
  while IFS= read -r line || [ -n "$line" ]; do
    [ "$first" = 1 ] || printf ','
    first=0
    printf '%s' "$(json_quote "$line")"
  done < "$file"
  printf ']'
}

json_array_from_text() { # raw multiline text -> JSON string array
  local first=1 line=""
  printf '['
  while IFS= read -r line || [ -n "$line" ]; do
    [ -z "$line" ] && continue
    [ "$first" = 1 ] || printf ','
    first=0
    printf '%s' "$(json_quote "$line")"
  done <<< "$1"
  printf ']'
}

json_number_or_null() {
  if [ -z "${1:-}" ]; then printf 'null'; else printf '%s' "$1"; fi
}

STEAM_JSON="null"
if [ -n "$STEAM_ROOT" ]; then
  LIBS_JSON=$(printf '%s\n' "${STEAM_LIBS[@]}" | while IFS= read -r l; do [ -n "$l" ] && printf '%s\n' "$l"; done | {
    first=1
    printf '['
    while IFS= read -r line; do
      [ "$first" = 1 ] || printf ','
      first=0
      printf '%s' "$(json_quote "$line")"
    done
    printf ']'
  })
  STEAM_JSON=$(printf '{"installPath":%s,"libraryFolders":%s,"libraries":%s,"flatpak":%s}' \
    "$(json_quote_or_null "$STEAM_ROOT")" \
    "$(json_quote_or_null "$STEAM_LIBFOLDERS")" \
    "$LIBS_JSON" \
    "$([ "$STEAM_FLATPAK" = 1 ] && printf 'true' || printf 'false')")
fi

PROTON_JSON=$(printf '{"versions":%s,"paths":%s}' \
  "$(json_array_from_text "$PROTON_VERSIONS_SORTED")" \
  "$(json_array_from_text "$PROTON_PATHS_SORTED")")

RESULT=$(cat <<EOF
{
  "schema": 1,
  "capturedAt": $(json_quote "$NOW"),
  "isWindows": false,
  "os": {
    "caption": $(json_quote_or_null "$OS_CAPTION"),
    "distro": $(json_quote_or_null "$OS_DISTRO"),
    "version": $(json_quote_or_null "$OS_VERSION"),
    "kernel": $(json_quote_or_null "$OS_KERNEL"),
    "build": null,
    "ubr": null,
    "displayVersion": $(json_quote_or_null "$OS_CODENAME")
  },
  "cpu": {
    "name": $(json_quote_or_null "$CPU_NAME"),
    "cores": $(json_number_or_null "$CPU_CORES"),
    "logicalProcessors": $(json_number_or_null "$CPU_LOGICAL"),
    "maxClockMHz": $(json_number_or_null "$CPU_MAXMHZ")
  },
  "memory": {
    "totalBytes": $(json_number_or_null "$MEM_TOTAL_BYTES"),
    "totalGB": $(json_number_or_null "$MEM_TOTAL_GB")
  },
  "gpus": $(json_array_from_objects "$GPUS_FILE"),
  "displays": $(json_array_from_objects "$DISPLAYS_FILE"),
  "steam": $STEAM_JSON,
  "proton": $PROTON_JSON,
  "steamDeck": $STEAM_DECK,
  "warnings": $(json_array_from_lines "$WARNINGS_FILE")
}
EOF
)

# 计算绝对输出路径
case "$OUT" in
  /*) OUT_FULL="$OUT" ;;
  *) OUT_FULL="$PWD/$OUT" ;;
esac

if [ "$WHAT_IF" = 1 ]; then
  echo "[probe] WhatIf: 跳过写入 $OUT_FULL"
  printf '%s\n' "$RESULT"
  exit 0
fi

OUT_DIR=$(dirname "$OUT_FULL")
if ! mkdir -p -- "$OUT_DIR"; then
  echo "[错误] 无法创建输出目录: $OUT_DIR" >&2
  exit 1
fi
if ! printf '%s\n' "$RESULT" > "$OUT_FULL"; then
  echo "[错误] 写出 probe.json 失败: $OUT_FULL" >&2
  exit 1
fi
echo "[probe] 已写入 $OUT_FULL"
exit 0
