# План ядра RC2014 для Karabas Go / Mini / Mini G

Цель: модульный Z80-компьютер [RC2014](https://rc2014.co.uk/) с периферией, которая под него выпускается, на платах Karabas (XC6SLX25, ISE 14.7). Своё ядро: на шине RC2014 стоят обычные микросхемы, их модели у нас уже есть. Ядра RC2014 для MiSTer / MiST на 2026-11-18 не нашлось, есть только FPGA-платы для шины (TMS9918 + AY на Tang Nano, V9958).

## Решения пользователя (2026-11-18)

- Процессор Z80 (T80). Z180 и eZ80 потом, в беклоге.
- Три профиля в OSD: **RomWBW 512K** (основной), **Classic** (SCM + NASCOM BASIC, CP/M с CF), **Mini / Micro** (BASIC 32K на ACIA).
- Консоль по умолчанию — встроенный в FPGA терминал VT100 на SIO A / ACIA, вывод на HDMI, клавиатура USB в терминал. TMS9918 — в Ф3.
- ROM (SCM, BASIC, RomWBW) встроены в `.kg`.
- Имя ядра `rc2014`, репозиторий karabas-go-core-rc2014, публичный.

## Блоки и откуда они

| Модуль RC2014 | У нас |
|---|---|
| Z80 7,3728 МГц | T80 |
| Pageable ROM, 64K RAM, 512K ROM + 512K RAM (банки) | SRAM платы 4 МБ |
| Serial I/O (ACIA 68B50), Dual Serial (SIO/2) | свои блоки |
| Compact Flash (8-битный IDE) | `hdf_ata.v` + `img_sdc` из modules (образ на SD1 через прошивку) |
| RTC DS1302 | свой блок, время от прошивки (`kg_mcu_rtc`) |
| Z80 CTC | свой блок (таймер и прерывания для Fuzix / RomWBW) |
| TMS9918A (J.B. Langston) | `vdp18` из core-msx |
| YM2149 (Ed Brindley) | `jt49` из core-msx |
| Джойстики | геймпады USB через прошивку |
| Терминал (Pi Zero / Pico VGA) | терминал VT100 из [tsybulin/karabas-go-core-pdp2026](https://github.com/tsybulin/karabas-go-core-pdp2026) 0f5a071 (pdp2011 vt10x, Sytse van Slooten, некоммерческая лицензия; у tsybulin клавиатура скан-кодами через FIFO `afifo.v` (Gisselquist, GPL-3), окно 640 пикселей, цвета amber / green / white) — решение пользователя 2026-11-18 вместо копии из core-vt100 |
| Второй последовательный порт | SIO B → `kg_mcu_uart` (мост через MCU), XMODEM с ПК |

Эталон для проверки — эмулятор Alan Cox [EmulatorKit](https://github.com/etchedpixels/emulatorkit) `rc2014`: 512K, ACIA, SIO/2, CTC, CF, DS1302, TMS9918A (без спрайтов). Трассы загрузки и снимки экрана сверяем с ним.

Софт: SCM (Steve Cousins), NASCOM BASIC (Grant Searle / Spencer Owen), RomWBW 3.6 (`RCZ80_std`: нужен модуль 512K, ACIA и SIO определяет сам), CP/M 2.2 / CP/M 3 / ZSDOS / Fuzix на CF, загрузчик MSX8 (игры MSX на TMS + AY).

## Плата

XC6SLX25: 15 032 LUT6, 30 064 FF, 52 RAMB16. SRAM 4 МБ, SDRAM 32 МБ. Вход 50 МГц. Z80 7,3728 МГц (ACIA: 7,3728 / 64 = 115 200 бод), турбо 14,7456 МГц — пункт OSD.

## Фазы

### Ф0 — исследование и замер (ветка f0-measure)

- [x] Карта портов и памяти из исходников RomWBW (cb887a1, 2026-11-17, `Source/HBIOS/cfg_RCZ80.asm`, драйверы). Таблица ниже.
- [x] Набор ROM для трёх профилей (RC2014Z80/RC2014 6eea458, `ROMs/Factory`), лицензии ниже. Образы CF — в Ф2.
- [x] Эталон EmulatorKit `rc2014` (etchedpixels b145b90 + `src/tools/emulatorkit-fp.patch`): `src/tools/emu_ref.sh <рабочий каталог>` собирает его, скачивает ROM / RomWBW 3.6 и пишет вывод консоли в `src/sim/ref/*.txt`. Прогоны 2026-11-18: **mini** — «Z80 BASIC Ver 4.7b … 32382 Bytes free», `PRINT 2+2` = 4; **classic** — SCM 1.0.0 на SIO/2, справка `?`; **romwbw_rom** — HBIOS 3.6.0 (Z2 MMU, 512K / 512K, ACIA, DS1302), загрузчик, `c` → CP/M 2.2, `dir b:` (ROM-диск); **romwbw_cf** — CF «ATA 8-BIT LBA 504MB» (образ `hd1k_combo.img`), загрузка с юнита 2, CP/M 2.2, `dir` A:.
  - Порт 00 (переключатели передней панели) в эмуляторе читается как 0x78 (SEC + AUTO + DISK + FLOP) — RomWBW уводит консоль на второй порт. Патч: значение из `RC_FP`, в ядре там 00 (позже — пункт OSD).
  - RomWBW на SIO/2 в эмуляторе при вводе печатает «+++ BAD INT» (эмулятор держит прерывание SIO до RETI в IM1): эталоны RomWBW сняты на ACIA, SIO проверим своей симуляцией.
  - Эмулятор идёт в реальном времени и теряет символы, если слать их быстро: ввод по 0,3 с на символ.
- [x] XST на xc6slx25 (`make measure-all`, `make measure-vt`): цифры ниже.

#### Порты (RomWBW `RCZ80`, модули RC2014)

| Порт | Устройство |
|---|---|
| 00 | Digital I/O / front panel LED и кнопки (`FPLED_IO`, `FPSW_IO`) |
| 0E | статусный LED (`LEDPORT`) |
| 10-17 | CF (IDE, `IDEMODE_RC`, 8-битный режим) |
| 20-23 | PPIDE (не берём) |
| 38 | pageable ROM: запись = ROM выкл. (Classic) |
| 60 / 64 | 8242 PS/2 клавиатура (`TMSMODE_MSXKBD`) |
| 78-7B | Z2: страницы 16K для окон 0000 / 4000 / 8000 / C000 (только запись), 0-31 ROM, 32-63 RAM |
| 7C | Z2: включение страниц (бит 0) |
| 80-83 | ACIA 68B50 (80 ctl / 81 data) **или** SIO/2 №1 (`SIOMODE_RC`: 80 A ctl, 81 A data, 82 B ctl, 83 B data) |
| 84-87 | SIO/2 №2 |
| 88-8B | Z80 CTC |
| 98 / 99 | TMS9918A (`TMSMODE_MSX`) |
| C0 | DS1302 (`RTCIO`, bit-bang) |
| D8 / D0 | YM2149 (`AYMODE_RC2014`: D8 выбор регистра, D0 данные) |

`RCZ80_std` (готовый ROM): 7,3728 МГц, IM1, ACIA и SIO определяет сам, DS1302 вкл., **TMS, AY и CTC выключены**. Для Ф2 / Ф3 собираем свой конфиг `RCZ80_kg` (`CTCENABLE`, `TMSENABLE` + `TMSMODE_MSXKBD`, `AYENABLE`) — сборка RomWBW под Linux, проверить в Ф2.

#### ROM профилей

| Профиль | ROM | Что внутри |
|---|---|---|
| Mini | `R0000009.BIN` (64K, банк 0) | MS BASIC 32K для ACIA с 0000, RAM 8000-FFFF |
| Classic | `24886009.BIN` или `R0881099.BIN` (64K, 8 банков по 8K, выбор A13-A15) | SCM 1.x (банки 88), BASIC SIO / ACIA, CP/M Monitor с CF на 10; pageable ROM (38) + 64K RAM |
| RomWBW | RomWBW 3.6 `RCZ80_std.rom` (512K, из релиза GitHub) или `ROMs/Factory/RomWBW/RC_*.512k.rom` | HBIOS, CP/M 2.2, ZSDOS, ROM-диск и RAM-диск, BASIC, Forth, монитор |

Лицензии: RomWBW — AGPL-3 (бинарник в `.kg` = отдельная программа рядом с ядром GPL-3, исходники открыты). SCM (Steve Cousins) — свободное распространение. MS BASIC (NASCOM, правка Grant Searle) — «copyright of their respective owners», RC2014 распространяет его сам; кладём в `.kg` как RC2014 (некоммерческий проект, решение пользователя «ROM в .kg»).

#### Замер XST (xc6slx25-2, 2026-11-18)

| Что | LUT | FF | RAMB16 | DSP48 | XST Fmax |
|---|---|---|---|---|---|
| Всё вместе (`rc2014_measure`): T80, Z2 512K, vdp18 + VRAM 16K в BRAM, jt49, hdf_ata, vt_term | 7 296 (48 %) | 2 445 | 20 (+1 RAMB8) | 3 | 41,7 МГц |
| Терминал vt_term отдельно (pdp2011 vt10x: внутри PDP-11 с прошивкой терминала) | 3 272 (21 %) | 946 | 11 | — | 37,0 МГц |

Оценка ядра Mini G: 7,3k + ACIA / SIO/2 / CTC / DS1302 / 8242 (~1,0k, пишем сами) + обвязка платы (`kg_mcu2`, OSD, HDMI, звук, ~2,5k) ≈ **10,8k LUT (72 %)**, ~24 RAMB16. Влезает с запасом. Z80 на 7,37 / 14,74 МГц, терминалу нужно 10 МГц (PDP-11) и 50 МГц (развёртка) — частоты XST подходят.

Терминал — почти половина логики. Если в Ф1 понадобится место или своя развёртка 720×576, то запасной вариант — свой текстовый терминал VT100 (~1k LUT); пока берём готовый vt10x.

Ещё к Ф2: `hdf_ata` — 16-битная шина IDE; RomWBW работает с CF в 8-битном режиме (SET FEATURES 01h), `hdf_ata` эту команду принимает без действия — нужен 8-битный режим данных (обёртка или параметр модуля).

### Ф1 — Mini G, первый запуск (ветка f1-minig)

Верх платы на kg_* (`kg_mcu2`: OSD, клавиатура, загрузка ROM из `.kg` в SRAM), Z80, банки ROM / RAM трёх профилей, ACIA + SIO/2, терминал VT100 на HDMI (синхросигналы всегда есть), клавиатура USB → терминал → RX последовательного порта. Симуляция загрузки (Verilator / ghdl) против эталона из Ф0.
Цель: приглашение SCM, `Ok` у BASIC, загрузчик RomWBW и CP/M с ROM-диска.

Сделано (ветка f1-minig):
- `rtl/karabas/rc2014_machine.v`: T80s, такты Z80 7,3728 / 14,7456 МГц и последовательный такт 7,3728 МГц — фазовые аккумуляторы на 50 МГц; карты памяти профилей (RomWBW: Z2 78-7C; Classic: pageable ROM 38, ROM 16K = банк 2 образа 24886009; Mini: ROM 8K + RAM 32K); порт 00 читается 00, пустые порты FF.
- `rc2014_acia.v` (MC68B50 80-81), `rc2014_sio.v` (SIO/2 80-83, WR0-WR5, RR0-RR2, FIFO 3, прерывания IM1, вектор IM2 без daisy chain), `rc2014_ser.v` (линия 8N1).
- `rc2014_mem.v` (SRAM, загрузчик ROM), `rc2014_clocks.v` (один PLL: 50 / 25 / 125 / 10 / 8,3 МГц), `karabas_minig_top.v`.
- Терминал tsybulin: 640×480 60 Гц (его развёртка, пиксель 25 МГц), монохромный, цвет из OSD; звонок терминала → PCM5102 и HDMI.
- ROM: `tools/rc2014_roms.sh` → `roms/kg/{romwbw,classic,mini}.rom`.
- Симуляция `sim/run_machine.sh` (Verilator, T80s через `ghdl --synth`, `sim/sim_machine.cpp`: SRAM, линия 115200 в обе стороны, `--key`): **mini** — «Z80 BASIC Ver 4.7b … 32382 Bytes free», `PRINT 2+2` = 4 (как эталон); **classic** на SIO/2 — SCM 1.0.0, `?` выводит справку (как эталон; SCM сначала ~190 мс гоняет огни на порту 00); **RomWBW** на SIO/2 (IM1, прерывания SIO) — HBIOS 3.6.0, «Z80 @ 7.372MHz … Z2 MMU, 512KB ROM, 512KB RAM», SIO0 / SIO1 115200, загрузчик, `c` → «CP/M-80 v2.2, 54.0K TPA» за 4,5 с модели (~3 мин), без «BAD INT» эмулятора; DSRTC пока NOT PRESENT (Ф2). Скорость модели ~20 мс модельного времени в секунду.

На плате (Mini G, 2026-11-18/19), сборки 26111870-26111877:
- 26111870: RomWBW на SIO/2 → CP/M с ROM-диска сразу; Classic и Mini — печатный «мусор» в баннерах.
- Причина: в `kl11.vhd` терминала pdp2026 делитель выборки на 1 длиннее (`cdc <= clkdiv-1`: 115200 → 111607 бод), приёмник терял кадр на символах вплотную; исправлено (`karabas:`), автор pdp2026 извещён пользователем. Включён silo приёмника (`rtscts => 1`), RTS `kl11` выведен из `vt.vhd` (был не подключён).
- ACIA: статус 00 во время master reset (RomWBW так находит 6850).
- Турбо 14,75 МГц падал: T80 защёлкивает данные чтения в T2, через такт Z80 после MREQ, а /OE SRAM открывался по MREQ — теперь /OE открыт всегда, кроме записи (`rc2014_mem.v`).
- На турбо при прокрутке терялись символы: прошивка терминала шлёт XOFF (счётчик в DEBUG_DATA: 8 за три справки SCM), SCM / BASIC его не знают → `rc2014_xonxoff.v` держит передатчики линии терминала по XOFF / RTS и вынимает XON / XOFF из линии к машине (^S / ^Q с клавиатуры тоже ставят вывод на паузу).
- 26111877: Classic SCM `?` ×3 с прокруткой на 14,75 МГц чисто; RomWBW SIO/2 и ACIA → CP/M, `dir b:`; Mini BASIC (32382 Bytes free, FOR, PRINT); цвета Amber / Green; OSD (кадр показан пользователю).

| Сборка | LUT | Slices | RAMB16 | Время |
|---|---|---|---|---|
| 26111877 Mini G | 7 354 (48 %) | 2 671 (71 %) | 13 | всё сходится |

### Ф2 — накопители и время (ветка f2-storage)

CF на образе SD1 (чтение и запись), DS1302, CTC с прерываниями (режим 2 / IM1 как в RomWBW), SIO B через MCU.
Цель: CP/M 2.2, CP/M 3 и ZSDOS с CF; `TIME` / `RTC`; загрузка Fuzix; передача файла XMODEM.

Сделано (ветка f2-storage, 2026-11-19):
- `rc2014_cf.v`: порты 10-17, `hdf_ata` из modules на образе файлового монтировщика (слот 4 = устройство 0), регистр данных всегда 8-битный (младший, затем старший байт), как 8-битная шина модуля CF.
- `rc2014_ds1302.v`: порт C0 (`DSRTCMODE_STD`: D7 данные, D6 SCLK, D5 RD, D4 CE; чтение D0), регистры DS1307 часов платы в RTC `kg_mcu2` (`rtc_mode` 1, `ENABLE_RTC`); запись времени уходит в прошивку, RAM DS1302 = RAM DS1307 08-26.
- OSD: CF card (слот 4, Menu+F1, `.img` / `.hdf`, `/rc2014`).
- Образ CF для проверки: `hd1k_prefix.dat` + `hd1k_cpm22.img` + `hd1k_cpm3.img` RomWBW 3.6 (17 МБ).
- Симуляция (`--cf`, модель монтировщика и RTC с ходом секунд — RomWBW меряет частоту по секундам DS1302): DSRTC время, «Z80 @ 7.376MHz», IDE0 ATA 8-BIT 17MB, загрузка CP/M 2.2 с CF, `dir`.
- OSD с пунктом CF card одобрен пользователем (2026-11-19).
- Плата 26111901 (8 800 LUT 58 %, 81 % slices): IDE0 17MB, загрузка CP/M 2.2 с CF, `PIP` запись на CF и обратно, RTC.COM — время часов платы (дата на плате сбита, это не ядро).

Сделано 26111902: настоящая CF-карта (OSD «CF source»: Image / Card, смена = сброс машины; OSD одобрен пользователем 2026-11-19) — на плате карта 978 МБ «CompactFlash» определяется (IDENTIFY, 8-битный режим) на 7,37 и 14,75 МГц, только чтение (на карте данные пользователя: не писать); Image после этого работает как прежде.

Ф2 закрыта на этом (пользователь 2026-11-19): CTC, SIO B через MCU и Fuzix — в беклог. Без них работает всё, что есть (CP/M, BASIC, SCM, CF, часы); таймер для Fuzix можно взять и от кадрового прерывания TMS9918 (Ф3).

### Ф3 — графика, звук, джойстики (ветка f3-tms)

TMS9918A (вывод на HDMI вместо терминала по пункту OSD), YM2149 в микшер, джойстики, консоль RomWBW на TMS + клавиатура.
Цель: CP/M-игры под TMS, игры MSX через MSX8, звук AY.

Решения пользователя (2026-11-19): второй порт — сразу на выделенный CDC прошивки (fw #157: CDC 1 «Karabas core serial» = чистый UART ядра, порт 0 `kg_mcu2`); на плате в Ф3 не проверяем, фаза заканчивается сборкой под все платы.

Сделано (ветка f3-tms, сборка 26111903):
- SIO/2 канал B — байтовый поток порта 0 `kg_mcu2` (`ENABLE_PORTS(4'b0001)`, как в core-term): байт с USB входит в FIFO канала, только когда FIFO пуст и приём включён (остальное ждёт в MCU, без переполнения); байт передатчика уходит сразу, если в MCU есть место. RomWBW видит его как SIO1 (XM, вторая консоль).
- TMS9918A (`vdp18` из core-msx, VRAM 16K в BRAM) на 98 / 99, кадровое прерывание на INT (IM1); картинка через кадровый буфер `msx_video` (из core-msx ffde047, 256 × 192 → 512 × 384 в 640 × 480 @ 60 Гц, та же развёртка, что у терминала).
- YM2149 (`jt49`) на D8 / D0 (модуль Ed Brindley: D8 запись — номер регистра, чтение — данные; D0 запись — данные), 3,579545 МГц / 2 = 1,79 МГц (AY_CLK RomWBW); в звук вместе со звонком терминала.
- Джойстики: геймпады MCU на портах 01 / 02 (модуль Joystick, активный 0: 0 вверх, 1 вниз, 2 влево, 3 вправо, 4 огонь 1, 5 огонь 2) и на порту A YM2149 (как MSX, выбор бит 6 порта B — для MSX8). Раскладку битов модуля 01 / 02 проверить по софту.
- 8242 (`rc2014_kbd8242.v`) на 60 / 64 для `TMSMODE_MSXKBD`: самотест, команды 20 / 60, ответы клавиатуры (FF → FA AA, ED / F3 / F0 + параметр, F2, EE), FIFO 16 байт; клавиатура — PS/2 set 2 от `kg_mcu2`.
- OSD: Console (Terminal / TMS9918, Menu+C, index 6): TMS — на HDMI картинка TMS, клавиатура в 8242, порт 00 читается 80 (SW_CRT: RomWBW переносит консоль на TMS при загрузке); смена — сброс машины. OSD одобрен пользователем (2026-11-19).
- Свой RomWBW: `roms/romwbw/RCZ80_kg.asm` (RCZ80_std + TMSENABLE, TMSMODE_MSXKBD, TMSTIMENABLE, AY38910ENABLE), `tools/rc2014_romwbw.sh <work dir>` собирает его из исходников 3.6.0. Для сборки нужны пакеты `srecord` и `libncurses-dev` (поставлены пользователем 2026-11-19); `romwbw.rom` в `.kg` теперь наш RCZ80_kg (сборка RomWBW: «TMS: MODE=MSXKBD, IO=152, SCREEN=40X24, KEYBOARD=KBD, INTERRUPTS ENABLED», «AY38910: MODE=RC2014, IO=216, CLOCK=1789772 HZ», «SYSTEM TIMER: TMS»). ROM лежит только в `.kg`: после сборки ROM — `make_core` без новой прошивки ПЛИС. zxcc под Linux прерывает LINK, если stdin не терминал: скрипт подставляет пустой FIFO.
- Симуляция `sim/run_f3.sh` (тест `sim/tests/f3_test.asm`, uz80as из инструментов RomWBW): VRAM, регистр YM2149, джойстики (порт A, 01, 02), 8242 (самотест 55, скан-коды), 15 кадровых прерываний за 0,25 с, эхо канала B, снимок экрана TMS «HELLO RC2014» — всё сходится.
- Сборка 26111903 всех плат (`rc2014.kg`: go, mini, minig), тайминги сходятся везде:

| Плата | LUT | Slices | RAMB16 |
|---|---|---|---|
| Mini G | 10 006 (66 %) | 3 282 (87 %) | 33 |
| Mini | 10 155 (67 %) | 3 332 (88 %) | 33 |
| Go | 9 226 (61 %) | 3 239 (86 %) | 33 |

- Плата Mini G, 26111903 (2026-11-19): загрузчик RomWBW видит SIO1, TMS0 (Text 40x24), SND0 AY-3-8910; SIO1 = CDC 1 (`-if02`) в обе стороны (`I 1` в загрузчике, ROM BASIC на нём); AY на HDMI: тон 788 Гц (расчёт 1789772 / 16 / 142 = 787,7); Console = TMS9918: «FP Switches = 0x80», загрузчик и ROM BASIC на экране TMS, клавиатура через 8242 (с Shift). Первая сборка ROM была без шрифта 6×8 (пустой `font6x8u.asm` от прогона без `bin2asm`): скрипт теперь собирает с чистого дерева и проверяет шрифт. Go и Mini на плате не были. Кадр OSD с Console показан пользователю.
- Выбор ROM в OSD не нужен (пользователь 2026-11-19): ROM задаются секцией `roms` в `core.json`. Длинную симуляцию RomWBW с консолью на TMS пользователь не запускать (2026-11-19).
- Верхние модули Go и Mini: `tools/mktops.py` (как в core-bbc) делает их из Mini G; Go — VGA 640 × 480 с V_CLK = clk_25.

### Ф4 — Go / Mini и релиз (ветка f4-release)

Топы Go и Mini, README / README.ru, сборки всех плат, `cores.json` в karabas-go.

Сделано (2026-11-19): топы Go и Mini и сборки всех плат — уже в Ф3 (26111903, `tools/mktops.py`); README.md / README.ru.md (машина, порты, OSD, второй порт, CF, сборка, лицензии); `cores.json` в karabas-go (rc2014.kg из master). Go и Mini на плате не запускались.

### Порядок после релиза (пользователь 2026-11-19)

Ф5 Fuzix на таймере TMS9918 → Ф6 звук SN76489 → Ф7 Wi-Fi через ESP. Ф8 принтер и Ф9 WD37C65 пользователь 2026-11-19 перенёс в беклог. Остальное из беклога (CTC, V9958, Z180 / eZ80) — потом.

### Ф5 — Fuzix (ветка f5-fuzix)

Fuzix платформы `rc2014` (EtchedPixels/FUZIX, `Kernel/platform/platform-rc2014`) берёт таймер от кадрового прерывания TMS9918A, если CTC нет (`discard.c`: `timer_source = TIMER_TMS9918A`); клавиатура PS/2 на 60 / 64 делает экран TMS терминалом; джойстики 01 / 02 — как у нас; DS1302 на C0 — только время. Загрузка из RomWBW: образ Fuzix (`disk.img`, свой, не вместе со слайсами RomWBW) на CF, в загрузчике номер диска, затем `bootdev: hda1`.
Цель: Fuzix 0.4 с CF на Mini G: многозадачность, `sh`, консоль на терминале (SIO A) и на TMS.
Образ: готовый `disk.img` с fuzix.org/downloads/0.4/rc2014/ (сайт 2026-11-19 отсюда недоступен) или своя сборка (`make diskimage`: Fuzix C Compiler Kit + Bintools в /opt/fcc, SDCC).

Сделано (2026-11-19, сборка Mini G 26111905):
- Образ собран из исходников (fuzix.org недоступен и у пользователя): `tools/rc2014_fuzix.sh <work dir>` — SDCC 3.8 с патчами Fuzix (EtchedPixels/sdcc280, только z80 / z180; ядру нужен `--external-banker`, SDCC 4.2 дистрибутива его не знает; `configure` форка старше `configure.ac`: autoconf), Fuzix-Bintools и Fuzix-Compiler-Kit в /opt/fcc (путь вшит в cc.c), `make TARGET=rc2014 kclean diskimage`. Нужны пакеты gcc, g++, autoconf, texinfo, bison, flex, libboost-dev, libbsd-dev, byacc. Результат `roms/fuzix/rc2014_fuzix.img.xz` (40 МБ → 1,1 МБ; коммиты исходников в `rc2014_fuzix.txt`), Fuzix 0.5.
- 8242 под Fuzix (`ps2direct.c`): AA очищает FIFO (Fuzix не вычитывает старые байты перед самотестом — был «PS/2 self test: F0»), AD / AE выключают / включают клавиатуру, A9 → 01 (мыши нет), D4 + байт мыши — без ответа, байт клавиатуре очищает FIFO (как PS/2). 8242 на шине только при Console = TMS9918 (иначе Fuzix находит клавиатуру и уводит консоль на невидимый TMS; RomWBW в режиме Terminal клавиатура TMS не нужна).
- Плата: Console = TMS9918 — «Switching to video output», tty1-4 на TMS, клавиатура PS/2, CF «KARABAS HDF» hda1 / hda2, таймер TMS («Enabling interrupts ... ok», `sleep 10` = 11 с), `login: root`, `ls`, `ps`; tty6 = SIO B = CDC 1 (`echo > /dev/tty6` пришло на `-if02`). Console = Terminal — tty1 SIO A на встроенном терминале, клавиатура терминала, `fsck` грязного тома с ответами.
- Сборка 26111905 всех плат, тайминги сходятся: Mini G 10 005 LUT (66 %) / 86 % slices, Mini 10 140 (67 %) / 79 %, Go 9 250 (61 %) / 83 %.
- Известное: Fuzix пишет «VDP938 / VDP9958 detected» — его проверка (`tms_do_setup`) читает порт данных 98 после записи R15 и видит случайный байт буфера чтения; режимы экрана у него все 9918A, на работу не влияет. Год в `date` 2012 (часы платы сбиты, время верное; год DS1302 не проверялся отдельно).

### Ф6 — SN76489 (ветка f6-sn76489)

Звуковой модуль SN76489 RC2014 (RomWBW `SN76489ENABLE`), в микшер к YM2149.

Сделано (2026-11-19, Mini G 26111906): два `jt89` (из core-sega, Jose Tejada, GPL-3) — левый чип на FF, правый на FB (RomWBW `SNMODE_RC`), только запись, 3,579545 МГц (тот же `psg_ce`, что у YM2149); звук стерео: YM2149 и звонок в оба канала, SN76489 — каждый чип в свой (×8, четверть шкалы). RomWBW RCZ80_kg с `SN76489ENABLE` / `SNMODE_RC`: «Sound 1 SND1: SN76489 3+1 CHANNELS». Симуляция `sim/run_sn.sh` (`sim/tests/sn_test.asm`). Плата: из ROM BASIC `OUT 255,…` / `OUT 251,…` — на HDMI слева 782 Гц (тон 0x08F: 3579545 / 32 / 143), справа 1512 Гц (0x04A), каналы раздельно. 9 911 LUT (65 %), 86 % slices; Mini 9 956 (66 %) / 87 %, Go 9 283 (61 %) / 83 %; тайминги сходятся везде.

### Ф7 — Wi-Fi через ESP (ветка f7-wifi)

ESP8266 платы как модем AT на последовательном порту машины (как модуль RC2014 Wi-Fi); telnet из CP/M.

Сделано (2026-11-19, 26111909): второй SIO/2 на 84-87 (RomWBW находит сам: SIO2 / SIO3; Fuzix — tty7 / tty8 при консоли TMS, tty3 / tty4 при терминале), канал A — UART ESP8266 платы (115200, RTS SIO → CTS модуля), канал B не подключён. Пункт OSD *Wi-Fi* (Off / On, по умолчанию Off; одобрен пользователем): при Off приём от модуля отключён и CTS закрыт. Причина: эхо AT модуля и эхо открытого tty Fuzix бесконечно пересылают друг другу символы — после «Enabling interrupts» Fuzix почти вставал (найдено сборками без SIO2 и с RX = 1). У канала A второго SIO буфер приёма 1 КБ в BRAM (`RXBUF_A` в rc2014_sio.v) перед 3-байтным FIFO: Fuzix не управляет RTS на SIO, а вывод на TMS держит прерывания дольше трёх символов — без буфера терялась большая часть ответа (`OK` → `O`). В Fuzix перед включением: `cat /dev/tty7 &`, `stty -echo -ixon </dev/tty7` (в шуме загрузки модуля бывает XOFF — запись в tty7 повисала). Плата Mini G: `AT` → `OK`, `AT+GMR` целиком (AT 1.7.6.0, SDK 3.0.6), `WIFI CONNECTED / GOT IP`. Mini G 10 908 LUT (72 %), 91 % slices; Mini 10 868 (72 %) / 87 %; Go 9 385 (62 %) / 84 %; тайминги сходятся. Не сделано: telnet / ZMP из CP/M (программы RomWBW, проверка — потом).

### Платы Сергея Киселёва — профили (пользователь 2026-11-29)

Решения: профилями к этому ядру добавляем **Zeta SBC (V1), Easy Z80, Tiny Z80, Z80-512K** (Zeta SBC V2 и Flock — не делаем). Консоль — штатный VT100, плюс вывод на USB Serial (CDC 1 прошивки): у Easy / Tiny / Z80-512K — второй канал SIO, как сейчас; у Zeta (один 16550) — пункт OSD «Terminal / USB» переключает линию 16550. ROM — стоковые `*_std` из пакета RomWBW 3.6.0 (`ZETA_std`, `EZZ80_easy_std`, `EZZ80_tiny_std`, `RCZ80_skz_std`), своя сборка — только если стоковый не заработает. FDC9266 Zeta делаем (образы на SD, на Go — и настоящий дисковод).

| | Zeta SBC (V1) | Easy Z80 | Tiny Z80 | Z80-512K |
|---|---|---|---|---|
| CPU | 8 МГц | 10 МГц | 16 МГц (Z84C15) | 7,3728 МГц |
| Память | `MM_SBC`: страница ОЗУ 78, ПЗУ 7C | `MM_Z2` (как RomWBW 512K) | `MM_Z2` | `MM_Z2` |
| Последовательный | 16550 на 68 (1,8432 МГц) | SIO/2 на 80 (1,8432 МГц) | SIO на 18 | SIO/2 на 80, делитель `SKZDIV` |
| Прерывания | нет (`INTMODE 0`) | CTC 88, IM2 daisy chain | CTC 10, IM2 | IM1 |
| Диски | PPIDE (8255 на 60), FDC9266 (`FDMODE_ZETA`) | CF на 10 | CF на 90 | CF на 10 |
| Прочее | DS1302 на 70 | сторожевой таймер `WDOG_EZZ80` | регистры EIPC Z84C15 (WCR / MCR / WDT) | `WDOG_SKZ` |

Таблица — из конфигов RomWBW (`cfg_*.asm`, `*_std.asm`); точные биты (MM_SBC, EIPC, SKZ, Zeta FDC) уточняются в Ф10 по `hbios.asm` / `fd.asm`. Эталон: EmulatorKit `rc2014` (платы EASYZ80 / TINYZ80); для Zeta и Z80-512K эталона нет — только симуляция. Готовые блоки: CTC (core-next `ctc.vhd` / core-sprinter `sp_ctc_ch.v`), 16550 (core-next186 `gh_uart_16550`), u765 (core-cpc), hdf_ata (16-битный режим для PPIDE).

### Ф10 — замер (ветка f10-sbc-measure)
Порты по исходникам HBIOS, стоковые ROM, эталонные прогоны EmulatorKit (Easy, Tiny), XST новых блоков (CTC, 16550, 8255 + PPIDE, обвязка Z84C15, u765) — сначала проверка, влезает ли (Mini G 87 % slices), время старта с +2 МБ ROM в `.kg`.

Итоги Ф10 (2026-11-29):
- Стоковые ROM 3.6.0 грузятся до CP/M 2.2 с ROM-диска на эталонах: `EZZ80_easy_std` (EmulatorKit `rc2014 -m easyz80`), `EZZ80_tiny_std` (`-m tinyz80`), `RCZ80_skz_std` (`-b -s`, как обычная 512K), `ZETA_std` (EmulatorKit `rbcv2` = RetroBrew SBC v2: MM_SBC, 16550 на 68, DS1302 на 70). Выводы в `sim/ref/{easyz80,tinyz80,skz,zeta}_rom.txt`, прогон — `tools/emu_ref.sh`.
- Список устройств, который печатают ROM: Easy — CTC 88, SIO 80/82, DS1302 C0, IDE 10, сторожевой таймер EZZ80 на 6F (включается, ядру — пустой порт), опросы отсутствующих (LCD DA, FD 50, PPIDE 20, SD-PIO 69, CH 3C/3E) должны читать FF. Tiny — то же, CTC 10, SIO 18/1A, IDE 90. Z80-512K — SIO 80/82 (режим RC), ACIA-опрос на 80, порт 6D (делитель UART, бит 5 — сторожевой таймер, читается обратно), сторожевой таймер SKZ на 6F выключен (нет таймера). Zeta — UART 16450/16550 на 68, DS1302 на 70, FD режим ZETA на 36 (MSR 36, DATA 37, DIR 38, DOR 3A, DMA 3C; бит мотора инвертирован), PPP на 60 (нет). **PPIDE в стоковом ZETA_std выключен** -> 8255 / PPIDE для Zeta не делаем; диски Zeta = RAM / ROM-диск + дисковод.
- MM_SBC (Zeta): нижние 32K = банк ПЗУ (7C & 1F, банки по 32K) или, если бит 7 порта 7C = 1, банк ОЗУ (78); верхние 32K — постоянный последний банк ОЗУ (63 в нумерации `rbcv2`).
- Z84C15 (Tiny): модель есть в core-sprinter (`sp_z84c15.v`: CTC 4 канала + IUS / RETI daisy chain, SCRP / SCDP, F0 / F1 / F4 игнор), но SIO там только приём без прерываний -> берём оттуда CTC и daisy chain, SIO — наш `rc2014_sio`.
- XST `u765` (core-cpc, отдельно): 3974 LUT, 984 FF, 3 RAMB16, 57 МГц. Это формат CPC DSK / EDSK, а дискеты RomWBW — сырые `.img` 1,44 МБ. Ядро сейчас 10,0k LUT (66 %) / 87 % slices на Mini G -> u765 целиком не влезает. Варианты для Ф14 — решение пользователя.

### Ф11 — Easy Z80 и Z80-512K (ветка f11-easy-skz)
CTC с IM2 daisy chain, SIO на 80 (B — CDC 1), сторожевые таймеры, профили в OSD; Mini G.

### Ф12 — Tiny Z80 (ветка f12-tiny)
Z84C15: CTC 10, SIO 18, регистры EIPC, CF на 90, 16 МГц.

### Ф13 — Zeta SBC (ветка f13-zeta)
MM_SBC, 16550 на 68 (OSD Terminal / USB), DS1302 на 70 (PPIDE не нужен: в стоковом ROM его нет).

### Ф14 — дисковод Zeta (ветка f14-zeta-fdc)
Решение пользователя 2026-11-29: свой малый 765 (команды RomWBW `fd.asm`: SPECIFY, RECALIBRATE, SEEK, SENSE INTERRUPT / DRIVE, READ / WRITE DATA, FORMAT, READ ID) на сырых `.img` 1,44 МБ через img_sdc, оценка ~1-1,5k LUT, и в той же фазе — настоящий дисковод на Go (пины FDC_*, источник в OSD: образ / дисковод; уточнено пользователем 2026-11-29, прежняя запись «Go — в беклог» ушла случайно).

### Ф15 — Go / Mini и релиз (ветка f15-release)
Сборка всех плат, README en / ru, релиз.

## OSD (набросок, показать пользователю до мержа Ф1)

Ф1 (core.json, одобрено пользователем 2026-11-19): Profile (RomWBW 512K / Classic / Mini), Serial (SIO/2 / ACIA; Mini всегда ACIA), CPU (7.37 / 14.75 MHz), Colour (Amber / Green / White, как у pdp2026), Reset (Menu+F12). Потом: Console (Terminal / TMS9918, Ф3), CF image (Ф2).

## Беклог

Z80 CTC на 88-8B (IM2-векторы, каскад 2→3, своя сборка RomWBW `CTCENABLE` / INTMODE 2); V9958 (из core-msx2); модули Z180 и eZ80 (eZ80 из core-agon). Принтер: порт принтера RC2014 (RomWBW `LPT`, Fuzix MG014) → USB-принтер через порт 3 `kg_mcu2` (в ядре ~100-200 LUT, главное — класс USB-принтера в прошивке). Дискеты: WD37C65 (RomWBW `FDMODE_RCWDC`, Fuzix — контроллер на 48-58), образы на SD, на Go — и настоящий дисковод (~1-2k LUT; Mini G уже 91 % slices). Оба отложены пользователем 2026-11-19 после Ф7 (бывшие Ф8, Ф9). (Fuzix, SN76489, Wi-Fi — фазы Ф5-Ф7.)
