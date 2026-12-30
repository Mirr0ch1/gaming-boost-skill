#!/usr/bin/env bash
# install.sh —— 按 plan.json 事务性部署帧率插件（Linux/SteamOS），写 manifest.json。
#
# 用途：Skill Phase 6「部署」的执行器（Linux/SteamOS 目标机，对应 scripts/install.ps1）。
#       读取 plan.json，逐条执行 operations（mkdir / copy / rename / ini-set），改动前先备份到 backupDir，
#       全部成功后写 manifest.json；任何一步失败按已记录的操作逆序回滚并以非零退出码结束。
# 运行环境：bash + coreutils；JSON 读写优先 jq，无 jq 回落 python3，两者都无 → 提示并 exit 2。
#           Linux 额外约束：绝不修改 Steam 配置文件（localconfig.vdf 等）；需要的 Proton 启动项只打印并写入 manifest.notes。
#
# 参数：
#   -p, --plan PLAN         plan.json 路径（必填）。
#   -m, --manifest MANIFEST manifest.json 输出路径；省略时写到 plan.json 同目录的 manifest.json。
#                           若显式给出相对路径，则相对当前目录。
#   --what-if               只做校验并打印将执行的步骤，不修改任何文件（不备份、不写 manifest）。
#   -h, --help              显示帮助。
#
# 退出码：
#   0 = 成功（或 --what-if 校验通过）
#   1 = 执行失败（已按记录回滚）
#   2 = plan 校验 / 预检拒绝（未做任何改动）；也用于缺少 jq 与 python3
#
# plan.json 约定（共享契约，与 install.ps1 一致）：
#   stack: mfg-standalone | mfg-optiscaler-plugin | optiscaler | luma | hsf | none
#   tool:  {name, version, source, sha256}
#   game:  {exeDir}；可选透传字段 name / store / appId / exe 用于填 manifest.game
#   operations: [{op:"mkdir", path},
#                {op:"copy", from, to, sha256, [replace]},
#                {op:"rename", from, to},
#                {op:"ini-set", file, section, key, value}]
#   backupDir: 备份目录（绝对路径，或相对 plan.json 所在目录）；留空默认 plan.json 同目录下 backup
#   riskOverride: null 或对象；非 null 时必须含确认时间与说明（见下），字段原样写入 manifest
#   notes: 可选字符串，写入 manifest.notes（Linux 启动项提示会追加在后面）
#   steamLaunchOptions: 可选字符串或字符串数组（非共享契约的附加字段）：需要用户在 Steam UI 手动设置的
#                       启动项（如环境变量写法），脚本只打印并追加到 manifest.notes，不改任何 Steam 配置。
#
# riskOverride 校验（非 null 时）：
#   - 时间戳：acknowledgedAt 或 decidedAt，至少一个非空；
#   - 说明：note 或 userStatement，至少一个非空；
#   - 若 granted 存在且不为 true，拒绝执行；
#   - 校验通过后整个对象原样写入 manifest.riskOverride，不裁剪字段。
#
# 安全约束：
#   - copy / rename / mkdir / ini-set 的目标路径一律相对 game.exeDir；绝对路径、含 ':'、含 '..' 的路径一律拒绝；
#     解析后必须仍在 game.exeDir 之内（backupDir 除外）。
#   - copy 目标已存在时必须显式带 "replace": true；否则拒绝（绝不覆盖游戏或他人 mod 的 DLL）。
#   - 给了 sha256 的 copy 在预检与执行时都校验，不符立即中止。
#   - 新建的目录也以 {"action":"add", path:"相对目录"} 记录进 manifest.files，供 uninstall.sh 清理空目录。
#   - 绝不写入 Steam 配置文件。
set -euo pipefail

usage() {
  cat <<'EOF'
用法: install.sh -p PLAN [-m MANIFEST] [--what-if]

按 plan.json 事务性部署帧率插件（Linux/SteamOS），写 manifest.json。
改动前先备份；任何一步失败按记录逆序回滚并以 1 退出；预检拒绝以 2 退出。
本脚本绝不修改 Steam 配置文件；需要的 Proton 启动项只打印并写入 manifest.notes。

选项:
  -p, --plan PLAN          plan.json 路径（必填）
  -m, --manifest MANIFEST  manifest.json 输出路径（默认 plan.json 同目录的 manifest.json）
  --what-if                只校验并打印将执行的步骤，不修改任何文件
  -h, --help               显示本帮助

退出码: 0 成功或 what-if 通过 / 1 执行失败已回滚 / 2 预检拒绝或缺少 jq/python3
EOF
}

die_precheck() {
  echo "[错误] $1" >&2
  exit 2
}

PLAN_FILE=""
MANIFEST_FILE=""
WHAT_IF=0

while [ $# -gt 0 ]; do
  case "$1" in
    -p|--plan)
      [ $# -ge 2 ] || die_precheck "$1 缺少参数"
      PLAN_FILE="$2"; shift 2 ;;
    -m|--manifest)
      [ $# -ge 2 ] || die_precheck "$1 缺少参数"
      MANIFEST_FILE="$2"; shift 2 ;;
    --what-if) WHAT_IF=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die_precheck "未知参数: $1" ;;
  esac
done

[ -n "$PLAN_FILE" ] || die_precheck "缺少必填参数 -p/--plan"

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

# =====================================================================
# 通用辅助
# =====================================================================
lower() { printf '%s' "${1:-}" | tr 'A-Z' 'a-z'; }

is_blank() { [ -z "$(printf '%s' "${1:-}" | tr -d '[:space:]')" ]; }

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

json_validate() {
  local file="$1"
  if [ "$JSON_TOOL" = jq ]; then
    jq empty "$file" >/dev/null 2>&1
  else
    python3 -c 'import json,sys; json.load(open(sys.argv[1], encoding="utf-8-sig"))' "$file" >/dev/null 2>&1
  fi
}

_json_path_filter() {
  local filter=''
  local k
  for k in "$@"; do
    case "$k" in
      \[[0-9]*\]) filter+="$k" ;;
      *) filter+=".$k" ;;
    esac
  done
  [ -n "$filter" ] || filter='.'
  printf '%s' "$filter"
}

# json_get FILE PATH... -> 标量原样；对象/数组紧凑 JSON；null/缺失 -> __NULL__
json_get() {
  local file="$1"; shift
  if [ "$JSON_TOOL" = jq ]; then
    local filter
    filter=$(_json_path_filter "$@")
    jq -r "(try ($filter) catch null) as \$v | if \$v == null then \"__NULL__\" elif (\$v|type) == \"string\" or (\$v|type) == \"number\" or (\$v|type) == \"boolean\" then (\$v|tostring) else (\$v|tojson) end" "$file"
  else
    python3 - "$file" "$@" <<'PY'
import json, sys
try:
    with open(sys.argv[1], encoding='utf-8-sig') as fh:
        data = json.load(fh)
except Exception:
    print('__NULL__'); sys.exit(0)
for k in sys.argv[2:]:
    try:
        if k.startswith('[') and k.endswith(']'):
            data = data[int(k[1:-1])]
        elif isinstance(data, dict):
            data = data.get(k)
        else:
            data = None
    except Exception:
        data = None
    if data is None:
        break
if data is None:
    print('__NULL__')
elif isinstance(data, bool):
    print('true' if data else 'false')
elif isinstance(data, (dict, list)):
    print(json.dumps(data, ensure_ascii=False, separators=(',', ':')))
else:
    print(data)
PY
  fi
}

# json_kind FILE PATH... -> null / string / number / boolean / array / object
json_kind() {
  local file="$1"; shift
  if [ "$JSON_TOOL" = jq ]; then
    local filter
    filter=$(_json_path_filter "$@")
    jq -r "(try ($filter) catch null) | type" "$file"
  else
    python3 - "$file" "$@" <<'PY'
import json, sys
def kind(v):
    if v is None: return 'null'
    if isinstance(v, bool): return 'boolean'
    if isinstance(v, (int, float)): return 'number'
    if isinstance(v, str): return 'string'
    if isinstance(v, list): return 'array'
    if isinstance(v, dict): return 'object'
    return 'null'
try:
    with open(sys.argv[1], encoding='utf-8-sig') as fh:
        data = json.load(fh)
except Exception:
    print('null'); sys.exit(0)
for k in sys.argv[2:]:
    try:
        if k.startswith('[') and k.endswith(']'):
            data = data[int(k[1:-1])]
        elif isinstance(data, dict):
            data = data.get(k)
        else:
            data = None
    except Exception:
        data = None
    if data is None:
        break
print(kind(data))
PY
  fi
}

# json_raw FILE PATH... -> 该值的紧凑 JSON（缺失/null 输出 null）
json_raw() {
  local file="$1"; shift
  if [ "$JSON_TOOL" = jq ]; then
    local filter
    filter=$(_json_path_filter "$@")
    jq -c "(try ($filter) catch null)" "$file"
  else
    python3 - "$file" "$@" <<'PY'
import json, sys
try:
    with open(sys.argv[1], encoding='utf-8-sig') as fh:
        data = json.load(fh)
except Exception:
    data = None
for k in sys.argv[2:]:
    try:
        if k.startswith('[') and k.endswith(']'):
            data = data[int(k[1:-1])]
        elif isinstance(data, dict):
            data = data.get(k)
        else:
            data = None
    except Exception:
        data = None
    if data is None:
        break
print(json.dumps(data, ensure_ascii=False, separators=(',', ':')))
PY
  fi
}

# json_len FILE PATH... -> 数组长度（非数组/缺失为 0）
json_len() {
  local file="$1"; shift
  if [ "$JSON_TOOL" = jq ]; then
    local filter
    filter=$(_json_path_filter "$@")
    jq -r "(try ($filter) catch null) as \$v | if (\$v | type) == \"array\" then (\$v | length) else 0 end" "$file"
  else
    python3 - "$file" "$@" <<'PY'
import json, sys
try:
    with open(sys.argv[1], encoding='utf-8-sig') as fh:
        data = json.load(fh)
except Exception:
    data = None
for k in sys.argv[2:]:
    try:
        if k.startswith('[') and k.endswith(']'):
            data = data[int(k[1:-1])]
        elif isinstance(data, dict):
            data = data.get(k)
        else:
            data = None
    except Exception:
        data = None
    if data is None:
        break
print(len(data) if isinstance(data, list) else 0)
PY
  fi
}

array_contains() { # ARRAY_NAME VALUE
  local -n _arr="$1"
  local _v
  for _v in "${_arr[@]}"; do
    [ "$_v" = "$2" ] && return 0
  done
  return 1
}

# 把元素为紧凑 JSON 的数组拼接成 JSON 数组
join_json_array() { # ARRAY_NAME
  local -n _arr="$1"
  local first=1 x
  printf '['
  for x in "${_arr[@]}"; do
    if [ "$first" = 1 ]; then first=0; else printf ','; fi
    printf '%s' "$x"
  done
  printf ']'
}

has_dotdot_segment() {
  local p="$1" seg
  local -a parts=()
  IFS='/' read -ra parts <<< "$p" || true
  for seg in "${parts[@]}"; do
    [ "$seg" = ".." ] && return 0
  done
  return 1
}

rel_from_root() { # ROOT FULL
  local root="${1%/}" full="$2"
  if [ -z "$root" ]; then root="/"; fi
  if [ "$root" = "/" ]; then
    printf '%s' "${full#/}"
  else
    printf '%s' "${full#"$root"/}"
  fi
}

# 解析相对 game.exeDir 的路径为绝对路径；拒绝绝对路径、':'、'..'、越界。
# 成功设置 RESOLVED_PATH 返回 0；失败设置 RESOLVE_ERR 返回 1。
resolve_game_rel() { # ROOT REL LABEL
  local root="${1%/}" rel="$2" label="$3"
  RESOLVE_ERR=""
  [ -n "$root" ] || root="/"
  if is_blank "$rel"; then RESOLVE_ERR="$label 路径为空"; return 1; fi
  case "$rel" in
    /*) RESOLVE_ERR="$label 必须是相对 game.exeDir 的路径，拒绝绝对路径: $rel"; return 1 ;;
    *:*) RESOLVE_ERR="$label 含非法字符 ':': $rel"; return 1 ;;
  esac
  if has_dotdot_segment "$rel"; then RESOLVE_ERR="$label 含路径穿越 '..'，拒绝: $rel"; return 1; fi
  local clean="$rel"
  while [ "${clean%/}" != "$clean" ]; do clean="${clean%/}"; done
  if [ -z "$clean" ]; then RESOLVE_ERR="$label 路径无效: $rel"; return 1; fi
  local full
  if [ "$root" = "/" ]; then
    full=$(realpath -m "/$clean") || { RESOLVE_ERR="$label 无法解析路径: $rel"; return 1; }
  else
    full=$(realpath -m "$root/$clean") || { RESOLVE_ERR="$label 无法解析路径: $rel"; return 1; }
  fi
  if [ "$full" = "$root" ]; then RESOLVE_ERR="$label 不能指向 game.exeDir 本身: $rel"; return 1; fi
  if [ "$root" = "/" ]; then
    case "$full" in
      /*) ;;
      *) RESOLVE_ERR="$label 解析后越出 game.exeDir，拒绝: $rel"; return 1 ;;
    esac
  else
    case "$full" in
      "$root"/*) ;;
      *) RESOLVE_ERR="$label 解析后越出 game.exeDir，拒绝: $rel"; return 1 ;;
    esac
  fi
  RESOLVED_PATH="$full"
  return 0
}

# 解析 plan 中的绝对路径 / 相对 plan.json 目录的路径（用于 copy.from 与 backupDir）。
resolve_plan_rel() { # PATH
  local p="$1"
  case "$p" in
    /*) realpath -m "$p" ;;
    *) realpath -m "$PLAN_DIR/$p" ;;
  esac
}

# =====================================================================
# ini 读写（保持原换行风格与 UTF-8 BOM）
# =====================================================================
# 设置 ini 的 [Section] Key=Value；设置 INI_EXISTED (0/1) 与 INI_OLDVALUE（原键不存在时为空）。
ini_set_file() { # FILE SECTION KEY VALUE
  local file="$1" section="$2" key="$3" value="$4"
  INI_EXISTED=0
  INI_OLDVALUE=""
  [ -f "$file" ] || return 1
  local tmp rep
  tmp=$(mktemp "${TMPDIR:-/tmp}/install-ini.XXXXXX") || return 1
  rep=$(mktemp "${TMPDIR:-/tmp}/install-rep.XXXXXX") || { rm -f -- "$tmp"; return 1; }
  local bom=0 skip=0 crlf=0 head3
  head3=$(od -An -N3 -tx1 -- "$file" 2>/dev/null | tr -d ' \n') || head3=""
  if [ "$head3" = "efbbbf" ]; then bom=1; skip=3; fi
  if grep -q $'\r$' -- "$file" 2>/dev/null; then crlf=1; fi
  if [ "$bom" = 1 ]; then
    if ! printf '\xEF\xBB\xBF' > "$tmp"; then rm -f -- "$tmp" "$rep"; return 1; fi
  else
    if ! : > "$tmp"; then rm -f -- "$tmp" "$rep"; return 1; fi
  fi
  if ! tail -c +$((skip + 1)) -- "$file" 2>/dev/null | awk -v section="$section" -v key="$key" -v value="$value" -v crlf="$crlf" -v report="$rep" '
    BEGIN { n = 0 }
    {
      line = $0
      sub(/\r$/, "", line)
      lines[++n] = line
    }
    function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
    END {
      secL = tolower(section)
      keyL = tolower(key)
      headerIdx = 0
      endIdx = n
      for (i = 1; i <= n; i++) {
        t = trim(lines[i])
        if (t ~ /^\[.*\]$/ && length(t) >= 3) {
          if (headerIdx > 0) { endIdx = i - 1; break }
          h = trim(substr(t, 2, length(t) - 2))
          if (tolower(h) == secL) headerIdx = i
        }
      }
      found = 0
      old = ""
      if (headerIdx > 0) {
        for (i = headerIdx + 1; i <= endIdx; i++) {
          t = lines[i]
          eq = index(t, "=")
          if (eq > 0) {
            kp = trim(substr(t, 1, eq - 1))
            if (tolower(kp) == keyL) {
              found = i
              old = trim(substr(t, eq + 1))
              break
            }
          }
        }
      }
      outN = 0
      existed = 0
      if (found > 0) {
        for (i = 1; i <= n; i++) {
          if (i == found) out[++outN] = key "=" value
          else out[++outN] = lines[i]
        }
        existed = 1
      } else if (headerIdx > 0) {
        insertAt = headerIdx
        for (i = headerIdx + 1; i <= endIdx; i++) {
          if (trim(lines[i]) != "") insertAt = i
        }
        for (i = 1; i <= n; i++) {
          out[++outN] = lines[i]
          if (i == insertAt) out[++outN] = key "=" value
        }
      } else {
        for (i = 1; i <= n; i++) out[++outN] = lines[i]
        if (n > 0 && trim(lines[n]) != "") out[++outN] = ""
        out[++outN] = "[" section "]"
        out[++outN] = key "=" value
      }
      nl = (crlf + 0) ? "\r\n" : "\n"
      for (i = 1; i <= outN; i++) printf "%s%s", out[i], nl
      print existed > report
      print old > report
    }
  ' >> "$tmp"; then
    rm -f -- "$tmp" "$rep"
    return 1
  fi
  INI_EXISTED=$(sed -n '1p' "$rep" 2>/dev/null || printf '0')
  INI_OLDVALUE=$(sed -n '2p' "$rep" 2>/dev/null || true)
  [ "$INI_EXISTED" = "1" ] || INI_EXISTED=0
  if ! cat -- "$tmp" > "$file"; then
    rm -f -- "$tmp" "$rep"
    return 1
  fi
  rm -f -- "$tmp" "$rep"
  return 0
}

# =====================================================================
# 主机信息（plan.host 缺失时自动采集）
# =====================================================================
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

detect_host_os() {
  local pretty distro ver kernel out
  pretty=$(os_release_value PRETTY_NAME)
  distro=$(os_release_value ID)
  ver=$(os_release_value VERSION_ID)
  kernel=$(uname -r 2>/dev/null || true)
  if [ -n "$pretty" ]; then out="$pretty"; else out="$distro"; fi
  [ -n "$ver" ] && out="$out $ver"
  [ -n "$kernel" ] && out="$out (kernel $kernel)"
  printf '%s' "$out"
}

detect_host_gpu() {
  local -a names=()
  local n nv lines l
  if command -v nvidia-smi >/dev/null 2>&1; then
    nv=$(nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null || true)
    while IFS= read -r n; do
      [ -z "$n" ] && continue
      names+=("$(printf '%s' "$n" | sed 's/^[ \t]*//;s/[ \t]*$//')")
    done <<< "$nv"
  fi
  if command -v lspci >/dev/null 2>&1; then
    lines=$(lspci -nn 2>/dev/null | grep -Ei 'VGA compatible controller|3D controller|Display controller' || true)
    while IFS= read -r l; do
      [ -z "$l" ] && continue
      if [ "${#names[@]}" -gt 0 ] && printf '%s' "$l" | grep -qi 'nvidia'; then
        continue
      fi
      names+=("$(printf '%s' "$l" | sed 's/^[^ ]* //')")
    done <<< "$lines"
  fi
  local out="" name
  for name in "${names[@]}"; do
    if [ -n "$out" ]; then out="$out; $name"; else out="$name"; fi
  done
  printf '%s' "$out"
}

detect_host_driver() {
  local drv=""
  if command -v nvidia-smi >/dev/null 2>&1; then
    drv=$(nvidia-smi --query-gpu=driver_version --format=csv,noheader 2>/dev/null \
      | sed 's/^[ \t]*//;s/[ \t]*$//' \
      | awk 'NF { if (seen[$0]++) next; if (out != "") out = out "; "; out = out $0 } END { print out }' || true)
  fi
  if [ -z "$drv" ] && command -v lspci >/dev/null 2>&1; then
    drv=$(lspci -k 2>/dev/null | sed -n 's/^[ \t]*Kernel driver in use:[ \t]*//p' \
      | awk 'NF { if (seen[$0]++) next; if (out != "") out = out "; "; out = out $0 } END { print out }' || true)
  fi
  printf '%s' "$drv"
}

find_default_exe() {
  local root="$1" best="" bestscore=-1
  local f name lname rel lrel score
  while IFS= read -r -d '' f; do
    name=$(basename "$f")
    lname=$(lower "$name")
    case "$lname" in
      steam.exe|epicgameslauncher.exe|galaxy64.exe|*launcher*) continue ;;
    esac
    rel=$(rel_from_root "$root" "$f")
    lrel=$(lower "$rel")
    score=0
    case "$lrel" in
      binaries/win64/*|*/binaries/win64/*) score=$((score + 30)) ;;
    esac
    case "$lname" in
      *shipping.exe) score=$((score + 25)) ;;
    esac
    case "$rel" in
      */*) ;;
      *) score=$((score + 2)) ;;
    esac
    if [ "$score" -gt "$bestscore" ]; then
      bestscore=$score
      best="$f"
    fi
  done < <(find "$root" -type f -iname '*.exe' -print0 2>/dev/null)
  printf '%s' "$best"
}

# =====================================================================
# 1. 读取 plan.json
# =====================================================================
[ -f "$PLAN_FILE" ] || die_precheck "plan 文件不存在: $PLAN_FILE"
PLAN_FULL=$(realpath -m "$PLAN_FILE") || die_precheck "无法解析 plan 文件路径: $PLAN_FILE"
PLAN_DIR=$(dirname "$PLAN_FULL")

json_validate "$PLAN_FULL" || die_precheck "plan.json 不是有效 JSON: $PLAN_FULL"
if [ "$(json_kind "$PLAN_FULL")" != "object" ]; then
  die_precheck "plan.json 内容不是 JSON 对象"
fi

if [ -z "$MANIFEST_FILE" ]; then
  MANIFEST_FULL="$PLAN_DIR/manifest.json"
else
  case "$MANIFEST_FILE" in
    /*) MANIFEST_FULL="$MANIFEST_FILE" ;;
    *) MANIFEST_FULL="$PWD/$MANIFEST_FILE" ;;
  esac
fi
MANIFEST_FULL=$(realpath -m "$MANIFEST_FULL")

# =====================================================================
# 2. 校验 plan 字段（任何不符 → 退出码 2，未做任何改动）
# =====================================================================
STACK=$(json_get "$PLAN_FULL" stack)
case "$STACK" in
  mfg-standalone|mfg-optiscaler-plugin|optiscaler|luma|hsf|none) ;;
  *) die_precheck "plan.stack 非法: '$STACK'（允许值: mfg-standalone, mfg-optiscaler-plugin, optiscaler, luma, hsf, none）" ;;
esac

[ "$(json_kind "$PLAN_FULL" tool)" = "object" ] || die_precheck "plan.tool 缺失"
TOOL_NAME=$(json_get "$PLAN_FULL" tool name); [ "$TOOL_NAME" = "__NULL__" ] && TOOL_NAME=""
TOOL_VERSION=$(json_get "$PLAN_FULL" tool version); [ "$TOOL_VERSION" = "__NULL__" ] && TOOL_VERSION=""
TOOL_SOURCE=$(json_get "$PLAN_FULL" tool source); [ "$TOOL_SOURCE" = "__NULL__" ] && TOOL_SOURCE=""
TOOL_SHA=$(json_get "$PLAN_FULL" tool sha256); [ "$TOOL_SHA" = "__NULL__" ] && TOOL_SHA=""
if is_blank "$TOOL_NAME" || is_blank "$TOOL_VERSION" || is_blank "$TOOL_SOURCE"; then
  die_precheck "plan.tool 必须包含非空的 name / version / source"
fi

[ "$(json_kind "$PLAN_FULL" game)" = "object" ] || die_precheck "plan.game 缺失"
EXE_DIR_RAW=$(json_get "$PLAN_FULL" game exeDir)
[ "$EXE_DIR_RAW" = "__NULL__" ] && EXE_DIR_RAW=""
if is_blank "$EXE_DIR_RAW"; then
  die_precheck "plan.game.exeDir 缺失或为空"
fi
if [ ! -d "$EXE_DIR_RAW" ]; then
  die_precheck "plan.game.exeDir 不存在或不是目录: $EXE_DIR_RAW"
fi
EXE_DIR=$(realpath "$EXE_DIR_RAW") || die_precheck "无法解析 plan.game.exeDir: $EXE_DIR_RAW"
if [ "$EXE_DIR" = "/" ]; then
  die_precheck "plan.game.exeDir 不能是文件系统根目录: $EXE_DIR_RAW"
fi
EXE_DIR="${EXE_DIR%/}"

if [ -z "$(find "$EXE_DIR" -type f -iname '*.exe' -print -quit 2>/dev/null || true)" ]; then
  die_precheck "plan.game.exeDir 下没有任何 .exe 文件，拒绝部署: $EXE_DIR"
fi

# riskOverride：null 或带确认时间 + 说明的对象
RISK_KIND=$(json_kind "$PLAN_FULL" riskOverride)
if [ "$RISK_KIND" != "null" ]; then
  [ "$RISK_KIND" = "object" ] || die_precheck "plan.riskOverride 必须是 null 或对象"
  GRANTED=$(json_get "$PLAN_FULL" riskOverride granted)
  if [ "$GRANTED" != "__NULL__" ]; then
    case "$(lower "$GRANTED")" in
      true) ;;
      *) die_precheck "plan.riskOverride.granted 不为 true，用户未确认风险，拒绝部署" ;;
    esac
  fi
  ACK_AT=$(json_get "$PLAN_FULL" riskOverride acknowledgedAt)
  [ "$ACK_AT" = "__NULL__" ] && ACK_AT=""
  if is_blank "$ACK_AT"; then
    ACK_AT=$(json_get "$PLAN_FULL" riskOverride decidedAt)
    [ "$ACK_AT" = "__NULL__" ] && ACK_AT=""
  fi
  NOTE_TEXT=$(json_get "$PLAN_FULL" riskOverride note)
  [ "$NOTE_TEXT" = "__NULL__" ] && NOTE_TEXT=""
  if is_blank "$NOTE_TEXT"; then
    NOTE_TEXT=$(json_get "$PLAN_FULL" riskOverride userStatement)
    [ "$NOTE_TEXT" = "__NULL__" ] && NOTE_TEXT=""
  fi
  if is_blank "$ACK_AT" || is_blank "$NOTE_TEXT"; then
    die_precheck "plan.riskOverride 非 null 时必须包含确认时间（acknowledgedAt 或 decidedAt）与说明（note 或 userStatement）"
  fi
fi

if [ "$(json_kind "$PLAN_FULL" operations)" != "array" ]; then
  die_precheck "plan.operations 缺失或不是数组"
fi
OPS_COUNT=$(json_len "$PLAN_FULL" operations)
if [ "$STACK" = "none" ] && [ "$OPS_COUNT" -gt 0 ]; then
  die_precheck "plan.stack 为 none 时不应包含 operations"
fi

# backupDir
BACKUP_RAW=$(json_get "$PLAN_FULL" backupDir)
[ "$BACKUP_RAW" = "__NULL__" ] && BACKUP_RAW=""
if is_blank "$BACKUP_RAW"; then
  BACKUP_DIR="$PLAN_DIR/backup"
else
  case "$BACKUP_RAW" in
    /*) BACKUP_DIR="$BACKUP_RAW" ;;
    *) BACKUP_DIR="$PLAN_DIR/$BACKUP_RAW" ;;
  esac
fi
BACKUP_DIR=$(realpath -m "$BACKUP_DIR")
[ "$BACKUP_DIR" = "/" ] || BACKUP_DIR="${BACKUP_DIR%/}"
if [ "$BACKUP_DIR" = "$EXE_DIR" ]; then
  die_precheck "plan.backupDir 不能等于 game.exeDir: $BACKUP_DIR"
fi

# =====================================================================
# 3. 预检与规范化 operations（全部通过后才开始改文件）
# =====================================================================
declare -a OP_TYPE=() OP_PATH=() OP_DEST=() OP_REL=() OP_REL2=() \
                 OP_REPLACE=() OP_SHA=() OP_SECTION=() OP_KEY=() OP_VALUE=() OP_LABEL=()
declare -A PLANNED=()

i=0
while [ "$i" -lt "$OPS_COUNT" ]; do
  OPNAME=$(json_get "$PLAN_FULL" operations "[$i]" op)
  [ "$OPNAME" = "__NULL__" ] && OPNAME=""
  LABEL="operations[$i] ($OPNAME)"

  case "$OPNAME" in
    mkdir)
      REL=$(json_get "$PLAN_FULL" operations "[$i]" path)
      [ "$REL" = "__NULL__" ] && REL=""
      resolve_game_rel "$EXE_DIR" "$REL" "$LABEL" || die_precheck "$RESOLVE_ERR"
      FULL="$RESOLVED_PATH"
      if [ -e "$FULL" ] && [ ! -d "$FULL" ]; then
        die_precheck "$LABEL mkdir 目标位置已存在同名文件: $REL"
      fi
      RELN=$(rel_from_root "$EXE_DIR" "$FULL")
      OP_TYPE+=("mkdir"); OP_PATH+=("$FULL"); OP_DEST+=(""); OP_REL+=("$RELN"); OP_REL2+=("")
      OP_REPLACE+=("0"); OP_SHA+=(""); OP_SECTION+=(""); OP_KEY+=(""); OP_VALUE+=(""); OP_LABEL+=("$LABEL")
      ;;
    copy)
      FROM_RAW=$(json_get "$PLAN_FULL" operations "[$i]" from); [ "$FROM_RAW" = "__NULL__" ] && FROM_RAW=""
      TO_RAW=$(json_get "$PLAN_FULL" operations "[$i]" to); [ "$TO_RAW" = "__NULL__" ] && TO_RAW=""
      SHA_RAW=$(json_get "$PLAN_FULL" operations "[$i]" sha256); [ "$SHA_RAW" = "__NULL__" ] && SHA_RAW=""
      REPLACE=0
      REPLACE_KIND=$(json_kind "$PLAN_FULL" operations "[$i]" replace)
      if [ "$REPLACE_KIND" != "null" ]; then
        REPLACE_RAW=$(json_get "$PLAN_FULL" operations "[$i]" replace)
        case "$(lower "$REPLACE_RAW")" in
          true) REPLACE=1 ;;
          false) REPLACE=0 ;;
          *) die_precheck "$LABEL replace 字段必须是布尔值" ;;
        esac
      fi
      if is_blank "$FROM_RAW"; then die_precheck "$LABEL 缺少 from"; fi
      if is_blank "$TO_RAW"; then die_precheck "$LABEL 缺少 to"; fi
      FROM_FULL=$(resolve_plan_rel "$FROM_RAW") || die_precheck "$LABEL 无法解析 copy 源: $FROM_RAW"
      if [ ! -f "$FROM_FULL" ]; then
        die_precheck "$LABEL copy 源文件不存在: $FROM_FULL"
      fi
      resolve_game_rel "$EXE_DIR" "$TO_RAW" "$LABEL" || die_precheck "$RESOLVE_ERR"
      TO_FULL="$RESOLVED_PATH"
      if [ "$TO_FULL" = "$FROM_FULL" ]; then
        die_precheck "$LABEL copy 的源与目标相同: $TO_RAW"
      fi
      if [ -d "$TO_FULL" ]; then
        die_precheck "$LABEL 目标已是目录，拒绝覆盖: $TO_RAW"
      fi
      TO_REL=$(rel_from_root "$EXE_DIR" "$TO_FULL")
      if [ -n "${PLANNED[$TO_REL]+x}" ]; then
        die_precheck "$LABEL 目标与前面的操作冲突，拒绝: $TO_REL"
      fi
      TARGET_EXISTS=0
      if [ -f "$TO_FULL" ]; then TARGET_EXISTS=1; fi
      if [ "$TARGET_EXISTS" = 1 ] && [ "$REPLACE" != 1 ]; then
        die_precheck "$LABEL 目标文件已存在且未声明 replace=true，拒绝覆盖: $TO_REL"
      fi
      FROM_HASH=$(sha256sum -- "$FROM_FULL" | awk '{print $1}') || die_precheck "$LABEL 无法计算 sha256: $FROM_FULL"
      EXPECTED_SHA=""
      if ! is_blank "$SHA_RAW"; then
        EXPECTED_SHA=$(lower "$SHA_RAW")
        if [ "$FROM_HASH" != "$EXPECTED_SHA" ]; then
          die_precheck "$LABEL sha256 校验失败: 期望 $EXPECTED_SHA，实际 $FROM_HASH（$FROM_FULL）"
        fi
      fi
      PLANNED[$TO_REL]=1
      OP_TYPE+=("copy"); OP_PATH+=("$FROM_FULL"); OP_DEST+=("$TO_FULL"); OP_REL+=("$TO_REL"); OP_REL2+=("")
      OP_REPLACE+=("$REPLACE"); OP_SHA+=("$EXPECTED_SHA"); OP_SECTION+=(""); OP_KEY+=(""); OP_VALUE+=(""); OP_LABEL+=("$LABEL")
      ;;
    rename)
      FROM_RAW=$(json_get "$PLAN_FULL" operations "[$i]" from); [ "$FROM_RAW" = "__NULL__" ] && FROM_RAW=""
      TO_RAW=$(json_get "$PLAN_FULL" operations "[$i]" to); [ "$TO_RAW" = "__NULL__" ] && TO_RAW=""
      resolve_game_rel "$EXE_DIR" "$FROM_RAW" "$LABEL from" || die_precheck "$RESOLVE_ERR"
      FROM_FULL="$RESOLVED_PATH"
      resolve_game_rel "$EXE_DIR" "$TO_RAW" "$LABEL to" || die_precheck "$RESOLVE_ERR"
      TO_FULL="$RESOLVED_PATH"
      if [ "$FROM_FULL" = "$TO_FULL" ]; then
        die_precheck "$LABEL rename 源与目标相同: $FROM_RAW"
      fi
      FROM_REL=$(rel_from_root "$EXE_DIR" "$FROM_FULL")
      TO_REL=$(rel_from_root "$EXE_DIR" "$TO_FULL")
      if [ -e "$TO_FULL" ] || [ -L "$TO_FULL" ]; then
        die_precheck "$LABEL rename 目标已存在，拒绝: $TO_REL"
      fi
      if [ -n "${PLANNED[$TO_REL]+x}" ]; then
        die_precheck "$LABEL rename 目标与前面的操作冲突，拒绝: $TO_REL"
      fi
      if [ -d "$FROM_FULL" ]; then
        die_precheck "$LABEL rename 源是目录，不支持: $FROM_REL"
      fi
      if [ ! -f "$FROM_FULL" ] && [ -z "${PLANNED[$FROM_REL]+x}" ]; then
        die_precheck "$LABEL rename 源不存在: $FROM_REL"
      fi
      PLANNED[$TO_REL]=1
      OP_TYPE+=("rename"); OP_PATH+=("$FROM_FULL"); OP_DEST+=("$TO_FULL"); OP_REL+=("$FROM_REL"); OP_REL2+=("$TO_REL")
      OP_REPLACE+=("0"); OP_SHA+=(""); OP_SECTION+=(""); OP_KEY+=(""); OP_VALUE+=(""); OP_LABEL+=("$LABEL")
      ;;
    ini-set)
      FILE_RAW=$(json_get "$PLAN_FULL" operations "[$i]" file); [ "$FILE_RAW" = "__NULL__" ] && FILE_RAW=""
      SECTION=$(json_get "$PLAN_FULL" operations "[$i]" section); [ "$SECTION" = "__NULL__" ] && SECTION=""
      KEY=$(json_get "$PLAN_FULL" operations "[$i]" key); [ "$KEY" = "__NULL__" ] && KEY=""
      VALUE_KIND=$(json_kind "$PLAN_FULL" operations "[$i]" value)
      if [ "$VALUE_KIND" = "null" ]; then die_precheck "$LABEL 缺少 value"; fi
      VALUE=$(json_get "$PLAN_FULL" operations "[$i]" value)
      if is_blank "$SECTION"; then die_precheck "$LABEL 缺少 section"; fi
      if is_blank "$KEY"; then die_precheck "$LABEL 缺少 key"; fi
      resolve_game_rel "$EXE_DIR" "$FILE_RAW" "$LABEL" || die_precheck "$RESOLVE_ERR"
      FILE_FULL="$RESOLVED_PATH"
      FILE_REL=$(rel_from_root "$EXE_DIR" "$FILE_FULL")
      if [ -d "$FILE_FULL" ]; then
        die_precheck "$LABEL ini-set 目标是目录: $FILE_REL"
      fi
      if [ ! -f "$FILE_FULL" ] && [ -z "${PLANNED[$FILE_REL]+x}" ]; then
        die_precheck "$LABEL ini-set 文件不存在: $FILE_REL"
      fi
      OP_TYPE+=("ini-set"); OP_PATH+=("$FILE_FULL"); OP_DEST+=(""); OP_REL+=("$FILE_REL"); OP_REL2+=("")
      OP_REPLACE+=("0"); OP_SHA+=(""); OP_SECTION+=("$SECTION"); OP_KEY+=("$KEY"); OP_VALUE+=("$VALUE"); OP_LABEL+=("$LABEL")
      ;;
    *)
      die_precheck "$LABEL 未知操作类型（允许: mkdir / copy / rename / ini-set）"
      ;;
  esac
  i=$((i + 1))
done

echo "[install] 预检通过：stack=$STACK，操作数=${#OP_TYPE[@]}，目标目录=$EXE_DIR"
echo "[install] manifest 将写入: $MANIFEST_FULL"
echo "[install] 备份目录: $BACKUP_DIR"

# ---------- Linux 启动项提示（只打印 + 写入 manifest.notes；不改 Steam 配置） ----------
LAUNCH_LINE=""
LK=$(json_kind "$PLAN_FULL" steamLaunchOptions)
if [ "$LK" = "string" ]; then
  LV=$(json_get "$PLAN_FULL" steamLaunchOptions)
  if ! is_blank "$LV"; then LAUNCH_LINE="$LV"; fi
elif [ "$LK" = "array" ]; then
  LN=$(json_len "$PLAN_FULL" steamLaunchOptions)
  li=0
  while [ "$li" -lt "$LN" ]; do
    LV=$(json_get "$PLAN_FULL" steamLaunchOptions "[$li]")
    if [ "$LV" != "__NULL__" ] && ! is_blank "$LV"; then
      if [ -n "$LAUNCH_LINE" ]; then LAUNCH_LINE="$LAUNCH_LINE; $LV"; else LAUNCH_LINE="$LV"; fi
    fi
    li=$((li + 1))
  done
fi
PROXIES=()
idx=0
while [ "$idx" -lt "${#OP_TYPE[@]}" ]; do
  if [ "${OP_TYPE[$idx]}" = "copy" ]; then
    BASE=$(basename "${OP_REL[$idx]}" | tr 'A-Z' 'a-z')
    case "$BASE" in
      dxgi.dll|version.dll|winmm.dll|dinput8.dll|d3d11.dll|d3d12.dll|dsound.dll|binkw64.dll|bink2w64.dll)
        if ! array_contains PROXIES "$BASE"; then PROXIES+=("$BASE"); fi ;;
    esac
  fi
  idx=$((idx + 1))
done
if [ "${#PROXIES[@]}" -gt 0 ]; then
  OV=""
  for p in "${PROXIES[@]}"; do
    p="${p%.dll}"
    if [ -n "$OV" ]; then OV="$OV;$p=n,b"; else OV="$p=n,b"; fi
  done
  P_LINE="WINEDLLOVERRIDES=\"$OV\" %command%"
  if [ -n "$LAUNCH_LINE" ]; then LAUNCH_LINE="$LAUNCH_LINE | $P_LINE"; else LAUNCH_LINE="$P_LINE"; fi
fi
if [ -n "$LAUNCH_LINE" ]; then
  echo "[linux] 需要用户在 Steam UI → 游戏属性 → 启动选项手动设置（脚本不修改 Steam 配置）："
  echo "[linux]   $LAUNCH_LINE"
fi

if [ "$WHAT_IF" = 1 ]; then
  echo "[install] WhatIf: 只校验并打印，不修改任何文件（不备份、不写 manifest）"
  idx=0
  while [ "$idx" -lt "${#OP_TYPE[@]}" ]; do
    case "${OP_TYPE[$idx]}" in
      mkdir) echo "[WhatIf] mkdir ${OP_REL[$idx]}" ;;
      copy)
        if [ "${OP_REPLACE[$idx]}" = "1" ]; then
          echo "[WhatIf] copy ${OP_PATH[$idx]} -> ${OP_REL[$idx]}（replace=true）"
        else
          echo "[WhatIf] copy ${OP_PATH[$idx]} -> ${OP_REL[$idx]}"
        fi
        ;;
      rename) echo "[WhatIf] rename ${OP_REL[$idx]} -> ${OP_REL2[$idx]}" ;;
      ini-set) echo "[WhatIf] ini-set ${OP_REL[$idx]} [${OP_SECTION[$idx]}] ${OP_KEY[$idx]}=${OP_VALUE[$idx]}" ;;
    esac
    idx=$((idx + 1))
  done
  echo "[WhatIf] 跳过写入 manifest: $MANIFEST_FULL"
  exit 0
fi

# =====================================================================
# 4. 执行（事务性；任何异常回滚）
# =====================================================================
declare -a RB_KIND=() RB_A=() RB_B=()
declare -A BACKED_UP=()
declare -A INI_BACKED_UP=()
MF_FILES=()
MF_RENAMES=()
MF_CONFIG=()
ROLLBACK_ACTIVE=0

rb_push() { RB_KIND+=("$1"); RB_A+=("$2"); RB_B+=("${3:-}"); }

rollback_all() {
  ROLLBACK_ACTIVE=0
  local n=${#RB_KIND[@]}
  if [ "$n" -eq 0 ]; then
    echo "[回滚] 没有需要回滚的操作。"
    return 0
  fi
  local i=$((n - 1))
  local kind a b
  while [ "$i" -ge 0 ]; do
    kind="${RB_KIND[$i]}"
    a="${RB_A[$i]}"
    b="${RB_B[$i]:-}"
    case "$kind" in
      delete)
        if [ -f "$a" ]; then
          if rm -f -- "$a"; then echo "[回滚] 删除新增文件 $a"; else echo "[回滚] 删除失败: $a" >&2; fi
        fi
        ;;
      replace)
        if [ -f "$b" ]; then
          if cp -- "$b" "$a"; then echo "[回滚] 还原文件 $a <- $b"; else echo "[回滚] 还原失败: $a" >&2; fi
        else
          echo "[回滚] 备份丢失，无法还原 $a（备份: $b）" >&2
        fi
        ;;
      rename)
        if [ -e "$b" ] && [ ! -e "$a" ]; then
          if mv -- "$b" "$a"; then echo "[回滚] 逆向重命名 $b -> $a"; else echo "[回滚] 逆向重命名失败: $b -> $a" >&2; fi
        else
          echo "[回滚] 无法逆向重命名 $b -> $a（状态不符合预期）" >&2
        fi
        ;;
      rmdir)
        if [ -d "$a" ]; then
          if rmdir -- "$a" 2>/dev/null; then echo "[回滚] 删除新建目录 $a"; fi
        fi
        ;;
    esac
    i=$((i - 1))
  done
  return 0
}

on_exit() {
  local rc=$?
  if [ "$ROLLBACK_ACTIVE" = 1 ] && [ "$rc" -ne 0 ]; then
    echo "[回滚] 开始按已记录操作逆序回滚..." >&2
    rollback_all
  fi
}
trap on_exit EXIT

# 备份文件到 backupDir（保留相对路径结构），同一相对路径只备份一次。成功设置 BACKUP_PATH。
backup_file_to_dir() { # FULL REL BACKUP_DIR
  local full="$1" rel="$2" bdir="$3"
  if [ -n "${BACKED_UP[$rel]+x}" ]; then
    BACKUP_PATH="${BACKED_UP[$rel]}"
    return 0
  fi
  local bpath="$bdir/$rel"
  local bparent
  bparent=$(dirname "$bpath")
  if ! mkdir -p -- "$bparent"; then return 1; fi
  if ! cp -- "$full" "$bpath"; then return 1; fi
  BACKED_UP[$rel]="$bpath"
  BACKUP_PATH="$bpath"
  return 0
}

# 确保目录存在（仅 game.exeDir 之下）；新建的目录记入回滚栈与 manifest.files。
ensure_game_dir() { # TARGET_DIR_FULL
  local target="${1%/}" root="$EXE_DIR"
  [ -n "$target" ] || target="/"
  [ "$target" = "$root" ] && return 0
  case "$target" in
    "$root"/*) ;;
    *) echo "[错误] 目录越出 game.exeDir: $target" >&2; return 1 ;;
  esac
  local -a missing=()
  local cursor="$target" parent
  while [ "$cursor" != "$root" ] && [ "${#cursor}" -gt "${#root}" ]; do
    if [ -d "$cursor" ]; then break; fi
    if [ -e "$cursor" ] || [ -L "$cursor" ]; then
      echo "[错误] 目录路径被同名文件占用: $cursor" >&2
      return 1
    fi
    missing=("$cursor" "${missing[@]}")
    parent=$(dirname "$cursor")
    [ "$parent" = "$cursor" ] && break
    cursor="$parent"
  done
  local d drel
  for d in "${missing[@]}"; do
    if ! mkdir -- "$d"; then
      echo "[错误] 无法创建目录: $d" >&2
      return 1
    fi
    drel=$(rel_from_root "$root" "$d")
    rb_push rmdir "$d"
    MF_FILES+=("{\"action\":\"add\",\"path\":$(json_quote "$drel"),\"sha256\":\"\",\"backup\":\"\"}")
    echo "[mkdir] 新建目录 $drel"
  done
  return 0
}

ROLLBACK_ACTIVE=1
idx=0
while [ "$idx" -lt "${#OP_TYPE[@]}" ]; do
  case "${OP_TYPE[$idx]}" in
    mkdir)
      FULL="${OP_PATH[$idx]}"; REL="${OP_REL[$idx]}"
      if [ -d "$FULL" ]; then
        echo "[mkdir] 已存在，跳过 $REL"
      else
        ensure_game_dir "$FULL" || exit 1
      fi
      ;;
    copy)
      FROM="${OP_PATH[$idx]}"; TO="${OP_DEST[$idx]}"; TO_REL="${OP_REL[$idx]}"
      REPLACE="${OP_REPLACE[$idx]}"; EXPECTED="${OP_SHA[$idx]}"
      TARGET_NOW=0; [ -f "$TO" ] && TARGET_NOW=1
      if [ "$TARGET_NOW" = 1 ] && [ "$REPLACE" != 1 ]; then
        echo "[错误] copy 目标在执行时已存在且未声明 replace=true: $TO_REL" >&2
        exit 1
      fi
      SRC_HASH_NOW=$(sha256sum -- "$FROM" | awk '{print $1}') || exit 1
      if [ -n "$EXPECTED" ] && [ "$SRC_HASH_NOW" != "$EXPECTED" ]; then
        echo "[错误] copy 源在预检后发生变化，sha256 不再匹配: $FROM" >&2
        exit 1
      fi
      ensure_game_dir "$(dirname "$TO")" || exit 1
      if [ "$TARGET_NOW" = 1 ]; then
        backup_file_to_dir "$TO" "$TO_REL" "$BACKUP_DIR" || { echo "[错误] 备份失败: $TO" >&2; exit 1; }
        BPATH="$BACKUP_PATH"
        rb_push replace "$TO" "$BPATH"
        if ! cp -- "$FROM" "$TO"; then
          echo "[错误] 复制失败: $FROM -> $TO" >&2
          exit 1
        fi
        MF_FILES+=("{\"action\":\"replace\",\"path\":$(json_quote "$TO_REL"),\"sha256\":$(json_quote "$SRC_HASH_NOW"),\"backup\":$(json_quote "$BPATH")}")
        echo "[copy] 替换 $TO_REL（原文件已备份到 $BPATH）"
      else
        rb_push delete "$TO"
        if ! cp -- "$FROM" "$TO"; then
          echo "[错误] 复制失败: $FROM -> $TO" >&2
          exit 1
        fi
        MF_FILES+=("{\"action\":\"add\",\"path\":$(json_quote "$TO_REL"),\"sha256\":$(json_quote "$SRC_HASH_NOW"),\"backup\":\"\"}")
        echo "[copy] 新增 $TO_REL（sha256 $SRC_HASH_NOW）"
      fi
      COPIED_HASH=$(sha256sum -- "$TO" | awk '{print $1}') || exit 1
      if [ "$COPIED_HASH" != "$SRC_HASH_NOW" ]; then
        echo "[错误] 复制后校验失败: $TO_REL" >&2
        exit 1
      fi
      ;;
    rename)
      FROM="${OP_PATH[$idx]}"; TO="${OP_DEST[$idx]}"; FROM_REL="${OP_REL[$idx]}"; TO_REL="${OP_REL2[$idx]}"
      if [ ! -f "$FROM" ]; then
        echo "[错误] rename 源在执行时不存在: $FROM_REL" >&2
        exit 1
      fi
      if [ -e "$TO" ] || [ -L "$TO" ]; then
        echo "[错误] rename 目标在执行时已存在: $TO_REL" >&2
        exit 1
      fi
      ensure_game_dir "$(dirname "$TO")" || exit 1
      backup_file_to_dir "$FROM" "$FROM_REL" "$BACKUP_DIR" || { echo "[错误] 备份失败: $FROM" >&2; exit 1; }
      BPATH="$BACKUP_PATH"
      rb_push rename "$FROM" "$TO"
      if ! mv -- "$FROM" "$TO"; then
        echo "[错误] 重命名失败: $FROM -> $TO" >&2
        exit 1
      fi
      MF_RENAMES+=("{\"from\":$(json_quote "$FROM_REL"),\"to\":$(json_quote "$TO_REL")}")
      echo "[rename] $FROM_REL -> $TO_REL（原文件已备份到 $BPATH）"
      ;;
    ini-set)
      FILE_FULL="${OP_PATH[$idx]}"; FILE_REL="${OP_REL[$idx]}"
      SECTION="${OP_SECTION[$idx]}"; KEY="${OP_KEY[$idx]}"; VALUE="${OP_VALUE[$idx]}"
      if [ ! -f "$FILE_FULL" ]; then
        echo "[错误] ini 文件在执行时不存在: $FILE_REL" >&2
        exit 1
      fi
      if [ -z "${INI_BACKED_UP[$FILE_FULL]+x}" ]; then
        backup_file_to_dir "$FILE_FULL" "$FILE_REL" "$BACKUP_DIR" || { echo "[错误] 备份失败: $FILE_FULL" >&2; exit 1; }
        BPATH="$BACKUP_PATH"
        INI_BACKED_UP[$FILE_FULL]="$BPATH"
        rb_push replace "$FILE_FULL" "$BPATH"
      fi
      if ! ini_set_file "$FILE_FULL" "$SECTION" "$KEY" "$VALUE"; then
        echo "[错误] 写入 ini 失败: $FILE_REL [$SECTION] $KEY" >&2
        exit 1
      fi
      if [ "$INI_EXISTED" = "1" ]; then
        FROM_JSON=$(json_quote "$INI_OLDVALUE")
        echo "[ini-set] $FILE_REL [$SECTION] $KEY: '$INI_OLDVALUE' -> '$VALUE'"
      else
        FROM_JSON="null"
        echo "[ini-set] $FILE_REL [$SECTION] $KEY: (新增) '$VALUE'"
      fi
      MF_CONFIG+=("{\"file\":$(json_quote "$FILE_REL"),\"section\":$(json_quote "$SECTION"),\"key\":$(json_quote "$KEY"),\"from\":$FROM_JSON,\"to\":$(json_quote "$VALUE")}")
      ;;
  esac
  idx=$((idx + 1))
done

# ---------- 写 manifest.json ----------
GAME_NAME=$(json_get "$PLAN_FULL" game name); [ "$GAME_NAME" = "__NULL__" ] && GAME_NAME=""
GAME_STORE=$(json_get "$PLAN_FULL" game store); [ "$GAME_STORE" = "__NULL__" ] && GAME_STORE=""
GAME_APPID=$(json_get "$PLAN_FULL" game appId); [ "$GAME_APPID" = "__NULL__" ] && GAME_APPID=""
GAME_EXE=$(json_get "$PLAN_FULL" game exe); [ "$GAME_EXE" = "__NULL__" ] && GAME_EXE=""
if is_blank "$GAME_EXE"; then
  GAME_EXE=$(find_default_exe "$EXE_DIR")
fi

if [ "$(json_kind "$PLAN_FULL" host)" = "object" ]; then
  HOST_OS=$(json_get "$PLAN_FULL" host os); [ "$HOST_OS" = "__NULL__" ] && HOST_OS=""
  HOST_GPU=$(json_get "$PLAN_FULL" host gpu); [ "$HOST_GPU" = "__NULL__" ] && HOST_GPU=""
  HOST_DRIVER=$(json_get "$PLAN_FULL" host driver); [ "$HOST_DRIVER" = "__NULL__" ] && HOST_DRIVER=""
else
  HOST_OS=$(detect_host_os)
  HOST_GPU=$(detect_host_gpu)
  HOST_DRIVER=$(detect_host_driver)
fi

MANIFEST_NOTES=$(json_get "$PLAN_FULL" notes); [ "$MANIFEST_NOTES" = "__NULL__" ] && MANIFEST_NOTES=""
if [ -n "$LAUNCH_LINE" ]; then
  if [ -n "$MANIFEST_NOTES" ]; then
    MANIFEST_NOTES="$MANIFEST_NOTES | Steam 启动项（用户手动设置）: $LAUNCH_LINE"
  else
    MANIFEST_NOTES="Steam 启动项（用户手动设置）: $LAUNCH_LINE"
  fi
fi

MANIFEST_JSON=$(cat <<EOF
{
  "schema": 1,
  "installedAt": $(json_quote "$(date -u +%Y-%m-%dT%H:%M:%SZ)"),
  "stack": $(json_quote "$STACK"),
  "tool": {
    "name": $(json_quote "$TOOL_NAME"),
    "version": $(json_quote "$TOOL_VERSION"),
    "source": $(json_quote "$TOOL_SOURCE"),
    "sha256": $(json_quote "$TOOL_SHA")
  },
  "game": {
    "name": $(json_quote "$GAME_NAME"),
    "store": $(json_quote "$GAME_STORE"),
    "appId": $(json_quote "$GAME_APPID"),
    "exeDir": $(json_quote "$EXE_DIR"),
    "exe": $(json_quote "$GAME_EXE")
  },
  "host": {
    "os": $(json_quote "$HOST_OS"),
    "gpu": $(json_quote "$HOST_GPU"),
    "driver": $(json_quote "$HOST_DRIVER")
  },
  "backupDir": $(json_quote "$BACKUP_DIR"),
  "files": $(join_json_array MF_FILES),
  "renames": $(join_json_array MF_RENAMES),
  "config": $(join_json_array MF_CONFIG),
  "riskOverride": $(json_raw "$PLAN_FULL" riskOverride),
  "notes": $(json_quote "$MANIFEST_NOTES")
}
EOF
)

MPARENT=$(dirname "$MANIFEST_FULL")
if ! mkdir -p -- "$MPARENT"; then
  echo "[错误] 无法创建 manifest 目录: $MPARENT" >&2
  exit 1
fi
if ! printf '%s\n' "$MANIFEST_JSON" > "$MANIFEST_FULL"; then
  echo "[错误] 写出 manifest 失败: $MANIFEST_FULL" >&2
  exit 1
fi
echo "[manifest] 已写入 $MANIFEST_FULL"

ROLLBACK_ACTIVE=0
echo "[install] 完成：stack=$STACK，新增/替换文件 ${#MF_FILES[@]} 项，重命名 ${#MF_RENAMES[@]} 项，配置改动 ${#MF_CONFIG[@]} 项。"
exit 0
