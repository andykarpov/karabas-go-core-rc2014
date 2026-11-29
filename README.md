# RC2014 core for Karabas Go / Mini / Mini G

An [RC2014](https://rc2014.co.uk/) modular Z80 computer for the Karabas Go board family (Xilinx Spartan-6 XC6SLX25): the Z80 with the usual RC2014 cards and a built-in VT100 terminal on HDMI. Runs RomWBW (CP/M 2.2, CP/M 3, ZSDOS, BASIC, Forth, games), Fuzix, SCM and NASCOM BASIC. Profiles also make it the Z80 single board computers of Sergey Kiselev: Easy Z80, Tiny Z80, Z80-512K and Zeta SBC (with its floppy controller).

Status: built for Karabas Go, Mini and Mini G (`src/rc2014.kg`, one file for all three); checked on Mini G, Go and Mini have not run on a board yet. The plan and the history are in `docs/PLAN.md` (Russian), a Russian README is `README.ru.md`.

## The machine

| Card | Ports |
|---|---|
| Z80 at 7.3728 MHz (OSD *CPU*: 14.7456 MHz) | |
| 512K ROM + 512K RAM (RomWBW), Pageable ROM + 64K RAM (Classic), 8K ROM + 32K RAM (Mini) | 78-7C / 38 |
| SIO/2 (or ACIA, OSD *Serial*) | 80-83 |
| Compact Flash (8-bit IDE): an image on the SD card or the CF card of the board | 10-17 |
| DS1302 real time clock (the clock of the board) | C0 |
| TMS9918A video (16K VRAM) | 98-99 |
| YM2149 sound (Ed Brindley module, 1.79 MHz) | D8 / D0 |
| SN76489 sound module (two chips: left, right; 3.58 MHz) | FF / FB |
| Second SIO/2: channel A = the ESP8266 Wi-Fi module of the board (OSD *Wi-Fi*) | 84-87 |
| 8242 PS/2 keyboard controller (the keyboard of the TMS console) | 60 / 64 |
| Joystick module (two USB / Sega pads) | 01 / 02 |
| Front panel switches | 00 |

The ROMs are inside `rc2014.kg`: RomWBW 3.6 (our build `RCZ80_kg`: RCZ80_std with the TMS9918, keyboard, YM2149 and SN76489 drivers), the RC2014 factory ROMs with SCM (Classic) and BASIC (Mini), and the stock RomWBW 3.6.0 ROMs of the Kiselev boards.

### The boards of Sergey Kiselev (OSD *Profile*)

| | Easy Z80 | Tiny Z80 | Z80-512K | Zeta SBC |
|---|---|---|---|---|
| ROM (RomWBW 3.6.0) | `EZZ80_easy_std` | `EZZ80_tiny_std` | `RCZ80_skz_std` | `ZETA_std` |
| Z80 | 10 MHz | 16 MHz (Z84C15) | 7.3728 MHz | 8 MHz |
| Memory | 512K ROM + 512K RAM, pages 78-7C | as Easy Z80 | as Easy Z80 | 512K + 512K, RAM bank 78, ROM bank 7C (MM_SBC) |
| Serial | SIO/2 at 80-83 (Zilog order) | SIO at 18-1B | SIO/2 at 80-83 | 16450 UART at 68-6F |
| Interrupts | CTC at 88-8B, IM2 | CTC at 10-13, IM2 | IM1 | none |
| Disks | CF at 10 | CF at 90 | CF at 10 | floppy controller at 36-3A (images; real drives on Go) |
| Clock | DS1302 at C0 | DS1302 at C0 | DS1302 at C0 | DS1302 at 70 |

The console is the built-in terminal; the second serial channel (SIO B) is the USB serial port. The Zeta has one UART: OSD *Zeta UART* puts it on the terminal or on the USB serial port. Its terminal line runs at 115200 bps whatever RomWBW sets (38400 in `ZETA_std`). The Zeta probes for its ParPortProp board at boot: about 4 seconds, then `PPP: NOT PRESENT` (the same on a real Zeta without it).

## Using the core

- **Profile** (OSD): *RomWBW 512K*, *Classic* (SCM, BASIC, CP/M from CF), *Mini* (BASIC 32K on the ACIA), *Easy Z80*, *Z80-512K*, *Tiny Z80*, *Zeta SBC* (see above). A change resets the machine. *CPU*: *Standard* (the clock of the profile) or 14.75 MHz (not for Tiny Z80, always 16 MHz).
- **Floppy A / B** (Zeta SBC, Menu+F3 / F4): raw 1.44 MB / 720 KB disk images (`.img`, for example the RomWBW `fd144_*.img`) in `/rc2014`. At the RomWBW boot loader unit 2 is FD0 (`2` boots CP/M from it); `FDU` is the floppy utility. On Karabas Go a drive item can also be a real drive on the floppy connector (not yet tested on a board).
- **Console** (OSD, Menu+C): *Terminal* = the built-in VT100 on the serial line (SIO/2 A or ACIA), the USB keyboard goes to the terminal; *TMS9918* = the picture of the TMS9918 and the keyboard on the 8242: RomWBW then starts its console there (the front panel reads SW_CRT). *Colour* sets the colour of the terminal: amber, green or white.
- **Second serial port**: SIO/2 channel B is the second USB serial port of the board ("Karabas core serial", `/dev/serial/by-id/usb-Karabas_Go_*-if02` on Linux; firmware with two CDC ports). In RomWBW it is SIO1: `I 1` at the boot loader moves the console there, `XM` transfers files.
- **CF card** (Menu+F1): a disk image (`.img`, `.hdf`) in `/rc2014` on the SD card, for example the RomWBW `hd1k` images (`hd1k_prefix.dat` + slices). *CF source* = *Card* uses the CF card in the slot of the board instead (be careful: the core writes to it like the machine does).
- **Wi-Fi** (OSD, *Off* by default): the ESP8266 of the board (AT firmware, 115200 bps) on channel A of the second SIO/2 at 84 (RomWBW SIO2, Fuzix tty7 with the TMS console, tty3 with the terminal). *Off* keeps the module silent: its AT echo and the echo of an open Fuzix tty send each other the same characters forever, and Fuzix slows down to a crawl. With *On* in Fuzix, turn the echo of the port off first: `cat /dev/tty7 &`, `stty -echo -ixon </dev/tty7` (the boot noise of the module may hold XOFF), then `echo AT >/dev/tty7` answers `OK`. The core keeps 1 KB of what the module sends (Fuzix has no RTS flow control on the SIO).
- **Fuzix**: unpack `src/roms/fuzix/rc2014_fuzix.img.xz` (a 40 MB CF image, Fuzix 0.5 built by `src/tools/rc2014_fuzix.sh`) into `/rc2014`, choose it as *CF card*, type `2` at the RomWBW boot loader, then `hda1` at `bootdev:` and log in as `root`. Its timer is the TMS9918 frame interrupt. With *Console* = *TMS9918* Fuzix runs on the TMS screen with the keyboard (tty1-4), with *Terminal* on the terminal (tty1); tty2 / tty6 is the second USB serial port. Leave it with `shutdown` (or answer the questions of `fsck` at the next boot).
- **Time**: the DS1302 reads and sets the clock of the board (RomWBW `RTC`, `TIME` in ZSDOS).
- **Reset**: Menu+F12.

## Building

ISE 14.7: `cd src; make minig` (or `go`, `mini`). The RomWBW ROM: `src/tools/rc2014_romwbw.sh <work dir>` (needs gcc, srecord, libncurses-dev), then rebuild the `.kg` (`python3 make_core.py core.json rc2014.kg`). Simulation of the machine: `src/sim/run_machine.sh` (Verilator + GHDL), the cards of the TMS / YM2149 / 8242: `src/sim/run_f3.sh`; the CTC and IM2: `run_ctc.sh`; the 16450: `run_uart.sh`; the floppy controller: `run_fdc.sh <1.44 MB image copy>`. The stock ROMs: `src/tools/rc2014_roms.sh <work dir>`.

## Licence

The files written for this core are GPL-3.0 (see [LICENSE](LICENSE)). Imported files keep the licence in their headers:

- T80 (Daniel Wallner, MiSTer fixes): BSD-style;
- vdp18 (Arnim Läuger): GPL-2.0;
- JT49, JT89 (Jose Tejada): GPL-3.0;
- the VT100 terminal pdp2011 / vt10x (Sytse van Slooten), in the version of [tsybulin/karabas-go-core-pdp2026](https://github.com/tsybulin/karabas-go-core-pdp2026): **non-commercial use only**;
- afifo (Dan Gisselquist): GPL-3.0;
- the floppy controller `floppy.v`, `simple_fifo.v` (Aleksander Osman, Alexey Melnikov: ao486 / MiSTer PCXT): BSD-2-Clause; its glue `pcxt_fdd*.v`, `mfm_*.v` from karabas-go-core-pcxt: GPL-3.0;
- RomWBW (Wayne Warthen and contributors): AGPL-3.0, a separate program in the `.kg`;
- Fuzix (Alan Cox and contributors): GPL-2.0, the disk image in `src/roms/fuzix` (sources: the commits in `rc2014_fuzix.txt`);
- SCM (Steve Cousins), NASCOM BASIC (Microsoft, Grant Searle): as distributed by RC2014.

RC2014 is a trademark of Spencer Owen. This project is not affiliated with RC2014. Easy Z80, Tiny Z80, Z80-512K and Zeta SBC are open hardware designs of Sergey Kiselev ([github.com/skiselev](https://github.com/skiselev)); this project is not affiliated with him.
