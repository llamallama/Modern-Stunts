# Sourced by every tool that runs jobs in parallel: together they leave HEADROOM
# threads free (docs/tools.md). Run on its own, it prints LOAD_MAX and SETTLE
# for the Python tools (runner.py, gallery.py)
NPROC=$(nproc)
HEADROOM=${HEADROOM:-$(( NPROC / 4 > 2 ? NPROC / 4 : 2 ))}
LOAD_MAX=$(( NPROC - HEADROOM > 1 ? NPROC - HEADROOM : 1 ))
SETTLE=${SETTLE:-3}
LAST_START=0
busy() {  # the load average lags a minute, so running processes count too
  local load now
  load=$(cut -d. -f1 /proc/loadavg)
  now=$(awk '/^procs_running/ { print $2 - 1 }' /proc/stat)
  echo $(( load > now ? load : now ))
}
wait_slot() {  # until < JOBS run, the last began SETTLE ago and busy < LOAD_MAX
  while true; do
    local running
    running=$(jobs -rp | wc -l)
    if [ "$running" -ge "$JOBS" ]; then wait -n
    elif [ "$running" -gt 0 ] && [ $(( $(date +%s) - LAST_START )) -lt "$SETTLE" ]; then sleep 1
    elif [ "$running" -gt 0 ] && [ "$(busy)" -ge "$LOAD_MAX" ]; then sleep 1
    else LAST_START=$(date +%s); return; fi
  done
}
cap_game_threads() {  # after JOBS is set: each llvmpipe window's share of LOAD_MAX
  export LP_NUM_THREADS=$(( LOAD_MAX / JOBS > 1 ? LOAD_MAX / JOBS : 1 ))
}
if [ "${BASH_SOURCE[0]}" = "$0" ]; then echo "$LOAD_MAX $SETTLE"; fi
