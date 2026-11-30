# >>> MOD 22 - intestazione di presentazione (descrizione, dipendenze, licenza MIT), come per il ds3231
#[
  ds1307.nim - Native Nim driver for the DS1307 RTC (I2C)
  =======================================================

  Description:
    Driver for the Maxim/Analog Devices DS1307 64 x 8, serial I2C
    real-time clock with 56 bytes of battery-backed RAM.
    Supports time/date (12h/24h with real hour conversion), staged
    (single-transaction) or direct register writes that touch only
    the registers being changed, string setters with input
    validation (serial/USB friendly) and oscillator start/stop
    (CH bit).
    Not yet implemented: SQW/OUT square-wave output and NV RAM.

  Target:     Raspberry Pi Pico / Pico 2 (RP2040 / RP2350)
  Depends:    picostdlib  (https://github.com/Martinix75/picostdlib)
  Bus:        I2C, fixed address 0x68, max 100 kHz
  Datasheet:  https://www.analog.com/media/en/technical-documentation/data-sheets/DS1307.pdf

  Version:    1.0.0
  Tested:     Nim 2.2.x, picostdlib (experimental branch), RP2040
  Author:     Martin Andrea (Martinix75)

  SPDX-License-Identifier: MIT

  The MIT License (MIT)
  Copyright (c) 2025-2026 Martin Andrea (Martinix75)

  Permission is hereby granted, free of charge, to any person obtaining
  a copy of this software and associated documentation files (the
  "Software"), to deal in the Software without restriction, including
  without limitation the rights to use, copy, modify, merge, publish,
  distribute, sublicense, and/or sell copies of the Software, and to
  permit persons to whom the Software is furnished to do so, subject to
  the following conditions:

  The above copyright notice and this permission notice shall be
  included in all copies or substantial portions of the Software.

  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
  EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
  MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
  IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY
  CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
  TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
  SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
]#

import picostdlib/hardware/[i2c]
from std/strformat import fmt
from std/strutils import parseInt, split, strip, toUpperAscii # [~]

let ds1307Ver = "1.0.0" #prima versione stabile: vedi elenco MOD in testa al file. # [~]

type
  Ds1307* = object #creazione oggetto (nello stack).
    ds1307addr: I2cAddress #adess device 0x68.
    blokk: ptr I2cInst #blok device (i2c0 or i2c1).
    rawArrayData: array[8, byte] #contiene i byte grezzi (BCD) ricevuti.

  HFormat* = enum #enumerazione per formato ora 24h o 12h ver0.4.0 # [~]
    H12, H24

  HMode* = enum #enumerazione Mattino(AM) pomeriggio(PM) ver0.4.0. # [~]
    AM, PM

template dbgEcho(args: varargs[untyped]) = # [+]
  when defined(ds1307Debug): # [+]
    echo(args) # [+]

# ----- Prototype Procedures ---------
proc initDs1307*(blok: ptr I2cInst; addrDc: uint8=0x68; autoEnable: bool=false): Ds1307
proc isEnable*(self: var Ds1307): bool # [~]
proc getFormat*(self: var Ds1307): HFormat
proc getTime*(self: var Ds1307): string
proc getDate*(self: var Ds1307; showDay: bool=true; extYe: bool=false): string
proc getSeconds*(self: var Ds1307): uint8
proc getMinutes*(self: var Ds1307): uint8
proc getHours*(self:var Ds1307): uint8
proc getPmAm*(self: var Ds1307): HMode
proc getDay*(self: var Ds1307): uint8
proc getMonthDay*(self: var Ds1307): uint8
proc getMonth*(self: var Ds1307): uint8
proc getYear*(self: var Ds1307): uint8
proc setTime*(self: var Ds1307; hours:uint8=0; minutes:uint8=0; seconds: uint8=0; format: HFormat=H24; amPm:HMode=AM; dw: bool= false)
proc setTimeStr*(self: var Ds1307; time: string; dw: bool= false)
proc setDate*(self: var Ds1307; weekDay:uint8=1; monthDay:uint8=1; month:uint8=1; year: uint8=75; dw: bool= false)
proc setDateStr*(self: var Ds1307; date: string; weekDay: uint8; dw: bool=false)
proc setTimeData*(self: var Ds1307; str: string; dw: bool=false): bool {.discardable.} # [~]
proc setAmPm*(self: var Ds1307; amPm:HMode=AM; dw: bool= false)
proc setFormat*(self: var Ds1307; format: HFormat=H24; dw: bool= false)
proc setEnable*(self: var Ds1307; enable: bool=true; dw: bool= false)
proc setValues*(self: var Ds1307)
# ++++++++++++++++++++++++++++++++++++
#proc readRegisters(self: Ds1307) {.inline.}
proc readRegisters(self: var Ds1307; register:uint8; numRegRead: uint8) {.inline.}
proc writeRegisters(self: Ds1307; register: uint8; numRegWrite: uint8)  {.inline.}
proc bcdToUint8(self: Ds1307; data: uint8): uint8 {.inline.}
proc uint8ToBCD(self: Ds1307; data: uint8): uint8
proc writeData(self: var Ds1307)
# ----- END Prototype Procedures -----

# ----- Public Procedures ------------
proc initDs1307*(blok: ptr I2cInst; addrDc: uint8=0x68; autoEnable: bool=false): Ds1307 =
  result = Ds1307(blokk: blok, ds1307addr: addrDc.I2cAddress)
  result.readRegisters(0x00, 7)
  if (result.rawArrayData[1] and 0x80) == 0x80 and autoEnable == true: # [~]
    dbgEcho("Abilito!!") # [~]
    result.setEnable(true, true) # [~] scrive davvero sul chip (solo il registro 0x00, vedi MOD 18)

proc isEnable*(self: var Ds1307): bool = #ritorna true = enable (conta) false = disable (non conta). # [~]
  self.readRegisters(0x00, 1) # [+]
  if self.rawArrayData[1] shr 7 == 0:
    result = true
  elif self.rawArrayData[1] shr 7 == 1:
    result = false

# ----- Get Values in Register ---------
proc getFormat*(self: var Ds1307): HFormat =
  self.readRegisters(0x02, 1)
  if (self.rawArrayData[3] and 0x40) == 64: #bisogna leggere sul [2] il valore? -> no, [3] e' giusto (registro 0x02 + 1).
    result = H12
  elif (self.rawArrayData[3] and 0x40) == 0: #0 = H24  bit6 basso.
    result = H24 #ora ritorna H24 (prima anche lei H12) ver0.5.0.

proc getTime*(self: var Ds1307): string = #gettime() riscritta ver0.4.2 da la stringa del tempo
  self.readRegisters(0x00, 3)
  let
    seconds: uint8 = self.bcdToUint8(self.rawArrayData[1] and 0x7F) #maschera il 7bit (dei secondi).
    minutes: uint8 = self.bcdToUint8(self.rawArrayData[2]) #i minuti son apposto no maschere.
  var hours: uint8
  if (self.rawArrayData[3] and 0x40) == 0: # siamo in modalita H24!
    hours = self.bcdToUint8(self.rawArrayData[3] and 0x3F)
    result = fmt "{hours:02}:{minutes:02}:{seconds:02}"
  elif (self.rawArrayData[3] and 0x40) == 64: # siamo in modalita H12!
    hours = self.bcdToUint8(self.rawArrayData[3] and 0x1F)
    let amPm = if (self.rawArrayData[3] and 0x20) == 0x20: PM else: AM # [+]
    result = fmt "{hours:02}:{minutes:02}:{seconds:02} {amPm}" # [~]

proc getDate*(self: var Ds1307; showDay: bool=true; extYe: bool=false): string = #ver0.6.2 aggiunto se vedere il giorno o no.data20025/25ver070.
  #echo("Prendo il SOLO la data...")
  self.readRegisters(0x03, 4) #legge dal4 registro (0x03) e tuti i seguenti 3.
  let
    day = self.bcdToUint8(self.rawArrayData[4])
    date = self.bcdToUint8(self.rawArrayData[5])
    month = self.bcdToUint8(self.rawArrayData[6])
    year = if extYe == false: uint(self.bcdToUint8(self.rawArrayData[7])) else: uint(self.bcdToUint8(self.rawArrayData[7])+2000)
    #year = self.bcdToUint8(self.rawArrayData[7])
  if showDay == true:
    result = fmt "{day:02}  {date:02}/{month:02}/{year:02}"
  else:
    result = fmt "{date:02}/{month:02}/{year:02}"

proc getSeconds*(self: var Ds1307): uint8 = #ritorna i secondi (numerico) ver0.2.0.
  self.readRegisters(0x00, 1) #legge il primo registro 0x00 e solo quello (1).
  result = self.rawArrayData[1] and 0x7F #maschero il bit di run.
  result = self.bcdToUint8(result) #torna i secondi in binario (convertiti).

proc getMinutes*(self: var Ds1307): uint8 = #ritorna i minuti (numero) ver0.2.0.
  self.readRegisters(0x01 ,1) #segge il secondo registro (0x01) e solo quello.
  result = self.bcdToUint8(self.rawArrayData[2])

proc getHours*(self: var Ds1307): uint8 = #ritorna le ore (numero) ver0.2.0.
  #self.readData()
  self.readRegisters(0x02, 1)
  if (self.rawArrayData[3] and 0x40) == 0: #bit6 basso = H24 # [~]
    result = self.rawArrayData[3] and 0x3F #maschero bit am/pm.
  else: #bit6 alto = H12 # [~]
    result = self.rawArrayData[3] and 0x1F #maschero bit am/pm maschera anchebit5 Ver0.4.0.
  result = self.bcdToUint8(result)

proc getPmAm*(self: var Ds1307): HMode = #ritorna se AM = 0 Pm = 1 (da valutare se tenere cosi)ver0.2.0.
  self.readRegisters(0x02, 1)
  if (self.rawArrayData[3] and 0x40) == 0: #siamo in H24 # [+]
    result = if self.bcdToUint8(self.rawArrayData[3] and 0x3F) >= 12: PM else: AM # [+]
    return # [+]
  if ((self.rawArrayData[3] and 0x20) shr 5) == 0:
    result = AM #ver0.5.0. reinvertio AM <-->Pm errore in set.
  elif ((self.rawArrayData[3] and 0x20) shr 5) == 1:
    result = PM #ver0.5.0. reinvertio AM <-->Pm errore in set.

proc getDay*(self: var Ds1307): uint8 = #ritorna il giorno della settimana (1..7) ver0.2.0.
  self.readRegisters(0x03, 1)
  result = self.rawArrayData[4]
  result = self.bcdToUint8(result)

proc getMonthDay*(self: var Ds1307): uint8 = #ritorna il giorno del mese (1..31) ver0.2.0.
  self.readRegisters(0x04, 1)
  result = self.rawArrayData[5]
  result = self.bcdToUint8(result)

proc getMonth*(self: var Ds1307): uint8 = #ritorna il numero del mese (1..12) ver0.2.0.
  self.readRegisters(0x05, 1)
  result = self.rawArrayData[6]
  result = self.bcdToUint8(result)

proc getYear*(self: var Ds1307): uint8 = #ritorna le ultime 2 cifre dell'anno (00.99) ver 0.2.0.
  self.readRegisters(0x06, 1)
  result = self.rawArrayData[7]
  result = self.bcdToUint8(result)

# ----- END Get Values in Register ---------
# ----- Set Values in Register ---------
proc setTime*(self: var Ds1307; hours:uint8=0; minutes:uint8=0; seconds: uint8=0; format: HFormat=H24; amPm:HMode=AM; dw: bool= false) = #setta l'orario riscritta ver0.5.0.
  #self.setFormat(format)
  self.rawArrayData[1] = self.uint8ToBCD(seconds) and 0x7F #secondi (CH=0 -> scrivere l'ora fa anche partire l'oscillatore)
  self.rawArrayData[2] = self.uint8ToBCD(minutes) #minuti
  if format == H24: #se è mod 24 ore...
    self.rawArrayData[3] = self.uint8ToBCD(hours) #scrivi l'ora in BCD nell'array (0..23 -> bit6 gia' a 0 = H24)
  elif format == H12: #se è in modalita 12 ore...
    self.rawArrayData[3] = self.uint8ToBCD(hours) or 0x40 #ora (1..12) in BCD + bit6 alto = H12 # [~]
    if amPm == PM: self.rawArrayData[3] = self.rawArrayData[3] or 0x20 #bit5 alto = PM # [~]
  if dw == true:
    self.writeRegisters(0x00, 3) #solo secondi, minuti, ore # [~]

proc setTimeStr*(self: var Ds1307; time: string; dw: bool= false) = #prende una stringa in formato time (hh:mm::ss).
  var # [~]
    amPm = AM # [+]
    format = H24 # [+]
    t = time.strip() # [+]
  if t.len > 2 and t[^2 .. ^1].toUpperAscii() in ["AM", "PM"]: #c'e' il suffisso -> H12 # [+]
    format = H12 # [+]
    if t[^2 .. ^1].toUpperAscii() == "PM": amPm = PM # [+]
    t = t[0 .. ^3].strip() # [+]
  let
    timeSplit = t.split(":") # [~]
  if timeSplit.len != 3: # [+]
    raise newException(ValueError, "ds1307: ora non valida, usare hh:mm:ss [AM|PM]") # [+]
  let # [+]
    hours = parseInt(timeSplit[0].strip()) # [~]
    minutes = parseInt(timeSplit[1].strip()) # [~]
    seconds = parseInt(timeSplit[2].strip()) # [~]
    hoursOk = if format == H24: hours in 0..23 else: hours in 1..12 # [+]
  if not hoursOk or minutes notin 0..59 or seconds notin 0..59: # [+]
    raise newException(ValueError, "ds1307: valori dell'ora fuori range") # [+]
  self.setTime(uint8(hours), uint8(minutes), uint8(seconds), format, amPm, dw) # [~]

proc setDate*(self: var Ds1307; weekDay:uint8=1; monthDay:uint8=1; month:uint8=1; year: uint8=75; dw: bool= false) = #imposta data.
  #self.rawArrayData[0] = self.uint8ToBCD(0.uint8) #vuoto
  #self.rawArrayData[1] = self.rawArrayData[1]
  #self.rawArrayData[2] = self.rawArrayData[2]
  #self.rawArrayData[3] = self.rawArrayData[3]
  self.rawArrayData[4] = self.uint8ToBCD(weekDay) #giorno settimana
  self.rawArrayData[5] = self.uint8ToBCD(monthDay) #giorno del mese
  self.rawArrayData[6] = self.uint8ToBCD(month) #mese
  self.rawArrayData[7] = self.uint8ToBCD(year) #anno
  if dw == true:
    self.writeRegisters(0x03, 4) #giorno sett., giorno, mese, anno # [~]

proc setDateStr*(self: var Ds1307; date: string; weekDay: uint8; dw: bool=false) = #prende uan stringa in formato data (yyyy-mm-dd).
  let
    dateSplit = date.strip().split("-") # [~]
  if dateSplit.len != 3 or dateSplit[0].strip().len != 4: # [+]
    raise newException(ValueError, "ds1307: data non valida, usare yyyy-mm-dd") # [+]
  let # [+]
    year = parseInt(dateSplit[0].strip()) #anno intero (2000..2099) # [~]
    month = parseInt(dateSplit[1].strip()) # [~]
    monthDay = parseInt(dateSplit[2].strip()) # [~]
  if year notin 2000..2099 or month notin 1..12 or monthDay notin 1..31 or weekDay notin 1'u8..7'u8: # [+]
    raise newException(ValueError, "ds1307: valori della data fuori range") # [+]
  self.setDate(weekDay, uint8(monthDay), uint8(month), uint8(year - 2000), dw) # [~]

proc setTimeData*(self: var Ds1307; str: string; dw: bool=false): bool {.discardable.} = #setta tempo e data assieme (#hh:mm:ss#yyyy-MM-dd#dayweek#)var0.6.2 # [~]
  let splitFields = str.strip(chars = {'#', ' ', '\r', '\n'}).split("#") # [~]
  dbgEcho(splitFields) # [~]
  if splitFields.len < 3: return false # [+]
  try: # [+]
    let weekDay = parseInt(splitFields[2].strip()) # [+]
    if weekDay notin 1..7: return false # [+]
    self.setTimeStr(splitFields[0]) # [~]
    self.setDateStr(splitFields[1], uint8(weekDay)) # [~]
  except ValueError: # [+]
    dbgEcho("setTimeData: stringa non valida -> ", str) # [+]
    return false # [+]
  #self.setDate(splitFields[2], splitFields[3])
  if dw == true:
    self.writeData()
  result = true # [+]

proc setAmPm*(self: var Ds1307; amPm:HMode=AM; dw: bool= false) =
  if dw == true: self.readRegisters(0x02, 1) #ore aggiornate dal chip # [+]
  if (self.rawArrayData[3] and 0x40) == 0: #modo H24: AM/PM non esiste come bit # [+]
    dbgEcho("setAmPm ignorato: modo H24") # [+]
    return # [+]
  if amPm == PM: #ver060. invertiti AM <-->PM.
    dbgEcho("set PMAM : PM") # [~]
    self.rawArrayData[3] = self.rawArrayData[3] or 0x20 #PM = bit5 a 1. # [~] (corretto solo il commento)
  elif amPm == AM: #ver060. invertiti AM <-->PM.
    dbgEcho("set PMAM : AM") # [~]
    self.rawArrayData[3] = self.rawArrayData[3] and 0x5F #AM = bit5 a 0. # [~] (corretto solo il commento)
  if dw == true:
    self.writeRegisters(0x02, 1) #solo il registro ore # [~]

proc setFormat*(self: var Ds1307; format: HFormat=H24; dw: bool= false) = #seleziona il formato 12/24 ver040.
  if dw == true: self.readRegisters(0x02, 1) #ore aggiornate dal chip # [+]
  let reg = self.rawArrayData[3] # [+]
  let is12 = (reg and 0x40) != 0 #formato attuale # [+]
  if format == H12:
    if not is12: # [+]
      let h24 = self.bcdToUint8(reg and 0x3F) # [+]
      var h12 = h24 mod 12 # [+]
      if h12 == 0: h12 = 12 # [+]
      self.rawArrayData[3] = self.uint8ToBCD(h12) or 0x40 #bit6 alto = H12 # [+]
      if h24 >= 12: self.rawArrayData[3] = self.rawArrayData[3] or 0x20 #bit5 alto = PM # [+]
  elif format == H24:
    if is12: # [+]
      var h24 = self.bcdToUint8(reg and 0x1F) mod 12 #12 AM -> 0 # [+]
      if (reg and 0x20) != 0: h24 += 12 #PM # [+]
      self.rawArrayData[3] = self.uint8ToBCD(h24) #bit6 basso = H24 # [+]
  if dw == true:
    self.writeRegisters(0x02, 1) #solo il registro ore # [~]

proc setEnable*(self: var Ds1307; enable: bool=true; dw: bool= false) =  #cambio nome Ver0.3.1
  if dw == true: self.readRegisters(0x00, 1) #secondi aggiornati dal chip # [+]
  if enable == true:
    self.rawArrayData[1] = self.rawArrayData[1] and 0x7F
    #self.writeRegisters(0x00, 1)
  elif enable == false:
    self.rawArrayData[1] = self.rawArrayData[1] or 0x80
  if dw == true:
    self.writeRegisters(0x00, 1) # [~]

proc setValues*(self: var Ds1307) = #alias per la scrittura ma pubblica.
  self.writeData()

# ----- END Public Procedures --------

# ----- Private Procedures ------------
proc readRegisters(self: var Ds1307; register: uint8; numRegRead: uint8)  {.inline.} = #modificato Ver 0.2.0 ora quanti e quali registri.
  #echo("Vado a leggere  Registri...")
  doAssert register.int + numRegRead.int <= 7, "ds1307: lettura oltre il registro 0x06" # [+]
  discard writeBlocking(self.blokk, self.ds1307addr, register.addr, 1, true)
  discard readBlocking(self.blokk, self.ds1307addr, self.rawArrayData[register+1].addr, numRegRead, false)
  #echo("Registri --> ", self.rawArrayData)

proc writeRegisters(self: Ds1307; register: uint8; numRegWrite: uint8)  {.inline.} = #modificato Ver 0.2.0 ora quanti e quali registri.
  #echo("Scrivo ", numRegWrite, " Resistri...")
  dbgEcho("Scrivo ", numRegWrite, " Registri dal ", register) # [~]
  doAssert register.int + numRegWrite.int <= 7, "ds1307: scrittura oltre il registro 0x06" # [+]
  var buf: array[8, byte] # [+]
  buf[0] = register #primo byte = indirizzo del registro di partenza # [+]
  for i in 0 ..< numRegWrite.int: # [+]
    buf[i + 1] = self.rawArrayData[register.int + 1 + i] # [+]
  discard writeBlocking(self.blokk, self.ds1307addr, buf[0].addr, csize_t(numRegWrite + 1), false) # [~]

proc bcdToUint8(self: Ds1307; data: uint8): uint8  {.inline.} = #converte il dato in bcd in uint8
  let unity: uint8 = data and 0x0F #spezza in due il dato qui parte unità.
  let decim: uint8 = ((data and 0xF0) shr 4)*10 #qui parte decine sposto 4 posizioni e x10.
  result = decim + unity

proc uint8ToBCD(self: Ds1307; data: uint8): uint8 = #conversione bcd in uint8.
  let unity: uint8 = data mod 10 #prende solo la parte delle unita.
  let decim: uint8 = data div 10 #prende la prima cifra e scarta la seconda in caso di 0 div 10 = 0).
  result = (decim shl 4) or unity #spaosta di 4 bit le decine e poi fa Or con le unità

proc writeData(self: var Ds1307) = #scrive i dati sul dispositivo correttamente.
  self.rawArrayData[0] = self.uint8ToBCD(0.uint8) #vuoto
  self.writeRegisters(0x00, 7) # [~]

# ----- END Private Procedures ------------


when isMainModule:
  import picostdlib
  import picostdlib/pico/[stdio]
  stdioInitAll()
  let
    sda = 2.Gpio
    scl = 3.Gpio
    blk = i2c1

  discard init(blk, 100_000)
  sda.setFunction(I2C); sda.pullUp()
  scl.setFunction(I2C); scl.pullUp()

  sleepMs(1500)
  echo("Inizializzo DS1307...")
  echo(fmt"----------> Version Lib = {ds1307Ver} <----------")
  var ds = initDs1307(blk)
  ds.setTime(11,58,12, H12, AM)
  ds.setDate(1,5,11,25)
  #ds.setTime("12:14:33")
  #ds.setDate("2025-05-27", 2)
  ds.setValues()
  #ds.setFormat(H24)
  echo("Raw Reg Init --> ", ds.rawArrayData)
  while true:
    echo(fmt"TIME: {ds.getHours():02}:{ds.getMinutes():02}:{ds.getSeconds():02}")
    echo(fmt"DATE: {ds.getDay()} - {ds.getMonthDay()}/{ds.getMonth()}/{2000 + ds.getYear()}")
    echo(fmt"Format Hours: {ds.getFormat()}")
    echo("-----------------------------------------------")
    echo(fmt"With GetTime(): {ds.getTime()}")
    echo(fmt"With GetDate(): {ds.getDate()}")
    echo("-----------------------------------------------")
    echo("Raw Reg Init --> ", ds.rawArrayData)
    echo("-----------------------------------------------")
    #echo("Seconds: ", ds.getSeconds())
    #echo("Minutes: ", ds.getMinutes())
    #echo("Hours: ", ds.getHours())
    #echo("RawReg--> ", ds.rawArrayData)
    #ds.enableDevice(true)
    sleepMs(500)
