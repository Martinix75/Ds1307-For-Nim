# ds1307.nim

A native **Nim** driver for the **Maxim DS1307** real-time clock on the **Raspberry Pi Pico (RP2040 / RP2350)**, built on [picostdlib](https://github.com/Martinix75/picostdlib).

It is pure Nim, with no C/C++ wrapper. It reads and sets the time and date and supports both 12-hour and 24-hour mode. Each setter can either write to the chip right away or stage its change in a buffer so that several changes go out in a single I2C transfer.

**Current version:** 1.0.0

---

## Features

- Read the time and date as ready-to-print strings (`getTime`, `getDate`) or as single numeric values (`getHours`, `getMinutes`, ...).
- **12h / 24h** mode with **real conversion**: switching format converts the hour stored in the chip (15:30 becomes 03:30 PM and back).
- Set the time and date from numbers, from strings (`"hh:mm:ss"`, `"hh:mm:ss PM"`, `"yyyy-mm-dd"`), or from one combined string, which is handy over a serial or USB link.
- Input validation: malformed strings raise `ValueError` or return `false` and never crash the firmware.
- **Minimal I2C writes**: each setter writes only the registers it changes, so a stale buffer never overwrites the running clock.
- Start and stop the oscillator (CH bit), with optional auto-start at init.
- Optional debug output, enabled at compile time with `-d:ds1307Debug`.

## Requirements

| Item | Version / notes |
|------|-----------------|
| Nim | **2.2.x or 2.4.x** (Nim 1.x is not supported) |
| picostdlib | current version (`picostdlib/hardware/i2c`) |
| MCU | RP2040 or RP2350 (Raspberry Pi Pico / Pico 2 and compatibles) |
| RTC | DS1307 (I2C address `0x68`) |

## Wiring

| DS1307 | Pico (example) |
|--------|----------------|
| SDA | GP2 (I2C1 SDA) |
| SCL | GP3 (I2C1 SCL) |
| VCC | 5 V (VBUS) |
| GND | GND |
| VBAT | 3 V coin cell (CR2032) |

> **Note:** the DS1307 is a 5 V device, but its I2C inputs accept 3.3 V logic. The I2C pull-up resistors must go to **3.3 V**, not 5 V, because the Pico pins are not 5 V tolerant. Many ready-made modules (such as "Tiny RTC") have on-board pull-ups wired to VCC. Check yours before connecting it to the Pico.

## Installation

Copy `ds1307.nim` into your project (or onto your Nim path) and import it:

```nim
import ds1307
```

## Quick start

```nim
import picostdlib
import picostdlib/hardware/i2c
import picostdlib/pico/stdio
import ds1307

stdioInitAll()

let
  sda = 2.Gpio
  scl = 3.Gpio
  blk = i2c1

discard init(blk, 100_000)          # 100 kHz (DS1307 maximum)
sda.setFunction(I2C); sda.pullUp()
scl.setFunction(I2C); scl.pullUp()

var rtc = initDs1307(blk, autoEnable = true)   # start the oscillator if it is halted

# Set time and date in one go (staged in the buffer, then written together)
rtc.setTime(11, 58, 12, H12, PM)    # 11:58:12 PM
rtc.setDate(3, 5, 11, 25)           # weekday 3, 5 November 2025
rtc.setValues()                     # one I2C write for all 7 registers

while true:
  echo rtc.getTime()                          # "11:58:12 PM"
  echo rtc.getDate(extYe = true)              # "03  05/11/2025"
  sleepMs(1000)
```

## Direct write vs. staged write (`dw`)

Every setter takes a `dw` ("direct write") parameter:

| `dw` | Behaviour |
|------|-----------|
| `false` (default) | The change is only **staged** in the internal buffer. Call `setValues()` to write all 7 time/date registers at once. |
| `true` | The change is written to the chip **immediately**, touching only the registers it needs. |

With `dw = true`:

- `setTime` writes registers `0x00..0x02` (seconds, minutes, hours).
- `setDate` writes registers `0x03..0x06` (weekday, day, month, year).
- `setFormat`, `setAmPm` and `setEnable` re-read their register from the chip, modify it and write only that register back, so the running clock is never overwritten with old data.

> **Tip:** when staging (`dw = false`), do not call any `get…` procedure before `setValues()`. The getters read the chip into the same buffer and would overwrite the staged values.

## API reference

### Initialisation

| Procedure | Description |
|-----------|-------------|
| `initDs1307(blok, addrDc = 0x68, autoEnable = false): Ds1307` | Creates the driver and reads all registers. With `autoEnable = true` it starts the oscillator if it is halted (CH bit set). |

### Reading

| Procedure | Returns |
|-----------|---------|
| `getTime(): string` | `"hh:mm:ss"` in 24h mode, `"hh:mm:ss AM/PM"` in 12h mode |
| `getDate(showDay = true, extYe = false): string` | `"ww  dd/mm/yy"`. Set `showDay = false` to drop the weekday and `extYe = true` for a 4-digit year |
| `getHours(): uint8` | Hour (0..23 in 24h mode, 1..12 in 12h mode) |
| `getMinutes(): uint8` | 0..59 |
| `getSeconds(): uint8` | 0..59 |
| `getPmAm(): HMode` | `AM` / `PM` (in 24h mode it is derived from the hour) |
| `getFormat(): HFormat` | `H12` / `H24` |
| `getDay(): uint8` | Day of the week, 1..7 (the meaning of 1 is up to you) |
| `getMonthDay(): uint8` | 1..31 |
| `getMonth(): uint8` | 1..12 |
| `getYear(): uint8` | Last two digits, 0..99 (year 2000..2099) |
| `isEnable(): bool` | `true` if the oscillator is running |

### Writing

| Procedure | Description |
|-----------|-------------|
| `setTime(hours, minutes, seconds, format = H24, amPm = AM, dw = false)` | Sets the time. In `H12` mode `hours` is 1..12 and `amPm` selects AM/PM. Writing the seconds also clears the CH bit, which starts the clock. |
| `setTimeStr(time, dw = false)` | `"hh:mm:ss"` sets 24h mode. `"hh:mm:ss AM"` / `"hh:mm:ss PM"` sets 12h mode. Raises `ValueError` on invalid input. |
| `setDate(weekDay, monthDay, month, year, dw = false)` | `year` is 0..99 (meaning 2000..2099). |
| `setDateStr(date, weekDay, dw = false)` | `date` is `"yyyy-mm-dd"` (year 2000..2099). Raises `ValueError` on invalid input. |
| `setTimeData(str, dw = false): bool` | Sets time and date from `"hh:mm:ss#yyyy-mm-dd#weekday"` (surrounding `#`, spaces and CR/LF are ignored, so `"#12:00:00#2025-11-05#3#\r\n"` works too). Returns `false` and changes nothing on the chip if the string is invalid. Declared `{.discardable.}`. |
| `setFormat(format = H24, dw = false)` | Switches between 12h and 24h mode **converting the stored hour**. |
| `setAmPm(amPm = AM, dw = false)` | Sets AM/PM. It only acts in 12h mode and is ignored in 24h mode. |
| `setEnable(enable = true, dw = false)` | Starts (`true`) or halts (`false`) the oscillator. |
| `setValues()` | Writes the staged buffer (all 7 time/date registers). |

### Types

```nim
type
  HFormat* = enum H12, H24   # hour format
  HMode*   = enum AM, PM     # morning / afternoon
```

## Setting the clock over serial

`setTimeData` is designed for strings coming from a PC:

```nim
let line = "#14:05:00#2025-11-30#7#"     # e.g. read from USB/UART
if rtc.setTimeData(line, dw = true):
  echo "RTC updated: ", rtc.getTime(), "  ", rtc.getDate(extYe = true)
else:
  echo "Invalid time string"
```

## Debug output

Compile with `-d:ds1307Debug` to print diagnostic messages, such as which registers are written or why `setTimeData` rejected a string. Without that flag the library prints nothing.

## Not yet implemented

- Square-wave output (`SQW/OUT`, control register `0x07`: 1 Hz, 4.096 kHz, 8.192 kHz, 32.768 kHz).
- The 56 bytes of battery-backed RAM (`0x08..0x3F`).

## Changelog

### 0.8.0
- Exported `HFormat` / `HMode`, so `H12`, `H24`, `AM` and `PM` are now usable from other modules.
- `setFormat` now converts the hour between 12h and 24h instead of only flipping the mode bit.
- `setEnable`, `setFormat`, `setAmPm` (and `setTime` / `setDate` with `dw = true`) write only the registers they change. Before, a stale buffer could roll the clock back.
- `getPmAm` is correct in 24h mode. `setAmPm` no longer corrupts the hour in 24h mode.
- `autoEnable` in `initDs1307` really starts the oscillator now.
- `getTime` (12h) and `getHours` need fewer I2C reads.
- `setTimeStr` accepts an `AM`/`PM` suffix. The string setters validate their input.
- `setTimeData` accepts surrounding `#` and CR/LF and returns `bool`.
- Bounds check on register reads and writes. Debug output is behind `-d:ds1307Debug`.

### 0.7.1 and earlier
- First versions: numeric and string setters, 12h/24h support, `getTime` / `getDate` helpers.
