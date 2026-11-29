#!/bin/bash
# The CTC + IM2 daisy chain of the Easy Z80 profile (sim/tests/ctc_test.asm as ROM page 0, ~25 ms
# of the model): expect "T=000B S=0003 B=0000" or so (CTC ticks ~11, three typed characters, no
# stray vector).
set -e
cd "$(dirname "$0")/.."
sim/tests/build.sh
sim/run_machine.sh --profile 3 --rom 0x200000:sim/build/tests/ctc_test.bin --ms 25 --key "3:abc"
