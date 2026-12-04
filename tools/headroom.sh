# Sourced by tools that run jobs in parallel to leave HEADROOM threads free
# (docs/tools.md); run alone, it prints LOAD_MAX for the Python tools
NPROC=$(nproc)
HEADROOM=${HEADROOM:-$(( NPROC / 4 > 2 ? NPROC / 4 : 2 ))}
LOAD_MAX=$(( NPROC - HEADROOM > 1 ? NPROC - HEADROOM : 1 ))
START_LIMIT=${START_LIMIT:-30}
STARTED_ONE=0
busy() {  # the load average lags a minute, so running processes count too
  local load now
  load=$(cut -d. -f1 /proc/loadavg)
  now=$(awk '/^procs_running/ { print $2 - 1 }' /proc/stat)
  echo $(( load > now ? load : now ))
}
runs() {  # PID: it ended, ran a command in its place, or started a child
  local comm
  comm=$(cat "/proc/$1/comm" 2> /dev/null) || return 0
  [ "$comm" != "$(cat /proc/$$/comm)" ] || pgrep -P "$1" > /dev/null
}
wait_runs() {  # until the job begun last ($!) runs; past START_LIMIT s, exit 2
  local deadline=$(( SECONDS + START_LIMIT ))
  until runs "$!"; do
    [ "$SECONDS" -lt "$deadline" ] || { echo "job $! did not start in ${START_LIMIT} s"; exit 2; }
    sleep 0.1
  done
}
wait_slot() {  # until the last job runs, < JOBS run and busy < LOAD_MAX
  [ "$STARTED_ONE" = 1 ] && wait_runs
  while true; do
    local running
    running=$(jobs -rp | wc -l)
    if [ "$running" -ge "$JOBS" ]; then wait -n
    elif [ "$running" -gt 0 ] && [ "$(busy)" -ge "$LOAD_MAX" ]; then sleep 1
    else STARTED_ONE=1; return; fi
  done
}
cap_game_threads() {  # after JOBS is set: each llvmpipe window's share of LOAD_MAX
  export LP_NUM_THREADS=$(( LOAD_MAX / JOBS > 1 ? LOAD_MAX / JOBS : 1 ))
}
if [ "${BASH_SOURCE[0]}" = "$0" ]; then echo "$LOAD_MAX"; fi
