# Sourced by the suites that run many jobs at once (run_tests.sh, replay_corpus.sh, render_check.sh,
# inspection.sh; editor_compare/runner.py does the same in Python): together they leave HEADROOM threads free
# (default a quarter of them, at least 2), counting every suite and anything else running at the same time.
# BUSY is the higher of the 1-minute load average and the number of processes running right now, since the load
# average takes a minute to see a new job. A suite starts a job only while BUSY is below LOAD_MAX, except its
# first one, so it never waits forever behind other work, and only SETTLE seconds (default 3) after its last
# start, so that job's threads count before the next one starts. Game windows render in software (Mesa's
# llvmpipe), each with as many threads as it is given: cap_game_threads gives each of JOBS windows its share
# of LOAD_MAX (LP_NUM_THREADS).
NPROC=$(nproc)
HEADROOM=${HEADROOM:-$(( NPROC / 4 > 2 ? NPROC / 4 : 2 ))}
LOAD_MAX=$(( NPROC - HEADROOM > 1 ? NPROC - HEADROOM : 1 ))
SETTLE=${SETTLE:-3}
LAST_START=0
busy() {
  local load now
  load=$(cut -d. -f1 /proc/loadavg)
  now=$(awk '/^procs_running/ { print $2 - 1 }' /proc/stat)
  echo $(( load > now ? load : now ))
}
wait_slot() {  # until fewer than JOBS jobs of this suite run, the last started SETTLE ago and BUSY is below LOAD_MAX
  while true; do
    local running
    running=$(jobs -rp | wc -l)
    if [ "$running" -ge "$JOBS" ]; then wait -n
    elif [ "$running" -gt 0 ] && [ $(( $(date +%s) - LAST_START )) -lt "$SETTLE" ]; then sleep 1
    elif [ "$running" -gt 0 ] && [ "$(busy)" -ge "$LOAD_MAX" ]; then sleep 1
    else LAST_START=$(date +%s); return; fi
  done
}
cap_game_threads() {  # after JOBS is set: each game window's rendering threads
  export LP_NUM_THREADS=$(( LOAD_MAX / JOBS > 1 ? LOAD_MAX / JOBS : 1 ))
}
