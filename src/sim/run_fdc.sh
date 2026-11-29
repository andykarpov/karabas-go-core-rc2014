#!/bin/bash
# The floppy controller of the Zeta SBC profile (sim/tests/fdc_test.asm as ROM bank 0, drive A = a
# 1.44 MB image FILE, written by the test: give a copy). Expect "S0=20 P=00", two "R 0x 00 00:"
# lines with the first bytes of C0 H0 R1 (LBA 0) and C1 H1 R2 (LBA 55) of the image, "W 00 00 00"
# and "V 00".
#   sim/run_fdc.sh <1.44 MB image copy>
set -e
cd "$(dirname "$0")/.."
IMG=${1:?image}
sim/tests/build.sh
sim/run_machine.sh --profile 6 --rom 0x380000:sim/build/tests/fdc_test.bin --fd "$IMG" --ms 400
