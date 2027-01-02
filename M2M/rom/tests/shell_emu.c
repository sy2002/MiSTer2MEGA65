/*
** MiSTer2MEGA65: run the complete firmware on your computer
**
** The QNICE emulator (M2M/QNICE/emulator) knows the CPU, the UART and the SD
** card, but not the devices of MiSTer2MEGA65. This file adds what the Shell
** needs: the registers at 0xFFE0 to 0xFFFF, the window at 0x7000 with the
** devices behind it, the virtual drives of vdrives.vhd, devices that load
** cartridges and ROMs, and a user who presses keys.
**
** shell_emu.py builds it: it takes qnice.c, renames main(), lets
** access_memory() ask m2m_access() first, and includes this file at the end.
** It also writes the two input files and reads the output:
**
**    shell_emu <firmware .out> <devices> <script>
**
** Devices, all numbers hexadecimal:
**
**    M <device> <window> <offset> <word> <word> ...    content of a device
**    R <device>                                        loads cartridges or ROMs
**    S <0 or 1> <file name>                            SD card: tray, back
**
** Script, one command per line. Before each command the Shell gets the time to
** ask for a key a few times, so that the screen is complete:
**
**    key <mask> <ms>       press the keys of this mask (M2M$KEY_...) for this
**                          time, or as short as possible if it is 0
**    hold <mask> <ms>      only as the first command: these keys are held down
**                          for this time from the power-on on
**    screen                print the screen, as far as the menu is switched on
**    settings              print the bits of the menu
**    history <bit>         print when this bit of the menu has changed since
**                          the power-on: "@BIT <bit> <value> <microseconds>"
**    wait <ms>             let time go by
**    write <drive> <byte> <block>
**                          the core writes a block full of this byte. Without
**                          <block> it is the first one of the image
**    next <drive> <byte> <block>
**                          the same, but the drive waits until the Shell has
**                          taken the block before
**    row <drive> <byte> <blocks> <count>
**                          the core writes the first <blocks> blocks of the image
**                          one after the other, then again with the next byte, and
**                          so on until it has written <count> blocks
**    fill <drive> <byte> <blocks>
**                          the core has written the first <blocks> blocks of the
**                          image, and the Shell has them in the buffer
**    read <drive>          the core reads a block: "@READ DRIVE" now, and
**                          "@SERVED DRIVE" when it has the data
**    stamp                 from now on, a line "@AT <microseconds>" follows the
**                          events KEY, READ, SERVED, CONNECTED, RESET and RUN
**    late <command> ...    execute this command at the moment when the Shell
**                          sees the next key, too late for its last HANDLE_IO
**    at <address> <command> ...  execute this command when the CPU comes to this
**                          address of the firmware the next time. "; " separates
**                          two commands
**    pause <ms>            something else keeps the Shell busy for this time
**    delay <address> <ms>  the same each time when the CPU comes to this address
**    bounce <ms>           the slot changes and comes back at once ("@BOUNCE"). This
**                          resets the controller, and it is busy for this time
**    hit <ms>              the same in the middle of the next read of a sector
**    r8                    print the register R8, for "at": the argument of a
**                          routine
**    restart               a long press of the reset button: QNICE starts
**                          again, the RAM keeps its content
**    reset <ms>            the core resets itself for this time, and nobody has
**                          asked QNICE
**    stuck <drives>        the drives that keep a write request after the Shell has
**                          acknowledged it, lowest bit = drive 0
**    keep <drives>         the drives that keep their image during a reset
**                          ("Unmount on reset" is off), lowest bit = drive 0
**    card <0 or 1>         a card in the slot at the back: no, yes
**    swap <slot> <file>    another card in this slot (0 = tray, 1 = back), or
**                          none without a file. Nothing tells the Shell: as in
**                          the hardware, the controller starts the new card by
**                          itself, and the next access works
**    refuse <0 or 1>       the parser of the cartridge and ROM devices finds
**                          an error in every file: no, yes
**    sd <1 or 2> <0 or 1>  the next read (1) or write (2) of a sector on the SD
**                          card fails (0) or never ends (1). In both cases the
**                          controller needs a reset
**    slow <ms> <ms>        the next reset of the SD card controller takes the
**                          first time, and the first read after it the second one
**    memory <device> <window> <words>
**                          print the first words of a window of a device
**
** The real-time clock starts at 12:59:50 when the power goes on.
**
** Lines that begin with "@" come from this file, all others are the serial
** console of the Shell.
**
** What the core does here is less than on the hardware: it always reads the first
** block of the image, and all bytes of a block that it writes are the same. The
** suite drive-block tests the two routines that copy a block. And there is no
** short press of the reset button, which unmounts the drives while the Shell runs
** on.
**
** done by sy2002 in 2026 and licensed under GPL v3
*/

#define CYCLES_PER_INSTRUCTION  4
#define CYCLES_PER_MS           50000ULL
#define POLLS                   12      /* how often the Shell asks for a key before each command */
#define MAX_SILENCE             (60000 * CYCLES_PER_MS)     /* without a question for a key: the Shell hangs */

enum { DEV_VRAM = 0, DEV_COLOR = 1, DEV_CONFIG = 2, DEV_RTC = 6, DEV_STRINGS = 7, DEV_SYSINFO = 0xFF };
enum { CSR = 0xFFE0, OSM_XY = 0xFFE1, OSM_DXDY = 0xFFE2, KEYBOARD = 0xFFE8, CFD_ADDR = 0xFFF0, CFD_DATA = 0xFFF1,
       CFM_ADDR = 0xFFF2, CFM_DATA = 0xFFF3, RAMROM_DEV = 0xFFF4, RAMROM_WIN = 0xFFF5 };
enum { CSR_RESET = 0x0001, CSR_OSM = 0x0004, CSR_CONNECT = 0x0038, CSR_SD_MODE = 0x0040, CSR_SD_FORCE = 0x0080,
       CSR_SD_ACTIVE = 0x0100, CSR_START = 0x0839 };
/* window 0 of vdrives.vhd, and the windows of the drives */
enum { VD_MOUNT = 0, VD_SIZE_L = 2, VD_SIZE_H = 3, VD_TYPE = 4, VD_MOUNTED = 0xA };
enum { VD_LBA = 0, VD_BLOCKS = 2, VD_PLACE_L = 3, VD_PLACE_H = 4, VD_BYTES = 5, VD_WINDOW = 6, VD_OFFSET = 7, VD_RD = 8,
       VD_WR = 9, VD_ACK = 0xA, VD_DIN = 0xB, VD_DIRTY = 0xC, VD_FLUSHING = 0xD, VD_FLUSH = 0xE, VD_DELAY = 0xF };
enum { ROM_WINDOW = 0xFFFF, ROM_STATUS = 0, ROM_PARSER = 0x10, ROM_ERROR = 0x11, ROM_TEXT = 0x100 };

typedef struct window { unsigned device, number; unsigned short word[4096]; struct window *next; } window;

static window *windows, *selected;
static unsigned short registers[32], menu_bits[32], data_bits[32];
static struct { unsigned count; unsigned long long at[64]; } changes[512];      /* of the bits of the menu */
static unsigned drives, drives_device = 0x10000;        /* from the system info */
static unsigned long long flush_at[16];                 /* 0: the drive has no unsaved data */
static unsigned dirty_drives;                           /* one bit per drive: VD_DIRTY before the last write */
static unsigned kept_drives;                            /* unmount_on_reset_i = '0' */
static unsigned next_block[16][8][2], next_blocks[16];  /* byte and number: the drive hands them in later */
static struct { unsigned byte, blocks, count, done; } row[16];      /* the same for a long row of blocks */
static unsigned long long reset_until;                  /* of the core itself */
static int rom_devices[16], rom_device_count, rom_refuses;
static char *card[2];
static int back_card, attached = -1;
static unsigned sd_bad, sd_hangs, sd_busy;              /* the command that goes wrong; it never ends; right now */
static unsigned slow_reset, slow_read;                  /* in ms */
static unsigned late_sector;                            /* the one of the read that takes slow_read */
static int hit_read = -1;                               /* the next read is hit by a reset that takes this time */
static unsigned stuck_drives;                           /* they keep their request after the acknowledge */
extern unsigned char sd_data[];                         /* the sector buffer of sd.c */
static enum { NO_READ, NEXT_READ, READ_RUNS } sd_read;  /* the read that takes slow_read */
static unsigned long long now, last_poll, due, sd_ready;    /* sd_ready: the controller is busy until then */
static unsigned keys_down;
static unsigned long long key_down;                     /* when the last key went down */
static char late[200];                                  /* the command that waits for the next key */
static char at_command[200];                            /* and the one that waits for an address */
static unsigned at_address, delay_address;
static unsigned long long delay_cycles;                 /* 0: no address takes longer */
static int polls;
static int column;                                      /* of the serial console */
static int uart_polls;
static int stamps;
static const char *stopped;

static void say(const char *format, ...) {
  va_list arguments;
  if (column) putchar('\n');
  column = 0;
  va_start(arguments, format);
  vprintf(format, arguments);
  va_end(arguments);
  putchar('\n');
}

static void stamp(void) { if (stamps) say("@AT %llu", now / 50); }

/* ---- the serial console ------------------------------------------------- */

unsigned int uart_read_register(uart *state, unsigned int address) {
  if (address == SRA && ++uart_polls > 1000) stopped = "MONITOR";       /* it waits for a command */
  return address == SRA ? 2 : 0;                        /* nothing received, ready to transmit */
}

void uart_write_register(uart *state, unsigned int address, unsigned int value) {
  if (address != THRA) return;
  uart_polls = 0;
  if (value == '\r') return;
  putchar(value);
  column = value == '\n' ? 0 : column + 1;
}

void uart_hardware_initialization(uart *state) {}
void uart_run_down() {}

/* ---- the devices behind the window at 0x7000 ---------------------------- */

static window *find_window(unsigned device, unsigned number) {
  window *w;
  int i;
  for (w = windows; w; w = w->next)
    if (w->device == device && w->number == number) return w;
  w = calloc(1, sizeof(window));
  w->device = device;
  w->number = number;
  w->next = windows;
  if (device == DEV_CONFIG)
    for (i = 0; i < 4096; i++) w->word[i] = 0xEEEE;
  return windows = w;
}

static int is_rom_device(unsigned device) {
  int i;
  for (i = 0; i < rom_device_count; i++)
    if (rom_devices[i] == device) return 1;
  return 0;
}

/* Write 16 bits of the menu and remember when each of them has changed */
static void write_menu(unsigned bank, unsigned value) {
  unsigned bit, line, changed = menu_bits[bank] ^ value;
  for (bit = 0; bit < 16; bit++) {
    if (!(changed >> bit & 1)) continue;
    line = bank * 16 + bit;
    if (changes[line].count < 64) changes[line].at[changes[line].count] = now;
    changes[line].count++;
  }
  menu_bits[bank] = value;
}

static void print_history(unsigned line) {
  unsigned i;
  for (i = 0; i < changes[line].count && i < 64; i++)
    say("@BIT %u %u %llu", line, ~i & 1, changes[line].at[i] / 50);
  if (changes[line].count > 64) say("@BIT %u changed %u times", line, changes[line].count);
}

static int in_reset(void) { return registers[CSR - 0xFFE0] & CSR_RESET || now < reset_until; }

/* vdrives.vhd forgets everything but the delay while the core is in reset, apart
   from the drives that keep their image. A block that a drive has handed in and
   that the Shell has not taken yet is lost in both cases. */
static void reset_drives(unsigned kept) {
  unsigned drive;
  unsigned short *all = find_window(drives_device, 0)->word;
  for (drive = 0; drive < drives; drive++) {
    unsigned short *own = find_window(drives_device, drive + 1)->word;
    next_blocks[drive] = row[drive].count = 0;
    if (own[VD_WR] || (own[VD_DIRTY] && !(kept >> drive & 1))) say("@LOST DRIVE %d", drive);
    own[VD_RD] = own[VD_WR] = own[VD_ACK] = 0;
    own[VD_LBA] = own[VD_PLACE_L] = own[VD_PLACE_H] = own[VD_WINDOW] = own[VD_OFFSET] = 0;
    if (kept >> drive & 1) continue;
    own[VD_DIRTY] = own[VD_FLUSHING] = own[VD_FLUSH] = 0;
    flush_at[drive] = 0;
    dirty_drives &= ~(1 << drive);
  }
  if (!kept) memset(all, 0, 8 * sizeof(all[0]));
  all[VD_MOUNTED] &= kept;
}

static void hand_in(unsigned drive, unsigned byte, unsigned block) {
  unsigned short *own = find_window(drives_device, drive + 1)->word;
  own[VD_LBA] = block;
  own[VD_BLOCKS] = 1;
  own[VD_BYTES] = 512;
  own[VD_PLACE_L] = block * 512;
  own[VD_PLACE_H] = block * 512 >> 16;
  own[VD_WINDOW] = block / 8;
  own[VD_OFFSET] = block % 8 * 512;
  own[VD_DIN] = byte;
  own[VD_WR] = 1;
}

/* The next block of the row, if there is one */
static void hand_in_row(unsigned drive) {
  unsigned i = row[drive].done;
  if (i >= row[drive].count) return;
  row[drive].done++;
  hand_in(drive, row[drive].byte + i / row[drive].blocks, i % row[drive].blocks);
}

static void drive_written(unsigned number, unsigned offset, unsigned value) {
  unsigned drive;
  unsigned short *all = find_window(drives_device, 0)->word;
  if (number == 0 && offset == VD_MOUNT && value) {
    unsigned long size = all[VD_SIZE_H] << 16 | all[VD_SIZE_L];
    for (drive = 0; drive < drives; drive++)
      if (value >> drive & 1) {
        say("@%s DRIVE %d SIZE %ld TYPE %d", size ? "MOUNT" : "UNMOUNT", drive, size, all[VD_TYPE]);
        all[VD_MOUNTED] = (all[VD_MOUNTED] & ~(1 << drive)) | (size != 0) << drive;
        if (!size && find_window(drives_device, drive + 1)->word[VD_WR]) {      /* a drive without a disk is off */
          say("@LOST DRIVE %d", drive);
          find_window(drives_device, drive + 1)->word[VD_WR] = 0;
        }
      }
  }
  if (number >= 1 && number <= drives) {
    unsigned short *own = find_window(drives_device, number)->word;
    drive = number - 1;
    if (offset == VD_ACK && own[VD_RD] && !value) {             /* the drive has the block */
      own[VD_RD] = 0;
      say("@SERVED DRIVE %d", drive);
      stamp();
    }
    if (offset == VD_ACK && value && own[VD_WR]) {              /* the block arrived in the buffer */
      own[VD_WR] = stuck_drives >> drive & 1;
      own[VD_DIRTY] = 1;
      dirty_drives |= 1 << drive;
      own[VD_FLUSHING] = own[VD_FLUSH] = 0;
      flush_at[drive] = now + own[VD_DELAY] * CYCLES_PER_MS;
    }
    if (offset == VD_ACK && !value && next_blocks[drive]) {
      hand_in(drive, next_block[drive][0][0], next_block[drive][0][1]);
      memmove(next_block[drive][0], next_block[drive][1], --next_blocks[drive] * sizeof next_block[drive][0]);
    }
    else if (offset == VD_ACK && !value) hand_in_row(drive);
    if (offset == VD_FLUSHING && value) own[VD_FLUSH] = 0;
    if (offset == VD_DIRTY && !value) {
      own[VD_FLUSHING] = own[VD_FLUSH] = 0;
      flush_at[drive] = 0;
      /* the Shell has saved the data, or it has given up a drive that it has unmounted before */
      if (dirty_drives >> drive & 1) say("@%s DRIVE %d", all[VD_MOUNTED] >> drive & 1 ? "SAVED" : "DROPPED", drive);
      dirty_drives &= ~(1 << drive);
    }
  }
}

static void rom_written(unsigned device, unsigned short *word, unsigned offset, unsigned value) {
  static const char *names[] = {"UNLOADED", "LOADING", "ERROR", "LOADED"};
  static unsigned last[0x10000];                        /* the Shell sets idle at the start: no event */
  if (offset != ROM_STATUS || last[device] == value) return;
  last[device] = value;
  say("@ROM %04X %s", device, value < 4 ? names[value] : "?");
  word[ROM_PARSER] = value == 3 ? 2 + rom_refuses : 0;
  word[ROM_ERROR] = value == 3 && rom_refuses ? 0x0042 : 0;
}

/* The windows from 0x8000 on are no memory: a ROM device has its registers in the
   window 0xFFFF, and in the HyperRAM the bit 31 of the address selects the
   registers of the chip. Report who comes here without being asked for. */
static void window_event(unsigned device, unsigned number, unsigned offset, int write, unsigned value) {
  static unsigned reader = 0x10000;
  if (number < 0x8000 || device == DEV_CONFIG || device == DEV_STRINGS || device == DEV_SYSINFO || is_rom_device(device)) return;
  if (write) say("@WINDOW %04X WRITE %04X %03X %04X", device, number, offset, value);
  else if (reader != device) say("@WINDOW %04X READ %04X %03X", device, number, offset);     /* only the first one */
  if (!write) reader = device;
}

/* ---- the SD cards ------------------------------------------------------- */

/* sdcard.vhd: a reset by sdmux.vhd clears the number of the sector and the position, and ends the command that runs */
static void reset_controller(void) {
  sd_busy = 0;
  sd_read = NO_READ;
  sd_write_register(SD_DATA_POS, 0);
  sd_write_register(SD_ADDR_LO, 0);
  sd_write_register(SD_ADDR_HI, 0);
}

/* sdmux.vhd: the card at the back is preferred, unless QNICE decides */
static int active_card(void) {
  unsigned csr = registers[CSR - 0xFFE0];
  int active = csr & CSR_SD_MODE ? (csr & CSR_SD_FORCE) != 0 : back_card;
  if (active != attached) {
    if (attached >= 0) sd_write_register(SD_CSR, 0);    /* sdmux.vhd resets the controller */
    attached = active;
    reset_controller();
    sd_detach();
    if (card[active] && (active == 0 || back_card)) sd_attach(card[active]);
  }
  return active;
}

static int sd_is_busy(void) {
  if (sd_busy || now < sd_ready) return 1;
  if (sd_read == READ_RUNS) {                           /* it ends: its data comes into the sector buffer */
    unsigned low = sd_read_register(SD_ADDR_LO), high = sd_read_register(SD_ADDR_HI);
    sd_read = NO_READ;
    sd_write_register(SD_ADDR_LO, late_sector & 0xFFFF);
    sd_write_register(SD_ADDR_HI, late_sector >> 16);
    sd_write_register(SD_CSR, 1);
    sd_write_register(SD_ADDR_LO, low);
    sd_write_register(SD_ADDR_HI, high);
  }
  return 0;
}

/* The register for the commands. Return -1 if the controller of sd.c has to answer. */
static int sd_command(int write, unsigned value) {
  if (!write) return sd_is_busy() ? 0x8000 : -1;
  if (value == 0) {                                     /* the reset of the controller */
    sd_busy = 0;
    sd_ready = now + slow_reset * CYCLES_PER_MS;
    sd_read = slow_read ? NEXT_READ : NO_READ;
    slow_reset = 0;
  }
  else if (sd_is_busy()) return value;
  else if (value == 1 && hit_read >= 0) {
    say("@BOUNCE");
    reset_controller();
    sd_ready = now + hit_read * CYCLES_PER_MS;
    hit_read = -1;
    return value;
  }
  else if (value == 1 && sd_read == NEXT_READ) {
    sd_read = READ_RUNS;
    late_sector = sd_read_register(SD_ADDR_HI) << 16 | sd_read_register(SD_ADDR_LO);    /* sdcard.vhd takes it now */
    sd_ready = now + slow_read * CYCLES_PER_MS;
    slow_read = 0;
    return value;
  }
  else if (value == sd_bad) {
    sd_bad = 0;
    if (sd_hangs) { sd_busy = 1; return value; }
    sd_write_register(SD_ADDR_HI, 0xFFFF);              /* there is no such sector on the card */
  }
  return -1;
}

/* ---- all accesses of the CPU to the memory ------------------------------ */

static int execute_command(const char *line);

/* The seconds, minutes and hours of rtc_controller.vhd, two decimal digits each */
static void tell_time(unsigned short *word) {
  unsigned seconds = (12 * 60 + 59) * 60 + 50 + now / (1000 * CYCLES_PER_MS);
  unsigned part[] = { seconds % 60, seconds / 60 % 60, seconds / 3600 % 24 };
  int i;
  for (i = 0; i < 3; i++) word[1 + i] = part[i] / 10 << 4 | part[i] % 10;
}

static int m2m_access(unsigned address, int write, unsigned value) {
  unsigned short *reg = &registers[address & 0x1F];
  unsigned old, offset = address & 0xFFF;

  if (address < 0x7000) {
    if (write) { say("@ROM WRITE %04X", address); stopped = "WRITE INTO THE FIRMWARE"; }
    return write ? value : -1;
  }
  if (address < 0x8000) {
    if (!selected) selected = find_window(registers[RAMROM_DEV - 0xFFE0], registers[RAMROM_WIN - 0xFFE0]);
    window_event(selected->device, selected->number, offset, write, value);
    if (selected->device == DEV_RTC) tell_time(selected->word);
    if (!write) return selected->word[offset];
    if (selected->device == DEV_CONFIG || selected->device == DEV_STRINGS || selected->device == DEV_SYSINFO) {
      say("@WRITE INTO DEVICE %04X", selected->device);
      return value;
    }
    if (selected->device == drives_device && in_reset() && !(selected->number && offset == VD_DELAY)) {
      /* no effect, unless the drive keeps its image */
      if (!kept_drives || (selected->number && !(kept_drives >> (selected->number - 1) & 1))) return value;
      if (!selected->number && offset == VD_MOUNT) value &= kept_drives;
      if (selected->number && offset == VD_ACK) value = 0;
    }
    selected->word[offset] = value;
    if (selected->device == drives_device) drive_written(selected->number, offset, value);
    if (selected->number == ROM_WINDOW && is_rom_device(selected->device))
      rom_written(selected->device, selected->word, offset, value);
    return value;
  }
  switch (address) {
    case IO_CYC_LO:  return write ? value : now & 0xFFFF;
    case IO_CYC_MID: return write ? value : now >> 16 & 0xFFFF;
    case IO_CYC_HI:  return write ? value : now >> 32 & 0xFFFF;
    case KEYBOARD:
      if (write) return value;
      last_poll = now;
      polls++;
      if (keys_down && *late) { execute_command(late); *late = 0; }
      return ~keys_down & 0xFFFF;
    case CSR:
      if (!write) return (*reg & ~CSR_SD_ACTIVE) | (active_card() ? CSR_SD_ACTIVE : 0);
      old = *reg;
      *reg = value;
      if ((old ^ value) & CSR_RESET) {
        say(value & CSR_RESET ? "@RESET" : "@RUN");
        stamp();
        if (value & CSR_RESET) reset_drives(kept_drives);
      }
      if ((old ^ value) & CSR_CONNECT)
      {
        say("@CONNECTED %s %d MS AFTER THE LAST KEY", (value & CSR_CONNECT) == CSR_CONNECT ? "ALL" :
            value & CSR_CONNECT ? "SOME" : "NONE", (int)((now - key_down) / CYCLES_PER_MS));
        stamp();
      }
      if (~old & value & CSR_OSM)
        say("@OPEN %dx%d", registers[OSM_DXDY - 0xFFE0] >> 8, registers[OSM_DXDY - 0xFFE0] & 0xFF);
      active_card();
      return value;
    case IO_SD_BASE_ADDRESS + SD_CSR: return sd_command(write, value);
    case IO_SD_BASE_ADDRESS + SD_DATA:          /* as in sdcard.vhd: a write has no effect, and all bytes read as the first one */
      return !sd_is_busy() ? -1 : write ? value : sd_data[0];
    case CFD_DATA:
      if (write) data_bits[registers[CFD_ADDR - 0xFFE0] & 31] = value;
      return data_bits[registers[CFD_ADDR - 0xFFE0] & 31];
    case CFM_DATA:
      if (write) write_menu(registers[CFM_ADDR - 0xFFE0] & 31, value & 0xFFFF);
      return menu_bits[registers[CFM_ADDR - 0xFFE0] & 31];
    case RAMROM_DEV:
    case RAMROM_WIN:
      if (write) { *reg = value; selected = NULL; }
      return *reg;
  }
  if (address >= 0xFFE0) {
    if (write) *reg = value;
    return *reg;
  }
  return -1;
}

/* ---- the user ----------------------------------------------------------- */

/* One line per line of the window. Behind it stands the color: ">" if a part of
   the line is highlighted, "#" if it has the color of a title. Then follow the
   first and the last column of each part in one of these colors. */
static void print_screen(void) {
  unsigned short *text = find_window(DEV_VRAM, 0)->word, *color = find_window(DEV_COLOR, 0)->word;
  int width = find_window(DEV_SYSINFO, 0x10)->word[0] >> 8;
  int left = registers[1] >> 8, top = registers[1] & 0xFF, dx = registers[2] >> 8, dy = registers[2] & 0xFF, x, y;
  if (!(registers[0] & CSR_OSM)) { say("@SCREEN OFF"); return; }
  say("@SCREEN %d %d %d %d", left, top, dx, dy);
  for (y = top; y < top + dy; y++) {
    char sign = ' ', last = ' ', parts[1000] = "";
    int first = 0;
    putchar('|');
    for (x = left; x < left + dx; x++) {
      int c = text[y * width + x] & 0xFF, a = color[y * width + x] & 0xFF;
      char now = a == 0x8B || a == 0x8E ? '>' : a == 0x0E ? '#' : ' ';
      if (now == '>' || (now == '#' && sign == ' ')) sign = now;
      if (now != last) {
        if (last != ' ') sprintf(parts + strlen(parts), " %d-%d", first, x - left - 1);
        first = x - left;
        last = now;
      }
      switch (c) {
        case 0: c = ' '; break;
        case 7: c = '*'; break;
        case 16: c = '>'; break;
        case 17: c = '<'; break;
        case 251: c = 'x'; break;
        case 186: c = '#'; break;
        case 196: case 205: c = '-'; break;
        case 254: c = '.'; break;
        case 182: case 185: case 187: case 188: case 199: case 200: case 201: case 204: c = '+'; break;
        default: if (c < 32 || c > 126) c = '?';
      }
      putchar(c);
    }
    if (last != ' ') sprintf(parts + strlen(parts), " %d-%d", first, dx - 1);
    printf("|%c%s\n", sign, parts);
  }
}

static void restart(void) {
  int i;
  say("@RESTART");
  for (i = 0; i < 32; i++) write_menu(i, 0);
  registers[0] = CSR_START;
  registers[RAMROM_DEV - 0xFFE0] = registers[RAMROM_WIN - 0xFFE0] = 0;
  selected = NULL;
  reset_drives(0);
  write_register(SR, 1);
  write_register(PC, 0);
}

/* Return 0 if there is no such command. */
static int execute_command(const char *line) {
  char name[20] = "";
  unsigned a = 0, b = 0, c = 0, d = 0;
  int i;
  sscanf(line, "%19s %x %x %x %x", name, &a, &b, &c, &d);
  if (!strcmp(name, "key") || !strcmp(name, "hold")) {
    say("@KEY %04X", a);
    stamp();
    keys_down = a;
    key_down = now;
    polls = -4;                                         /* a round of a loop may ask more than once */
    due = now + b * CYCLES_PER_MS;
  }
  else if (!strcmp(name, "wait")) due = now + a * CYCLES_PER_MS;
  else if (!strcmp(name, "screen")) print_screen();
  else if (!strcmp(name, "settings")) {
    say("@SETTINGS");
    for (i = 0; i < 32; i++) printf("%04X%s", menu_bits[i], i % 16 == 15 ? "\n" : " ");
  }
  else if (!strcmp(name, "history")) print_history(a & 511);
  else if (!strcmp(name, "write")) hand_in(a, b, c);
  else if (!strcmp(name, "next")) {
    if (!find_window(drives_device, a + 1)->word[VD_WR]) hand_in(a, b, c);
    else {
      next_block[a][next_blocks[a]][0] = b;
      next_block[a][next_blocks[a]++][1] = c;
    }
  }
  else if (!strcmp(name, "row")) {
    row[a].byte = b;
    row[a].blocks = c;
    row[a].count = d;
    row[a].done = 0;
    hand_in_row(a);
  }
  else if (!strcmp(name, "fill")) {
    unsigned buffer = find_window(DEV_SYSINFO, 0)->word[0x100 + a];
    for (i = 0; i < c * 512; i++) find_window(buffer, i >> 12)->word[i & 0xFFF] = b;
    find_window(drives_device, a + 1)->word[VD_DIRTY] = 1;
    dirty_drives |= 1 << a;
    flush_at[a] = now + find_window(drives_device, a + 1)->word[VD_DELAY] * CYCLES_PER_MS;
  }
  else if (!strcmp(name, "read")) {
    unsigned short *own = find_window(drives_device, a + 1)->word;
    own[VD_BLOCKS] = 1;
    own[VD_BYTES] = 512;
    own[VD_RD] = 1;
    say("@READ DRIVE %d", a);
    stamp();
  }
  else if (!strcmp(name, "stamp")) stamps = 1;
  else if (!strcmp(name, "r8")) say("@R8 %04X", read_register(8));
  else if (!strcmp(name, "late")) strcpy(late, line + 5);
  else if (!strcmp(name, "at")) { at_address = a; strcpy(at_command, strchr(line + 3, ' ') + 1); }
  else if (!strcmp(name, "pause")) now += a * CYCLES_PER_MS;
  else if (!strcmp(name, "delay")) { delay_address = a; delay_cycles = b * CYCLES_PER_MS; }
  else if (!strcmp(name, "bounce")) { say("@BOUNCE"); reset_controller(); sd_ready = now + a * CYCLES_PER_MS; }
  else if (!strcmp(name, "hit")) hit_read = a;
  else if (!strcmp(name, "stuck")) stuck_drives = a;
  else if (!strcmp(name, "restart")) restart();
  else if (!strcmp(name, "reset")) {
    say("@RESET BY THE CORE");
    reset_until = now + a * CYCLES_PER_MS;
    reset_drives(kept_drives);
  }
  else if (!strcmp(name, "keep")) kept_drives = a;
  else if (!strcmp(name, "card")) {
    back_card = a;
    if (attached == 1) attached = -1;
    active_card();
  }
  else if (!strcmp(name, "swap")) {
    char file[150] = "";
    sscanf(line, "%*s %*x %149s", file);
    card[a & 1] = *file ? strdup(file) : NULL;
    if (attached == (a & 1)) attached = -1;
    active_card();                                      /* attaches the new one */
  }
  else if (!strcmp(name, "refuse")) rom_refuses = a;
  else if (!strcmp(name, "sd")) { sd_bad = a; sd_hangs = b; }
  else if (!strcmp(name, "slow")) { slow_reset = a; slow_read = b; }
  else if (!strcmp(name, "memory")) {
    if (column) putchar('\n');
    column = 0;
    printf("@MEMORY %04X %04X", a, b);
    for (i = 0; i < c && i < 4096; i++) printf(" %04X", find_window(a, b)->word[i]);
    putchar('\n');
  }
  else { say("@UNKNOWN COMMAND %s", name); return 0; }
  return 1;
}

/* Execute the next command of the script. Return 0 at its end. */
static int next_command(FILE *script) {
  char line[200];
  return fgets(line, sizeof line, script) && execute_command(line);
}

static int begins_with_hold(FILE *script) {
  char first[5] = "";
  int found = fread(first, 1, 4, script) == 4 && !strcmp(first, "hold");
  rewind(script);
  return found;
}

static void read_devices(const char *file_name) {
  static char line[70000];
  FILE *f = fopen(file_name, "r");
  if (!f) { perror(file_name); exit(2); }
  while (fgets(line, sizeof line, f)) {
    char *p = line + 1;
    unsigned device = strtoul(p, &p, 16);
    if (*line == 'R') rom_devices[rom_device_count++] = device;
    else if (*line == 'S') { card[device] = strdup(p + 1); card[device][strcspn(card[device], "\n")] = 0; }
    else if (*line == 'M') {
      unsigned number = strtoul(p, &p, 16), offset = strtoul(p, &p, 16);
      unsigned short *word = find_window(device, number)->word;
      char *end;
      for (;; p = end) {
        unsigned value = strtoul(p, &end, 16);
        if (end == p) break;
        word[offset++ & 0xFFF] = value;
      }
    }
  }
  fclose(f);
  drives = find_window(DEV_SYSINFO, 0)->word[0];
  if (drives) drives_device = find_window(DEV_SYSINFO, 0)->word[1];
}

int main(int argc, char **argv) {
  unsigned i, lowest = 0xFFFF, lowest_browser = 0xFFFF, deepest = 0, browser_stack;
  FILE *script;

  if (argc != 5) { fprintf(stderr, "usage: shell_emu <firmware> <devices> <script> <end of the stack of the browser>\n"); return 2; }
  reset_machine();
  if (load_binary_file(argv[1])) return 2;
  read_devices(argv[2]);
  if (!(script = fopen(argv[3], "r"))) { perror(argv[3]); return 2; }
  browser_stack = strtoul(argv[4], NULL, 16);
  srand(1);                                             /* the RAM contains anything after a power-on */
  for (i = 0x8000; i < 0xFF00; i++) gbl$memory[i] = rand() & 0xFFFF;
  registers[0] = CSR_START;
  reset_drives(0);
  for (i = 0; i < drives; i++) find_window(drives_device, i + 1)->word[VD_DELAY] = 2000;
  write_register(PC, 0);
  m2m_active = 1;
  if (begins_with_hold(script)) next_command(script);

  while (!stopped) {
    unsigned sp;
    if (*at_command && read_register(PC) == at_address) {
      char commands[sizeof at_command], *command = commands, *end;
      strcpy(commands, at_command);
      *at_command = 0;
      while ((end = strstr(command, "; "))) { *end = 0; execute_command(command); command = end + 2; }
      execute_command(command);
    }
    if (delay_cycles && read_register(PC) == delay_address) now += delay_cycles;
    if (execute()) { stopped = "HALT"; break; }
    now += CYCLES_PER_INSTRUCTION;

    /* what the test needs to know about the memory */
    sp = read_register(SP);
    if (sp > 0x8000) {
      if (sp <= browser_stack) { if (sp < lowest) lowest = sp; }
      else if (sp < lowest_browser) lowest_browser = sp;
    }
    i = read_register(SR) >> 8;
    if (i > deepest) deepest = i;

    for (i = 0; i < drives; i++)
      if (flush_at[i] && now >= flush_at[i]) {          /* no block for a while: it can be saved */
        find_window(drives_device, i + 1)->word[VD_FLUSH] = 1;
        flush_at[i] = 0;
      }
    if (now - last_poll > MAX_SILENCE) stopped = "SILENCE";
    if (polls < 0 || now < due) continue;
    if (keys_down) { keys_down = 0; polls = 0; }
    if (polls >= POLLS) {
      polls = 0;
      if (!next_command(script)) stopped = "END";
    }
  }
  m2m_active = 0;
  if (strcmp(stopped, "END")) { say("@PC %04X", read_register(PC)); print_screen(); }
  say("@STACK %04X %04X BANK %d", lowest, lowest_browser, deepest);
  say("@%s", stopped);
  return 0;
}
