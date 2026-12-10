#!/bin/bash
# Process identity — pid, start time, ancestry — on macOS and on Windows under Git Bash.
# Sourced by skills/land/land.sh and skills/dispatch/wait-for.sh; also a command, for fixtures:
#
#   proc.sh native <pid>     a pid this shell started ($!) in the OS's pid space
#   proc.sh started <pid>    that process's start time; empty when it is not running
#   proc.sh ancestors        the caller's own pid, then its parent's, and so on (OS pid space)
#
# A pid alone is reused; pid + start time is not. Every liveness check in the plugin compares the
# start time a holder recorded with the one the OS reports now, through proc_alive.
#
# macOS: start time is `ps -o lstart=` in the C locale (the caller sets TZ: the session registry's
# procStart is in UTC, land.sh's lock owner in local time) — exactly what the scripts read before this
# helper existed, so a lock or registry entry written by an older copy still compares.
#
# Windows (Git Bash = MSYS2/Cygwin): Claude Code's registry ($CLAUDE_CONFIG_DIR/sessions/<pid>.json)
# holds WINDOWS pids, and its procStart is the process's creation FILETIME (100 ns ticks since 1601,
# UTC, as a decimal string). Git Bash cannot see those processes: its `ps` has no -o, its `kill -0` and
# /proc know only Cygwin pids, and `ps -W` prints a start time to the second at best. So on Windows
# every pid here is a Windows pid (proc_native maps $$ or $! through /proc/<pid>/winpid), and start
# times come from one PowerShell snapshot of every process: Get-Process StartTime as a FILETIME, the
# same 100 ns value Claude Code stores (WMI's CreationDate stops at the microsecond and would never
# match; wmic is also gone from Windows 11), plus Win32_Process's parent pid. A snapshot costs ~1s, so
# it is shared per user and reused for $PROC_SNAP_TTL seconds (default 5); a pid missing from a reused
# snapshot retakes it once, so a process that started since — this very script, often — is not read
# as dead (a dead pid costs one snapshot per lookup). The cache errs one way only: a process that died
# in the last TTL seconds can still read as alive (a WAIT that the next tick clears), never a live one
# as dead (a lease removed or a lock taken over under a live holder). A process PowerShell may not
# open (an elevated one, seen from a normal shell) has no start time and reads as not running.
# Ancestry on Windows: a Cygwin exec starts a new Windows process and the old one exits, so the
# Windows parent chain of a script breaks at every exec. Cygwin's own chain (/proc/<pid>/ppid) holds
# up to the top Git Bash process (ppid 1), whose Windows parents — the launcher, then claude.exe —
# are real; the walk follows Cygwin's chain, then Windows'.
#
# Written for macOS /bin/bash 3.2: no arrays, no mapfile; every name it sets is local or _proc_*,
# because its callers keep their state in plain globals.

_proc_win=0
case "$(uname -s 2>/dev/null)" in (MINGW*|MSYS*|CYGWIN*) _proc_win=1 ;; esac
_proc_snap="${TMPDIR:-/tmp}/workflow-proc-snap.$(id -u 2>/dev/null || echo 0)"

_proc_snap_take() {
  local ps tmp
  ps=$(command -v powershell.exe 2>/dev/null || command -v pwsh 2>/dev/null) || return 1
  tmp="$_proc_snap.$$.$RANDOM"
  # First line: the epoch it was taken. Then `<pid> <ppid> <start FILETIME, or nothing>` per process.
  { date +%s
    "$ps" -NoProfile -NonInteractive -Command '$pp=@{}; foreach($c in Get-CimInstance Win32_Process -Property ProcessId,ParentProcessId){$pp[[int]$c.ProcessId]=$c.ParentProcessId}; foreach($p in Get-Process){$t=""; try{$t=$p.StartTime.ToFileTimeUtc()}catch{}; "{0} {1} {2}" -f $p.Id,$pp[$p.Id],$t}' \
      2>/dev/null | tr -d '\r'
  } > "$tmp" && mv -f "$tmp" "$_proc_snap"
  rm -f "$tmp"
}

_proc_snap_age() {
  local at
  at=$(head -1 "$_proc_snap" 2>/dev/null)
  case "$at" in (''|*[!0-9]*) echo 999999; return ;; esac
  echo $(( $(date +%s) - at ))
}

_proc_lookup() {   # <windows pid> <field: 2 = ppid, 3 = start>
  local took=0 line
  case "$1" in (''|*[!0-9]*) return 1 ;; esac
  [ "$(_proc_snap_age)" -le "${PROC_SNAP_TTL:-5}" ] || { _proc_snap_take; took=1; }
  line=$(awk -v p="$1" 'NR > 1 && $1 == p' "$_proc_snap" 2>/dev/null)
  if [ -z "$line" ] && [ "$took" = 0 ]; then
    _proc_snap_take
    line=$(awk -v p="$1" 'NR > 1 && $1 == p' "$_proc_snap" 2>/dev/null)
  fi
  [ -n "$line" ] || return 1
  echo "$line" | awk -v f="$2" '{print $f}'
}

proc_native() {   # <pid this shell knows: $$, $!>
  if [ "$_proc_win" = 1 ]; then cat "/proc/$1/winpid" 2>/dev/null; else echo "$1"; fi
}

proc_started() {   # <pid>
  if [ "$_proc_win" = 1 ]; then _proc_lookup "$1" 3
  else LC_ALL=C ps -o lstart= -p "$1" 2>/dev/null | sed 's/^ *//;s/ *$//'
  fi
}

proc_alive() {   # <pid> <recorded start time>
  local now_started
  [ -n "$1" ] && [ -n "$2" ] || return 1
  if [ "$_proc_win" != 1 ]; then kill -0 "$1" 2>/dev/null || return 1; fi
  now_started=$(proc_started "$1")
  [ -n "$now_started" ] && [ "$now_started" = "$2" ]
}

proc_ancestors() {   # [max, default 12] — $$ first, one pid per line, nearest ancestor next
  local max=${1:-12} n=0 p=$$ c=$$
  if [ "$_proc_win" = 1 ]; then
    while [ "$n" -lt "$max" ] && [ -r "/proc/$p/winpid" ]; do
      c=$p
      cat "/proc/$p/winpid"; n=$((n + 1))
      p=$(cat "/proc/$p/ppid" 2>/dev/null)
      [ "${p:-1}" -gt 1 ] || break
    done
    p=$(proc_native "$c")
    while [ "$n" -lt "$max" ]; do
      p=$(_proc_lookup "$p" 2) || break
      [ "${p:-0}" -gt 4 ] || break   # 0 idle, 4 System
      echo "$p"; n=$((n + 1))
    done
  else
    while [ "$n" -lt "$max" ] && [ "${p:-1}" -gt 1 ]; do
      echo "$p"; n=$((n + 1))
      p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')
    done
  fi
}

# Run as a command (not sourced): one query, for fixtures and debugging.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    (native) [ -n "${2:-}" ] && proc_native "$2" ;;
    (started) [ -n "${2:-}" ] && proc_started "$2" ;;
    (ancestors) proc_ancestors ;;
    (*) echo "usage: proc.sh native <pid> | started <pid> | ancestors" >&2; exit 64 ;;
  esac
fi
