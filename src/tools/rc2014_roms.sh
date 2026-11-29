#!/bin/bash
# rc2014_roms.sh: the stock ROM images of the .kg (roms/kg, kept in git):
#   classic.rom RC2014 Factory 24886009.BIN (64K, SCM)       -> SRAM 0x100000
#   mini.rom    RC2014 Factory R0000009.BIN (64K, BASIC)     -> SRAM 0x110000
#   easyz80.rom RomWBW v3.6.0 EZZ80_easy_std.rom (512K)     -> SRAM 0x200000 (Easy Z80)
#   skz.rom     RomWBW v3.6.0 RCZ80_skz_std.rom (512K)      -> SRAM 0x280000 (Z80-512K)
#   tinyz80.rom RomWBW v3.6.0 EZZ80_tiny_std.rom (512K)     -> SRAM 0x300000 (Tiny Z80)
#   zeta.rom    RomWBW v3.6.0 ZETA_std.rom (512K)           -> SRAM 0x380000 (Zeta SBC)
# romwbw.rom (SRAM 0x000000) is our own RomWBW build RCZ80_kg: tools/rc2014_romwbw.sh.
#   tools/rc2014_roms.sh <work dir>   (the work dir of tools/emu_ref.sh can be reused)
set -e -o pipefail
W=${1:?work dir}
HERE=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$W" "$HERE/roms/kg"
cd "$W"
[ -d RC2014 ] || git clone -q --depth 1 https://github.com/RC2014Z80/RC2014.git
if [ ! -f romwbw/Binary/EZZ80_easy_std.rom ] || [ ! -f romwbw/Binary/RCZ80_skz_std.rom ] || [ ! -f romwbw/Binary/EZZ80_tiny_std.rom ] || [ ! -f romwbw/Binary/ZETA_std.rom ]; then
	mkdir -p romwbw
	[ -f romwbw/RomWBW-v3.6.0-Package.zip ] || gh release download -R wwarthen/RomWBW v3.6.0 -p 'RomWBW-v3.6.0-Package.zip' -D romwbw --clobber
	(cd romwbw && unzip -q -o RomWBW-v3.6.0-Package.zip 'Binary/EZZ80_easy_std.rom' 'Binary/RCZ80_skz_std.rom' 'Binary/EZZ80_tiny_std.rom' 'Binary/ZETA_std.rom')
fi
cp RC2014/ROMs/Factory/24886009.BIN "$HERE/roms/kg/classic.rom"
cp RC2014/ROMs/Factory/R0000009.BIN "$HERE/roms/kg/mini.rom"
cp romwbw/Binary/EZZ80_easy_std.rom "$HERE/roms/kg/easyz80.rom"
cp romwbw/Binary/RCZ80_skz_std.rom "$HERE/roms/kg/skz.rom"
cp romwbw/Binary/EZZ80_tiny_std.rom "$HERE/roms/kg/tinyz80.rom"
cp romwbw/Binary/ZETA_std.rom "$HERE/roms/kg/zeta.rom"
(cd "$HERE/roms/kg" && sha1sum classic.rom mini.rom easyz80.rom skz.rom tinyz80.rom zeta.rom)
