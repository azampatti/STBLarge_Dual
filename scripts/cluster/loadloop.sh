#!/bin/bash
# Load the model N times with library LIB; report each load's time or "STUCK" (killed after 60 s).
# usage: loadloop.sh LIB MODEL_DIR N [pause seconds between loads]   (run from the repository's root, with its .venv)
LIB=$1; S=$2; N=${3:-8}; PAUSE=${4:-0}
ok=0; stuck=0
for i in $(seq $N); do
  STBL_CACHE_MAX_GIB=4 timeout -s KILL 60 .venv/bin/python -I -c "
import ctypes, sys, time
lib = ctypes.CDLL(sys.argv[1]); lib.stbl_open.restype = ctypes.c_void_p
err = ctypes.create_string_buffer(512); t = time.time()
m = lib.stbl_open(sys.argv[2].encode(), 512, 0, err, 512)
print('load %d: %s in %.1f s' % (int(sys.argv[3]), 'ok' if m else 'FAILED ' + err.value.decode(), time.time() - t)); sys.stdout.flush()
import os; os._exit(0)" $LIB $S $i 2>/dev/null
  rc=$?; if [ $rc = 137 ]; then echo "load $i: STUCK (killed at 60 s)"; stuck=$((stuck+1)); else ok=$((ok+1)); fi
  sleep $PAUSE
done
echo "RESULT $(basename $LIB): $ok ok, $stuck stuck of $N"
