# Sourced by the suites that run many jobs at once (run_tests.sh, replay_corpus.sh, render_check.sh,
# inspection.sh; editor_compare/runner.py does the same in Python): together they leave HEADROOM threads free
# (default a quarter of them, at least 2), counting every suite and anything else running at the same time.
# BUSY is the higher of the 1-minute load average and the number of processes running right now, since the load
# average takes a minute to see a new job. A suite starts a job only while BUSY is below LOAD_MAX, except its
# first one, so it never waits forever behind other work.
NPROC=$(nproc)
HEADROOM=${HEADROOM:-$(( NPROC / 4 > 2 ? NPROC / 4 : 2 ))}
LOAD_MAX=$(( NPROC - HEADROOM > 1 ? NPROC - HEADROOM : 1 ))
busy() {
  local load now
  load=$(cut -d. -f1 /proc/loadavg)
  now=$(awk '/^procs_running/ { print $2 - 1 }' /proc/stat)
  echo $(( load > now ? load : now ))
}
wait_slot() {  # until fewer than JOBS jobs of this suite run and BUSY is below LOAD_MAX
  while true; do
    local running
    running=$(jobs -rp | wc -l)
    if [ "$running" -ge "$JOBS" ]; then wait -n
    elif [ "$running" -gt 0 ] && [ "$(busy)" -ge "$LOAD_MAX" ]; then sleep 1
    else return; fi
  done
}
