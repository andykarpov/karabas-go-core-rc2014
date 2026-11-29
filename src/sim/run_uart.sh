#!/bin/bash
# The 16450 of the Zeta SBC profile (sim/tests/uart_test.asm as ROM bank 0, a few seconds): expect
# "ZETA bcd." on the terminal line, then "[B ZETA bcd.]" with the USB serial port (--zeta-usb).
set -e
cd "$(dirname "$0")/.."
sim/tests/build.sh
echo "== terminal"
sim/run_machine.sh --profile 6 --rom 0x380000:sim/build/tests/uart_test.bin --ms 12 --key "3:abc"
echo "== usb"
sim/run_machine.sh --profile 6 --zeta-usb --rom 0x380000:sim/build/tests/uart_test.bin --ms 12 --usb "3:abc"
