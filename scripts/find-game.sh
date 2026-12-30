#!/usr/bin/env bash
# find-game.sh —— 定位 Linux/SteamOS 上的游戏安装目录与真实 exe，采集 PE 位数、已有注入文件与反作弊痕迹，输出 game.json。
#
# 用途：Skill Phase 2「游戏画像」（Linux/SteamOS 目标机），产物 game.json；与 scripts/find-game.ps1 同构，
#       另含 Linux 字段 candidates[].protonPrefix（Steam 前缀存在时才写）。
# 运行环境：bash + coreutils；JSON 读写优先 jq，无 jq 回落 python3，两者都无 → 提示并 exit 2。不要求 root。
#
# 参数：
#   -n, --game-name NAME   游戏名（模糊匹配：Steam appmanifest 的 name/installdir、Heroic/GOG 目录名、Lutris 配置的 name）。
#   -a, --app-id APPID     商店 AppId（给出时 Steam 优先按 AppId 精确匹配）。
#   -s, --store STORE      商店范围：steam / epic / gog / gamepass / any（默认 any）。
#   -o, --out FILE         输出 JSON 路径，默认 game.json（相对当前目录）。
#   --what-if              只打印将写入的内容，不写文件。
#   -h, --help             显示帮助。
#
# 退出码：
#   0 = 正常完成且至少找到 1 个候选
#   2 = 正常完成但未找到任何候选（仍写出空数组 + notes 说明）
#   1 = 执行失败（参数非法、写出失败等）
#   2 = 同样用于缺少 jq 与 python3（无法读写 JSON）
#
# 来源（只检查标准记录位置，不扫描整块磁盘）：
#   - Steam 库：~/.local/share/Steam、~/.steam/steam、~/.steam/root、~/.steam/debian-installation、
#               Flatpak ~/.var/app/com.valvesoftware.Steam/data/Steam 下的 steamapps/libraryfolders.vdf 与 appmanifest_*.acf
#   - Heroic / GOG / Lutris 常见目录（次级来源，拿不到就跳过并记 notes）
#
# 说明：
#   找不到就返回空 candidates + notes，不猜测安装目录。
#   不修改任何 Steam / 启动器配置。
set -euo pipefail

usage() {
  cat <<'EOF'
用法: find-game.sh [-n NAME] [-a APPID] [-s STORE] [-o OUT] [--what-if]

定位游戏安装目录与真实 exe，输出 game.json（与 find-game.ps1 同构，另含 protonPrefix）。
只检查 Steam 库与 Heroic/GOG/Lutris 常见记录位置；不扫描整块磁盘，不猜路径。

选项:
  -n, --game-name NAME   游戏名（模糊匹配）
  -a, --app-id APPID     商店 AppId（Steam 精确匹配）
  -s, --store STORE      steam / epic / gog / gamepass / any（默认 any）
  -o, --out FILE         输出 JSON 路径，默认 game.json
  --what-if              只打印将写入的内容，不写文件
  -h, --help             显示本帮助

退出码: 0 找到候选 / 2 未找到（仍写空 candidates + notes）或缺少 jq/python3 / 1 失败
EOF
}

GAME_NAME=""
APP_ID=""
STORE="any"
OUT="game.json"
WHAT_IF=0

while [ $# -gt 0 ]; do
  case "$1" in
    -n|--game-name)
      [ $# -ge 2 ] || { echo "[错误] $1 缺少参数" >&2; exit 1; }
      GAME_NAME="$2"; shift 2 ;;
    -a|--app-id)
      [ $# -ge 2 ] || { echo "[错误] $1 缺少参数" >&2; exit 1; }
      APP_ID="$2"; shift 2 ;;
    -s|--store)
      [ $# -ge 2 ] || { echo "[错误] $1 缺少参数" >&2; exit 1; }
      STORE="$2"; shift 2 ;;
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

case "$STORE" in
  steam|epic|gog|gamepass|any) ;;
  *) echo "[错误] -s/--store 非法: '$STORE'（允许值: steam, epic, gog, gamepass, any）" >&2; exit 1 ;;
esac

if [ -z "$GAME_NAME" ] && [ -z "$APP_ID" ]; then
  echo "[错误] 至少需要提供 -n/--game-name 或 -a/--app-id 之一。" >&2
  exit 1
fi

TMPDIR_WORK=$(mktemp -d "${TMPDIR:-/tmp}/find-game-sh.XXXXXX") || { echo "[错误] 无法创建临时目录" >&2; exit 1; }
cleanup() { rm -rf -- "$TMPDIR_WORK"; }
trap cleanup EXIT

NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)

NOTE_LIST=()
add_note() { [ -n "${1:-}" ] && NOTE_LIST+=("$1"); }

CANDIDATES_JSON=()
declare -A SEEN_DIRS=()

# ---------- 通用辅助 ----------
array_contains() { # ARRAY_NAME VALUE
  local -n _arr="$1"
  local _v
  for _v in "${_arr[@]}"; do
    [ "$_v" = "$2" ] && return 0
  done
  return 1
}

rel_from_root() { # ROOT FULL
  local root="${1%/}" full="$2"
  printf '%s' "${full#"$root"/}"
}

is_excluded_exe() {
  local lname
  lname=$(lower "$1")
  case "$lname" in
    steam.exe|steamwebhelper.exe|epicgameslauncher.exe|galaxy64.exe|galaxyclient.exe|\
    beservice.exe|vgc.exe|easyanticheat.exe|easyanticheat_eos_setup.exe|\
    start_protected_game.exe|dxsetup.exe|vcredist_x86.exe|vcredist_x64.exe)
      return 0 ;;
    *launcher*|unins*|*prereq*|vcredist*|*crashhandler*|*crashreport*|*setup*.exe)
      return 0 ;;
  esac
  return 1
}

score_exe() { # REL NAME -> stdout score
  local rel="$1" name="$2" lrel lname score=0
  lrel=$(lower "$rel")
  lname=$(lower "$name")
  case "$lrel" in
    binaries/win64/*|*/binaries/win64/*) score=$((score + 30)) ;;
  esac
  case "$lname" in
    *shipping.exe) score=$((score + 25)) ;;
  esac
  case "$lname" in
    *win64-shipping.exe) score=$((score + 10)) ;;
  esac
  case "$rel" in
    */*) ;;
    *) score=$((score + 2)) ;;
  esac
  case "$lname" in
    *game*.exe) score=$((score + 1)) ;;
  esac
  printf '%s' "$score"
}

# 读取 PE 头 Machine 字段：0x14c=32 位(x86)，0x8664=64 位(x64)，0x1c4=arm，0xaa64=arm64。
# 设置 PE_ARCH / PE_BITS / PE_MACHINE（未知时分别为 unknown / 空 / 空）。
pe_arch() {
  local f="$1"
  PE_ARCH="unknown"; PE_BITS=""; PE_MACHINE=""
  local size
  size=$(stat -c %s -- "$f" 2>/dev/null || printf '0')
  case "$size" in ''|*[!0-9]*) return 0 ;; esac
  [ "$size" -ge 64 ] || return 0
  local h
  h=$(od -An -j 60 -N 4 -tx1 -- "$f" 2>/dev/null | tr -d ' \n')
  [ "${#h}" -eq 8 ] || return 0
  local off=$(( 0x${h:6:2}${h:4:2}${h:2:2}${h:0:2} ))
  [ $((off + 6)) -le "$size" ] || return 0
  local sig
  sig=$(od -An -j "$off" -N 4 -tx1 -- "$f" 2>/dev/null | tr -d ' \n')
  [ "$sig" = "50450000" ] || return 0
  local m
  m=$(od -An -j $((off + 4)) -N 2 -tx1 -- "$f" 2>/dev/null | tr -d ' \n')
  [ "${#m}" -eq 4 ] || return 0
  local machine=$(( 0x${m:2:2}${m:0:2} ))
  PE_MACHINE=$(printf '0x%04X' "$machine")
  case "$machine" in
    332)   PE_ARCH="x86";   PE_BITS=32 ;;
    34404) PE_ARCH="x64";   PE_BITS=64 ;;
    452)   PE_ARCH="arm";   PE_BITS=32 ;;
    43620) PE_ARCH="arm64"; PE_BITS=64 ;;
  esac
  return 0
}

anticheat_kind() { # NAME_LOWER -> kind or empty
  case "$1" in
    easyanticheat|easyanticheat_eos) printf 'EasyAntiCheat' ;;
    beservice.exe) printf 'BattlEye' ;;
    vgc.exe) printf 'Riot Vanguard' ;;
    *gameguard*) printf 'GameGuard' ;;
    *anticheat*|*anti-cheat*) printf 'name-match' ;;
  esac
}

# =====================================================================
# 候选构造：扫描 exe、PE 位数、占用文件、反作弊痕迹
# =====================================================================
build_candidate() { # STORE APPID NAME INSTALL_DIR SOURCE
  local store="$1" appid="$2" name="$3" install_dir="$4" source="$5"
  local dir_key
  dir_key=$(realpath -m "$install_dir" 2>/dev/null || printf '%s' "$install_dir")
  if [ -n "${SEEN_DIRS[$dir_key]+x}" ]; then
    return 0
  fi
  SEEN_DIRS[$dir_key]=1
  install_dir="${install_dir%/}"
  [ -n "$install_dir" ] || install_dir="/"

  # ---- exe 扫描 ----
  local exe_raw="$TMPDIR_WORK/exe_raw"
  local scan_dirs_file="$TMPDIR_WORK/scan_dirs"
  : > "$exe_raw"
  : > "$scan_dirs_file"
  printf '%s\n' "$install_dir" >> "$scan_dirs_file"

  local f fname rel score
  while IFS= read -r -d '' f; do
    fname=$(basename "$f")
    if is_excluded_exe "$fname"; then
      continue
    fi
    rel=$(rel_from_root "$install_dir" "$f")
    score=$(score_exe "$rel" "$fname")
    pe_arch "$f" || true
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$score" "$rel" "$fname" "$f" "$PE_ARCH" "${PE_BITS:-}" "${PE_MACHINE:-}" >> "$exe_raw"
    local d
    d=$(dirname "$f")
    if ! grep -qxF -- "$d" "$scan_dirs_file"; then
      printf '%s\n' "$d" >> "$scan_dirs_file"
    fi
  done < <(find "$install_dir" -type f -iname '*.exe' -print0 2>/dev/null)

  local exe_sorted="$TMPDIR_WORK/exe_sorted"
  sort -t $'\t' -k1,1nr -k2,2 "$exe_raw" > "$exe_sorted" || : > "$exe_sorted"

  local exes_json="[" first=1 bits_json
  local e_score e_rel e_name e_path e_arch e_bits e_machine
  while IFS=$'\t' read -r e_score e_rel e_name e_path e_arch e_bits e_machine; do
    [ -z "${e_name:-}" ] && continue
    if [ "$first" = 1 ]; then first=0; else exes_json+=","; fi
    if [ -n "${e_bits:-}" ]; then bits_json="$e_bits"; else bits_json="null"; fi
    exes_json+="{\"path\":$(json_quote "$e_path"),\"relativePath\":$(json_quote "$e_rel"),\"name\":$(json_quote "$e_name"),\"arch\":$(json_quote "$e_arch"),\"bits\":$bits_json,\"machine\":$(json_quote_or_null "$e_machine"),\"score\":${e_score:-0}}"
  done < "$exe_sorted"
  exes_json+="]"

  # ---- 占用文件（已知注入/配置文件名） ----
  local known_files=(dxgi.dll version.dll winmm.dll dinput8.dll d3d11.dll d3d12.dll dsound.dll \
                     binkw64.dll bink2w64.dll OptiScaler.asi dxgi.ini ReShade.ini)
  local known_dirs=(reshade-shaders plugins MFG-Unlocker)
  local occupied_json="[" first_o=1
  declare -A occ_seen=()
  local base hit orel kf kd
  while IFS= read -r base; do
    [ -n "${base:-}" ] || continue
    [ -d "$base" ] || continue
    for kf in "${known_files[@]}"; do
      hit=$(find "$base" -maxdepth 1 -type f -iname "$kf" -print -quit 2>/dev/null || true)
      [ -n "$hit" ] || continue
      orel=$(rel_from_root "$install_dir" "$hit")
      if [ -z "${occ_seen[$orel]+x}" ]; then
        occ_seen[$orel]=1
        if [ "$first_o" = 1 ]; then first_o=0; else occupied_json+=","; fi
        occupied_json+="{\"type\":\"file\",\"path\":$(json_quote "$orel"),\"kind\":\"inject-or-config\"}"
      fi
    done
    for kd in "${known_dirs[@]}"; do
      hit=$(find "$base" -maxdepth 1 -type d -iname "$kd" -print -quit 2>/dev/null || true)
      [ -n "$hit" ] || continue
      orel=$(rel_from_root "$install_dir" "$hit")
      if [ -z "${occ_seen[$orel]+x}" ]; then
        occ_seen[$orel]=1
        if [ "$first_o" = 1 ]; then first_o=0; else occupied_json+=","; fi
        occupied_json+="{\"type\":\"directory\",\"path\":$(json_quote "$orel"),\"kind\":\"inject-or-config\"}"
      fi
    done
    while IFS= read -r -d '' hit; do
      orel=$(rel_from_root "$install_dir" "$hit")
      if [ -z "${occ_seen[$orel]+x}" ]; then
        occ_seen[$orel]=1
        if [ "$first_o" = 1 ]; then first_o=0; else occupied_json+=","; fi
        occupied_json+="{\"type\":\"file\",\"path\":$(json_quote "$orel"),\"kind\":\"rtx-log\"}"
      fi
    done < <(find "$base" -maxdepth 1 -type f -iname 'RTXMFG-*.log' -print0 2>/dev/null)
  done < "$scan_dirs_file"
  occupied_json+="]"

  # ---- 反作弊痕迹（递归 3 层） ----
  local anticheat_json="[" first_a=1
  declare -A ac_seen=()
  local entry ename lname kind etype parent pname arel
  while IFS= read -r -d '' entry; do
    ename=$(basename "$entry")
    lname=$(lower "$ename")
    kind=$(anticheat_kind "$lname")
    [ -n "$kind" ] || continue
    etype="file"; [ -d "$entry" ] && etype="directory"
    parent=$(dirname "$entry")
    pname=$(lower "$(basename "$parent")")
    if [ "$etype" = "file" ]; then
      case "$pname" in
        easyanticheat|easyanticheat_eos|*gameguard*) continue ;;
      esac
    fi
    arel=$(rel_from_root "$install_dir" "$entry")
    if [ -z "${ac_seen[$arel]+x}" ]; then
      ac_seen[$arel]=1
      if [ "$first_a" = 1 ]; then first_a=0; else anticheat_json+=","; fi
      anticheat_json+="{\"type\":\"$etype\",\"path\":$(json_quote "$arel"),\"kind\":$(json_quote "$kind")}"
    fi
  done < <(find "$install_dir" -maxdepth 4 \( -type d -o -type f \) -print0 2>/dev/null)
  anticheat_json+="]"

  # ---- 候选 JSON ----
  local prefix_json=""
  if [ "$store" = "steam" ] && [ -n "$appid" ]; then
    local steamapps_dir prefix
    # source 是 <steamapps>/appmanifest_<appid>.acf，compatdata 与 common 同级。
    steamapps_dir=$(dirname "$source")
    prefix="$steamapps_dir/compatdata/$appid/pfx"
    if [ -d "$prefix" ]; then
      prefix_json=$(json_quote "$prefix")
    fi
  fi
  local cand
  cand=$(printf '{"store":%s,"appId":%s,"name":%s,"installDir":%s,"source":%s,"exes":%s,"occupied":%s,"antiCheat":%s' \
    "$(json_quote "$store")" \
    "$(json_quote "$appid")" \
    "$(json_quote "$name")" \
    "$(json_quote "$install_dir")" \
    "$(json_quote "$source")" \
    "$exes_json" \
    "$occupied_json" \
    "$anticheat_json")
  if [ -n "$prefix_json" ]; then
    cand+=",\"protonPrefix\":$prefix_json"
  fi
  cand+="}"
  CANDIDATES_JSON+=("$cand")
}

# =====================================================================
# Steam 库发现
# =====================================================================
STEAM_LIBS_ARR=()

discover_steam_libraries() {
  local h="${HOME:-}"
  local -a roots=()
  [ -n "$h" ] || return 0
  local cand
  for cand in \
    "$h/.local/share/Steam" \
    "$h/.steam/steam" \
    "$h/.steam/root" \
    "$h/.steam/debian-installation" \
    "$h/.var/app/com.valvesoftware.Steam/data/Steam"; do
    [ -d "$cand" ] && roots+=("$cand")
  done
  if [ "${#roots[@]}" -eq 0 ]; then
    return 0
  fi
  local r rp vdf lp lrp
  for r in "${roots[@]}"; do
    rp=$(realpath "$r" 2>/dev/null || printf '%s' "$r")
    if ! array_contains STEAM_LIBS_ARR "$rp"; then
      STEAM_LIBS_ARR+=("$rp")
    fi
    vdf="$r/steamapps/libraryfolders.vdf"
    if [ ! -f "$vdf" ]; then
      add_note "Steam：未找到 libraryfolders.vdf: $vdf"
      continue
    fi
    while IFS= read -r lp; do
      [ -n "$lp" ] || continue
      [ -d "$lp" ] || continue
      lrp=$(realpath "$lp" 2>/dev/null || printf '%s' "$lp")
      if ! array_contains STEAM_LIBS_ARR "$lrp"; then
        STEAM_LIBS_ARR+=("$lrp")
      fi
    done < <(sed -n 's/^[ \t]*"path"[ \t]*"\(.*\)"[ \t]*$/\1/p; s/^[ \t]*"[0-9][0-9]*"[ \t]*"\([^"]*\)"[ \t]*$/\1/p' "$vdf" | sed 's/\\\\/\\/g')
  done
  return 0
}

find_steam_games() {
  discover_steam_libraries
  if [ "${#STEAM_LIBS_ARR[@]}" -eq 0 ]; then
    add_note "Steam：未找到 Steam 安装目录或库路径。"
    return 0
  fi
  local lib steamapps mf mf_appid mf_name mf_dir install_dir
  local ln mn md match
  for lib in "${STEAM_LIBS_ARR[@]}"; do
    steamapps="$lib/steamapps"
    [ -d "$steamapps" ] || continue
    for mf in "$steamapps"/appmanifest_*.acf; do
      [ -f "$mf" ] || continue
      mf_appid=$(sed -n 's/.*"appid"[ \t]*"\([0-9][0-9]*\)".*/\1/p' "$mf" 2>/dev/null | head -n 1 || true)
      mf_name=$(sed -n 's/.*"name"[ \t]*"\([^"]*\)".*/\1/p' "$mf" 2>/dev/null | head -n 1 || true)
      mf_dir=$(sed -n 's/.*"installdir"[ \t]*"\([^"]*\)".*/\1/p' "$mf" 2>/dev/null | head -n 1 || true)
      [ -n "$mf_dir" ] || continue

      match=0
      if [ -n "$APP_ID" ]; then
        [ "$mf_appid" = "$APP_ID" ] && match=1
      elif [ -n "$GAME_NAME" ]; then
        ln=$(lower "$GAME_NAME")
        mn=$(lower "$mf_name")
        md=$(lower "$mf_dir")
        case "$mn" in *"$ln"*) match=1 ;; esac
        if [ "$match" = 0 ] && [ "${#mf_name}" -ge 3 ]; then
          case "$ln" in *"$mn"*) match=1 ;; esac
        fi
        if [ "$match" = 0 ]; then
          case "$md" in *"$ln"*) match=1 ;; esac
        fi
      fi
      [ "$match" = 1 ] || continue

      # Steam 的 installdir 位于 steamapps/common/<installdir>；极少数布局回退到 steamapps/<installdir>。
      install_dir="$steamapps/common/$mf_dir"
      if [ ! -d "$install_dir" ] && [ -d "$steamapps/$mf_dir" ]; then
        install_dir="$steamapps/$mf_dir"
      fi
      if [ ! -d "$install_dir" ]; then
        add_note "Steam：manifest $(basename "$mf") 命中（$mf_name）但 installdir 不存在: $install_dir"
        continue
      fi
      build_candidate "steam" "$mf_appid" "$mf_name" "$install_dir" "$mf"
    done
  done
  return 0
}

# =====================================================================
# Heroic / GOG / Lutris（次级来源）
# =====================================================================
matches_query_name() { # STRING
  local s; s=$(lower "$1")
  if [ -n "$GAME_NAME" ]; then
    local ln; ln=$(lower "$GAME_NAME")
    case "$s" in *"$ln"*) return 0 ;; esac
    return 1
  fi
  if [ -n "$APP_ID" ]; then
    local la; la=$(lower "$APP_ID")
    case "$s" in *"$la"*) return 0 ;; esac
  fi
  return 1
}

scan_heroic_dirs() {
  local h="${HOME:-}"
  [ -n "$h" ] || return 0
  local base d leaf
  # Heroic 常见安装目录（Epic 为主）
  if [ "$STORE" = "epic" ] || [ "$STORE" = "any" ]; then
    base="$h/Games/Heroic"
    if [ -d "$base" ]; then
      for d in "$base"/*; do
        [ -d "$d" ] || continue
        leaf=$(basename "$d")
        if matches_query_name "$leaf"; then
          build_candidate "epic" "" "$leaf" "$d" "$d"
        fi
      done
    else
      add_note "Heroic：未找到常见安装目录 $base，已跳过。"
    fi
  fi
  # GOG 常见安装目录
  if [ "$STORE" = "gog" ] || [ "$STORE" = "any" ]; then
    base="$h/Games/GOG Games"
    if [ -d "$base" ]; then
      for d in "$base"/*; do
        [ -d "$d" ] || continue
        leaf=$(basename "$d")
        if matches_query_name "$leaf"; then
          build_candidate "gog" "" "$leaf" "$d" "$d"
        fi
      done
    else
      add_note "GOG：未找到常见安装目录 $base，已跳过。"
    fi
  fi
  return 0
}

scan_lutris_configs() {
  [ "$STORE" = "any" ] || return 0
  local h="${HOME:-}"
  [ -n "$h" ] || return 0
  local found_dir=0 cfgdir y lp_name lp_dir leaf
  for cfgdir in "$h/.local/share/lutris/games" "$h/.config/lutris/games"; do
    [ -d "$cfgdir" ] || continue
    found_dir=1
    for y in "$cfgdir"/*.yml; do
      [ -f "$y" ] || continue
      lp_name=$(sed -n 's/^name:[[:space:]]*//p' "$y" 2>/dev/null | head -n 1 | sed "s/^[\"']//;s/[\"']\$//" || true)
      lp_dir=$(sed -n 's/^game_path:[[:space:]]*//p' "$y" 2>/dev/null | head -n 1 | sed "s/^[\"']//;s/[\"']\$//" || true)
      [ -n "$lp_dir" ] || continue
      [ -d "$lp_dir" ] || continue
      leaf=$(basename "$lp_dir")
      if matches_query_name "$lp_name" || matches_query_name "$leaf" || matches_query_name "$(basename "$y" .yml)"; then
        build_candidate "lutris" "" "${lp_name:-$leaf}" "$lp_dir" "$y"
      fi
    done
  done
  if [ "$found_dir" = 0 ]; then
    add_note "Lutris：未找到 Lutris 游戏配置目录（~/.local/share/lutris/games、~/.config/lutris/games），已跳过。"
  fi
  return 0
}

# =====================================================================
# 主流程
# =====================================================================
if [ "$STORE" = "steam" ] || [ "$STORE" = "any" ]; then
  find_steam_games
fi
if [ "$STORE" = "epic" ] || [ "$STORE" = "gog" ] || [ "$STORE" = "any" ]; then
  scan_heroic_dirs
fi
if [ "$STORE" = "any" ]; then
  scan_lutris_configs
fi
if [ "$STORE" = "gamepass" ]; then
  add_note "Game Pass：Linux/SteamOS 无原生 C:\\XboxGames 目录，已跳过。"
fi

if [ "${#CANDIDATES_JSON[@]}" -eq 0 ]; then
  add_note "未找到匹配的安装目录（GameName='$GAME_NAME', AppId='$APP_ID', Store='$STORE'）。不猜测路径；请确认游戏已安装，或手动提供安装目录。"
fi

join_objects_array() { # ARRAY_NAME -> compact JSON array
  local -n _arr="$1"
  local first=1 x
  printf '['
  for x in "${_arr[@]}"; do
    if [ "$first" = 1 ]; then first=0; else printf ','; fi
    printf '%s' "$x"
  done
  printf ']'
}

join_strings_array() { # ARRAY_NAME -> JSON string array
  local -n _arr="$1"
  local first=1 x
  printf '['
  for x in "${_arr[@]}"; do
    if [ "$first" = 1 ]; then first=0; else printf ','; fi
    printf '%s' "$(json_quote "$x")"
  done
  printf ']'
}

RESULT=$(cat <<EOF
{
  "schema": 1,
  "generatedAt": $(json_quote "$NOW"),
  "query": {
    "gameName": $(json_quote "$GAME_NAME"),
    "appId": $(json_quote "$APP_ID"),
    "store": $(json_quote "$STORE")
  },
  "candidates": $(join_objects_array CANDIDATES_JSON),
  "notes": $(join_strings_array NOTE_LIST)
}
EOF
)

case "$OUT" in
  /*) OUT_FULL="$OUT" ;;
  *) OUT_FULL="$PWD/$OUT" ;;
esac

if [ "$WHAT_IF" = 1 ]; then
  echo "[find-game] WhatIf: 跳过写入 $OUT_FULL（候选 ${#CANDIDATES_JSON[@]} 个）"
  printf '%s\n' "$RESULT"
  if [ "${#CANDIDATES_JSON[@]}" -eq 0 ]; then exit 2; fi
  exit 0
fi

OUT_DIR=$(dirname "$OUT_FULL")
if ! mkdir -p -- "$OUT_DIR"; then
  echo "[错误] 无法创建输出目录: $OUT_DIR" >&2
  exit 1
fi
if ! printf '%s\n' "$RESULT" > "$OUT_FULL"; then
  echo "[错误] 写出 game.json 失败: $OUT_FULL" >&2
  exit 1
fi
echo "[find-game] 已写入 $OUT_FULL（候选 ${#CANDIDATES_JSON[@]} 个）"

if [ "${#CANDIDATES_JSON[@]}" -eq 0 ]; then
  exit 2
fi
exit 0
