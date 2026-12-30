#!/usr/bin/env bash
# uninstall.sh —— 按 manifest.json 精确回滚 install.sh 的改动（Linux/SteamOS）。
#
# 用途：Skill Phase 8「交付」与回滚入口（Linux/SteamOS 目标机，对应 scripts/uninstall.ps1）。
#       读取 manifest.json，按记录逆序撤销：
#         1. files：action=add 的删除（文件或目录；目录仅当为空时删除）；action=replace 的用 backup 覆盖回去。
#         2. renames：逆序把 to 改回 from（仅当 to 存在且 from 不存在时），并删掉对应的重命名备份副本。
#         3. config：按 from 还原 ini 键值（from 为 null 表示安装前该键不存在 → 删除该键）；--keep-config 跳过。
#         4. 清理 backupDir 中已用完的空目录。
#       文件已不存在 / 已还原 / 冲突时跳过并报告，不中止。
# 运行环境：bash + coreutils；JSON 读写优先 jq，无 jq 回落 python3，两者都无 → 提示并 exit 2。
#           本脚本不触碰 manifest 未记录的文件，不修改 Steam 配置。
#
# 参数：
#   -m, --manifest MANIFEST  manifest.json 路径（必填）。
#   --keep-config            保留 ini 配置改动，不还原 config 部分。
#   --what-if                只打印将执行的动作，不改动任何文件。
#   -h, --help               显示帮助。
#
# 退出码：
#   0 = 卸载完成（含部分项已缺失/跳过的情况）
#   1 = 执行失败（manifest 无法读取/非法、IO 错误等）
#   2 = 缺少 jq 与 python3（无法读写 JSON），脚本会打印安装提示
set -euo pipefail

usage() {
  cat <<'EOF'
用法: uninstall.sh -m MANIFEST [--keep-config] [--what-if]

按 manifest.json 精确回滚 install.sh 的改动。
文件已不存在 / 已还原 / 冲突时跳过并报告，不中止；不触碰 manifest 未记录的文件。

选项:
  -m, --manifest MANIFEST  manifest.json 路径（必填）
  --keep-config            保留 ini 配置改动，不还原 config 部分
  --what-if                只打印将执行的动作，不改动任何文件
  -h, --help               显示本帮助

退出码: 0 卸载完成 / 1 执行失败（含 manifest 非法、IO 错误）/ 2 缺少 jq/python3
EOF
}

die_fatal() {
  echo "[错误] $1" >&2
  exit 1
}

MANIFEST_FILE=""
KEEP_CONFIG=0
WHAT_IF=0

while [ $# -gt 0 ]; do
  case "$1" in
    -m|--manifest)
      [ $# -ge 2 ] || die_fatal "$1 缺少参数"
      MANIFEST_FILE="$2"; shift 2 ;;
    --keep-config) KEEP_CONFIG=1; shift ;;
    --what-if) WHAT_IF=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die_fatal "未知参数: $1" ;;
  esac
done

[ -n "$MANIFEST_FILE" ] || die_fatal "缺少必填参数 -m/--manifest"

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

has_dotdot_segment() {
  local p="$1" seg
  local -a parts=()
  IFS='/' read -ra parts <<< "$p" || true
  for seg in "${parts[@]}"; do
    [ "$seg" = ".." ] && return 0
  done
  return 1
}

# 把 manifest 中相对 game.exeDir 的路径解析为绝对路径；拒绝绝对路径、':'、'..'、越界。
# 成功设置 RESOLVED_PATH 返回 0；失败设置 RESOLVE_ERR 返回 1。
resolve_manifest_path() { # ROOT REL LABEL
  local root="${1%/}" rel="$2" label="$3"
  RESOLVE_ERR=""
  [ -n "$root" ] || root="/"
  if is_blank "$rel"; then RESOLVE_ERR="$label 路径为空"; return 1; fi
  case "$rel" in
    /*) RESOLVE_ERR="$label 记录的不是相对路径: $rel"; return 1 ;;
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

# =====================================================================
# ini 读写（保持原换行风格与 UTF-8 BOM）
# =====================================================================
ini_set_file() { # FILE SECTION KEY VALUE -> INI_EXISTED, INI_OLDVALUE
  local file="$1" section="$2" key="$3" value="$4"
  INI_EXISTED=0
  INI_OLDVALUE=""
  [ -f "$file" ] || return 1
  local tmp rep
  tmp=$(mktemp "${TMPDIR:-/tmp}/uninstall-ini.XXXXXX") || return 1
  rep=$(mktemp "${TMPDIR:-/tmp}/uninstall-rep.XXXXXX") || { rm -f -- "$tmp"; return 1; }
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

# 从 ini 删除 [Section] 下的 Key；删除返回 INI_REMOVED=1，未找到为 0。
ini_remove_file() { # FILE SECTION KEY
  local file="$1" section="$2" key="$3"
  INI_REMOVED=0
  [ -f "$file" ] || return 0
  local tmp rep
  tmp=$(mktemp "${TMPDIR:-/tmp}/uninstall-ini.XXXXXX") || return 1
  rep=$(mktemp "${TMPDIR:-/tmp}/uninstall-rep.XXXXXX") || { rm -f -- "$tmp"; return 1; }
  local bom=0 skip=0 crlf=0 head3
  head3=$(od -An -N3 -tx1 -- "$file" 2>/dev/null | tr -d ' \n') || head3=""
  if [ "$head3" = "efbbbf" ]; then bom=1; skip=3; fi
  if grep -q $'\r$' -- "$file" 2>/dev/null; then crlf=1; fi
  if [ "$bom" = 1 ]; then
    if ! printf '\xEF\xBB\xBF' > "$tmp"; then rm -f -- "$tmp" "$rep"; return 1; fi
  else
    if ! : > "$tmp"; then rm -f -- "$tmp" "$rep"; return 1; fi
  fi
  if ! tail -c +$((skip + 1)) -- "$file" 2>/dev/null | awk -v section="$section" -v key="$key" -v crlf="$crlf" -v report="$rep" '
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
      if (headerIdx > 0) {
        for (i = headerIdx + 1; i <= endIdx; i++) {
          t = lines[i]
          eq = index(t, "=")
          if (eq > 0) {
            kp = trim(substr(t, 1, eq - 1))
            if (tolower(kp) == keyL) { found = i; break }
          }
        }
      }
      nl = (crlf + 0) ? "\r\n" : "\n"
      outN = 0
      if (found > 0) {
        for (i = 1; i <= n; i++) if (i != found) out[++outN] = lines[i]
        for (i = 1; i <= outN; i++) printf "%s%s", out[i], nl
        print 1 > report
      } else {
        for (i = 1; i <= n; i++) printf "%s%s", lines[i], nl
        print 0 > report
      }
    }
  ' >> "$tmp"; then
    rm -f -- "$tmp" "$rep"
    return 1
  fi
  INI_REMOVED=$(sed -n '1p' "$rep" 2>/dev/null || printf '0')
  [ "$INI_REMOVED" = "1" ] || INI_REMOVED=0
  if [ "$INI_REMOVED" = "1" ]; then
    if ! cat -- "$tmp" > "$file"; then
      rm -f -- "$tmp" "$rep"
      return 1
    fi
  fi
  rm -f -- "$tmp" "$rep"
  return 0
}

# =====================================================================
# 1. 读取并校验 manifest
# =====================================================================
[ -f "$MANIFEST_FILE" ] || die_fatal "manifest 文件不存在: $MANIFEST_FILE"
MF_FULL=$(realpath -m "$MANIFEST_FILE") || die_fatal "无法解析 manifest 文件路径: $MANIFEST_FILE"
json_validate "$MF_FULL" || die_fatal "读取或解析 manifest 失败: $MF_FULL"
if [ "$(json_kind "$MF_FULL")" != "object" ]; then
  die_fatal "manifest 内容为空或不是对象"
fi

SCHEMA=$(json_get "$MF_FULL" schema)
if [ "$SCHEMA" != "1" ]; then
  die_fatal "不支持的 manifest schema: '$SCHEMA'（只支持 1）"
fi

EXE_DIR_RAW=$(json_get "$MF_FULL" game exeDir)
[ "$EXE_DIR_RAW" = "__NULL__" ] && EXE_DIR_RAW=""
if is_blank "$EXE_DIR_RAW"; then
  die_fatal "manifest.game.exeDir 缺失或为空"
fi
EXE_DIR=$(realpath -m "$EXE_DIR_RAW") || die_fatal "manifest.game.exeDir 不是合法路径: $EXE_DIR_RAW"
[ "$EXE_DIR" = "/" ] || EXE_DIR="${EXE_DIR%/}"

BACKUP_DIR=$(json_get "$MF_FULL" backupDir)
[ "$BACKUP_DIR" = "__NULL__" ] && BACKUP_DIR=""
if ! is_blank "$BACKUP_DIR"; then
  BACKUP_DIR=$(realpath -m "$BACKUP_DIR" 2>/dev/null || printf '%s' "$BACKUP_DIR")
  [ "$BACKUP_DIR" = "/" ] || BACKUP_DIR="${BACKUP_DIR%/}"
fi

FILES_COUNT=$(json_len "$MF_FULL" files)
RENAMES_COUNT=$(json_len "$MF_FULL" renames)
CONFIG_COUNT=$(json_len "$MF_FULL" config)

echo "[uninstall] manifest: $MF_FULL"
echo "[uninstall] 游戏目录: $EXE_DIR"
echo "[uninstall] 待处理: files=$FILES_COUNT renames=$RENAMES_COUNT config=$CONFIG_COUNT KeepConfig=$KEEP_CONFIG"
if [ "$WHAT_IF" = 1 ]; then
  echo "[uninstall] WhatIf: 只打印将执行的动作，不改动任何文件"
fi

DELETED=0
RESTORED=0
RENAMED=0
CONFIG_RESTORED=0
CLEANED=0
SKIPPED=0
HAD_ERROR=0

# =====================================================================
# 2. files（逆序）
# =====================================================================
i=$((FILES_COUNT - 1))
while [ "$i" -ge 0 ]; do
  ACTION=$(json_get "$MF_FULL" files "[$i]" action); [ "$ACTION" = "__NULL__" ] && ACTION=""
  REL=$(json_get "$MF_FULL" files "[$i]" path); [ "$REL" = "__NULL__" ] && REL=""
  BACKUP=$(json_get "$MF_FULL" files "[$i]" backup); [ "$BACKUP" = "__NULL__" ] && BACKUP=""

  if ! resolve_manifest_path "$EXE_DIR" "$REL" "files"; then
    echo "[警告] 跳过非法路径记录: $RESOLVE_ERR" >&2
    SKIPPED=$((SKIPPED + 1))
    i=$((i - 1))
    continue
  fi
  FULL="$RESOLVED_PATH"

  if [ "$ACTION" = "add" ]; then
    if [ ! -e "$FULL" ] && [ ! -L "$FULL" ]; then
      echo "[跳过] 已不存在: $REL"
      SKIPPED=$((SKIPPED + 1))
    elif [ -d "$FULL" ]; then
      if [ -n "$(find "$FULL" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null || true)" ]; then
        echo "[跳过] 目录非空，保留: $REL"
        SKIPPED=$((SKIPPED + 1))
      elif [ "$WHAT_IF" = 1 ]; then
        echo "[WhatIf] 删除新增空目录: $REL"
      else
        if rmdir -- "$FULL" 2>/dev/null; then
          echo "[删除] 目录 $REL"
          DELETED=$((DELETED + 1))
        else
          echo "[警告] 删除目录失败: $REL" >&2
          HAD_ERROR=1
        fi
      fi
    else
      if [ "$WHAT_IF" = 1 ]; then
        echo "[WhatIf] 删除新增文件: $REL"
      else
        if rm -f -- "$FULL"; then
          echo "[删除] 文件 $REL"
          DELETED=$((DELETED + 1))
        else
          echo "[警告] 删除文件失败: $REL" >&2
          HAD_ERROR=1
        fi
      fi
    fi
  elif [ "$ACTION" = "replace" ]; then
    if is_blank "$BACKUP"; then
      echo "[跳过] replace 记录缺少 backup 字段: $REL"
      SKIPPED=$((SKIPPED + 1))
    elif [ ! -f "$BACKUP" ]; then
      echo "[跳过] 备份文件不存在，无法还原: $REL（备份: $BACKUP）"
      SKIPPED=$((SKIPPED + 1))
    elif [ "$WHAT_IF" = 1 ]; then
      echo "[WhatIf] 用备份还原文件: $REL <- $BACKUP"
    else
      FP_DIR=$(dirname "$FULL")
      if mkdir -p -- "$FP_DIR" && cp -- "$BACKUP" "$FULL"; then
        echo "[还原] 文件 $REL <- $BACKUP"
        RESTORED=$((RESTORED + 1))
      else
        echo "[警告] 还原文件失败: $REL（备份: $BACKUP）" >&2
        HAD_ERROR=1
      fi
    fi
  else
    echo "[跳过] 未知 action '$ACTION': $REL"
    SKIPPED=$((SKIPPED + 1))
  fi
  i=$((i - 1))
done

# =====================================================================
# 3. renames（逆序改回）
# =====================================================================
i=$((RENAMES_COUNT - 1))
while [ "$i" -ge 0 ]; do
  FROM_REL=$(json_get "$MF_FULL" renames "[$i]" from); [ "$FROM_REL" = "__NULL__" ] && FROM_REL=""
  TO_REL=$(json_get "$MF_FULL" renames "[$i]" to); [ "$TO_REL" = "__NULL__" ] && TO_REL=""

  if ! resolve_manifest_path "$EXE_DIR" "$FROM_REL" "renames.from"; then
    echo "[警告] 跳过非法重命名记录: $RESOLVE_ERR" >&2
    SKIPPED=$((SKIPPED + 1))
    i=$((i - 1))
    continue
  fi
  FROM_FULL="$RESOLVED_PATH"
  if ! resolve_manifest_path "$EXE_DIR" "$TO_REL" "renames.to"; then
    echo "[警告] 跳过非法重命名记录: $RESOLVE_ERR" >&2
    SKIPPED=$((SKIPPED + 1))
    i=$((i - 1))
    continue
  fi
  TO_FULL="$RESOLVED_PATH"

  TO_EXISTS=0; [ -f "$TO_FULL" ] && TO_EXISTS=1
  FROM_EXISTS=0; [ -f "$FROM_FULL" ] && FROM_EXISTS=1

  if [ "$TO_EXISTS" = 0 ] && [ "$FROM_EXISTS" = 1 ]; then
    echo "[跳过] 已还原（$TO_REL 不存在，$FROM_REL 已存在）"
    SKIPPED=$((SKIPPED + 1))
  elif [ "$TO_EXISTS" = 0 ] && [ "$FROM_EXISTS" = 0 ]; then
    echo "[跳过] 两个路径都不存在: $FROM_REL / $TO_REL"
    SKIPPED=$((SKIPPED + 1))
  elif [ "$TO_EXISTS" = 1 ] && [ "$FROM_EXISTS" = 1 ]; then
    echo "[跳过] 冲突：$TO_REL 与 $FROM_REL 同时存在，不覆盖"
    SKIPPED=$((SKIPPED + 1))
  elif [ "$WHAT_IF" = 1 ]; then
    echo "[WhatIf] 重命名回: $TO_REL -> $FROM_REL"
  else
    FROM_DIR=$(dirname "$FROM_FULL")
    if mkdir -p -- "$FROM_DIR" && mv -- "$TO_FULL" "$FROM_FULL"; then
      echo "[还原] 重命名 $TO_REL -> $FROM_REL"
      RENAMED=$((RENAMED + 1))
      if ! is_blank "$BACKUP_DIR"; then
        DUP="$BACKUP_DIR/$FROM_REL"
        if [ -f "$DUP" ]; then
          rm -f -- "$DUP" && echo "[清理] 重命名备份副本 $DUP" || true
        fi
      fi
    else
      echo "[警告] 重命名还原失败: $TO_REL -> $FROM_REL" >&2
      HAD_ERROR=1
    fi
  fi
  i=$((i - 1))
done

# =====================================================================
# 4. config（逆序还原；--keep-config 跳过）
# =====================================================================
if [ "$KEEP_CONFIG" = 1 ]; then
  echo "[config] --keep-config 已指定，跳过 $CONFIG_COUNT 项配置还原。"
else
  i=$((CONFIG_COUNT - 1))
  while [ "$i" -ge 0 ]; do
    FILE_REL=$(json_get "$MF_FULL" config "[$i]" file); [ "$FILE_REL" = "__NULL__" ] && FILE_REL=""
    SECTION=$(json_get "$MF_FULL" config "[$i]" section); [ "$SECTION" = "__NULL__" ] && SECTION=""
    KEY=$(json_get "$MF_FULL" config "[$i]" key); [ "$KEY" = "__NULL__" ] && KEY=""

    if is_blank "$FILE_REL" || is_blank "$SECTION" || is_blank "$KEY"; then
      echo "[跳过] config 记录不完整: file='$FILE_REL' section='$SECTION' key='$KEY'"
      SKIPPED=$((SKIPPED + 1))
      i=$((i - 1))
      continue
    fi
    if ! resolve_manifest_path "$EXE_DIR" "$FILE_REL" "config.file"; then
      echo "[警告] 跳过非法 config 路径: $RESOLVE_ERR" >&2
      SKIPPED=$((SKIPPED + 1))
      i=$((i - 1))
      continue
    fi
    FULL="$RESOLVED_PATH"
    if [ ! -f "$FULL" ]; then
      echo "[跳过] ini 文件已不存在: $FILE_REL"
      SKIPPED=$((SKIPPED + 1))
      i=$((i - 1))
      continue
    fi

    FROM_KIND=$(json_kind "$MF_FULL" config "[$i]" from)
    if [ "$FROM_KIND" = "null" ]; then
      if [ "$WHAT_IF" = 1 ]; then
        echo "[WhatIf] 删除配置项: $FILE_REL [$SECTION] $KEY"
      elif ini_remove_file "$FULL" "$SECTION" "$KEY"; then
        if [ "$INI_REMOVED" = "1" ]; then
          echo "[还原] 配置 $FILE_REL [$SECTION] $KEY：删除（安装前不存在）"
          CONFIG_RESTORED=$((CONFIG_RESTORED + 1))
        else
          echo "[跳过] 配置 $FILE_REL [$SECTION] $KEY 未找到，无需删除"
          SKIPPED=$((SKIPPED + 1))
        fi
      else
        echo "[警告] 还原配置 $FILE_REL [$SECTION] $KEY 失败" >&2
        SKIPPED=$((SKIPPED + 1))
      fi
    else
      FROM_VAL=$(json_get "$MF_FULL" config "[$i]" from)
      if [ "$WHAT_IF" = 1 ]; then
        echo "[WhatIf] 还原配置项: $FILE_REL [$SECTION] $KEY=$FROM_VAL"
      elif ini_set_file "$FULL" "$SECTION" "$KEY" "$FROM_VAL"; then
        echo "[还原] 配置 $FILE_REL [$SECTION] $KEY: '$INI_OLDVALUE' -> '$FROM_VAL'"
        CONFIG_RESTORED=$((CONFIG_RESTORED + 1))
      else
        echo "[警告] 还原配置 $FILE_REL [$SECTION] $KEY 失败" >&2
        SKIPPED=$((SKIPPED + 1))
      fi
    fi
    i=$((i - 1))
  done
fi

# =====================================================================
# 5. 清理 backupDir 中已用完的空目录（自底向上）
# =====================================================================
if ! is_blank "$BACKUP_DIR" && [ -d "$BACKUP_DIR" ]; then
  if [ "$WHAT_IF" = 1 ]; then
    while IFS= read -r d; do
      [ -n "$d" ] || continue
      echo "[WhatIf] 删除空的备份目录: $d"
    done < <(find "$BACKUP_DIR" -mindepth 1 -depth -type d -empty 2>/dev/null)
    if [ -z "$(find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null || true)" ]; then
      echo "[WhatIf] 删除空的备份根目录: $BACKUP_DIR"
    else
      echo "[保留] 备份目录仍有文件未清理: $BACKUP_DIR"
    fi
  else
    while IFS= read -r d; do
      [ -n "$d" ] || continue
      if rmdir -- "$d" 2>/dev/null; then
        echo "[清理] 空备份目录 $d"
        CLEANED=$((CLEANED + 1))
      fi
    done < <(find "$BACKUP_DIR" -mindepth 1 -depth -type d -print 2>/dev/null)
    if [ -z "$(find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null || true)" ]; then
      if rmdir -- "$BACKUP_DIR" 2>/dev/null; then
        echo "[清理] 空备份目录 $BACKUP_DIR"
        CLEANED=$((CLEANED + 1))
      fi
    else
      echo "[保留] 备份目录仍有文件未清理: $BACKUP_DIR"
    fi
  fi
elif ! is_blank "$BACKUP_DIR"; then
  echo "[跳过] 备份目录不存在: $BACKUP_DIR"
fi

echo ''
echo "[uninstall] 完成：删除 $DELETED 项，还原替换 $RESTORED 项，重命名还原 $RENAMED 项，配置还原 $CONFIG_RESTORED 项，清理空目录 $CLEANED 个，跳过 $SKIPPED 项。"
if [ "$HAD_ERROR" = 1 ]; then
  exit 1
fi
exit 0
