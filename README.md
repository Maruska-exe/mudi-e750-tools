# mudi-e750-tools

Small shell tools that make the **GL.iNet GL-E750 (Mudi)** portable 4G router
look after itself: push notifications, a connectivity watchdog, battery and
temperature guards, remote commands (status, cell location, modem restart,
power-off, wipe) via ntfy **or SMS**, SMS forwarding and live data on the OLED.

Everything runs on the stock GL.iNet firmware: plain BusyBox `sh`, cron and
[ntfy](https://ntfy.sh) for notifications. No extra packages, no cloud account.

> Tested on **GL-E750V2**, firmware **4.3.31** (OpenWrt 22.03.4), Quectel
> EM060K modem, Czech carrier O2. Other versions may need small changes. Use at
> your own risk.

🇨🇿 [Česky níže](#česky)

## Features

| Script | Runs | What it does |
|---|---|---|
| `mudi-watchdog.sh` | every 2 min | Pings through the modem. On failure logs the state of every layer to `/root/netlog.txt`; after ~4 min restarts the modem (`AT+CFUN=1,1`) and notifies you once the internet is back |
| `99-mudi-qsclk` (hotplug) | on modem up | Disables modem sleep (`AT+QSCLK=0,0`), which the modem forgets on every restart |
| `mudi-battery.sh` | every 2 min | While discharging: warning at 20 %, urgent at 15 % and 11 % ("plug me in now"), notifies and powers off at 10 %. Notifications carry **[Power off] [Info]** buttons |
| `mudi-temp.sh` | every 2 min | Hot: warning at 45 °C, urgent at 51 °C. Cold: warning at 3 °C, urgent at 0 °C (extra loud if it is charging in frost). Hysteresis, no spam |
| `mudi-cmd.sh` | every minute | Remote commands from anywhere (works behind CGNAT): status report, serving cell, modem restart, power-off, factory reset. Via a private ntfy topic, optionally also by **SMS with a password** - works even when mobile data is down |
| `mudi-sms2ntfy.sh` | every minute | Forwards every SMS (incl. diacritics / UCS2) to ntfy, then marks it read so the envelope icon disappears |
| `mudi-ntfy2sms.sh` | every minute | **Opt-in.** Send an SMS from the router's SIM by posting `NUMBER TEXT` to a private ntfy topic (UTF-8/diacritics, daily limit, optional whitelist, stale commands ignored) |
| `mudi-display.sh` | every minute | Battery %, temperature and charge cycles on the OLED (last screen, short-press the button) |

## Install

You need shell access to the router: SSH, or a web terminal
(GL admin panel → Applications → Plug-ins → `luci-app-ttyd`, then LuCI →
Services → Terminal).

```sh
cd /tmp
curl -L https://github.com/Maruska-exe/mudi-e750-tools/archive/refs/heads/main.tar.gz | tar -xzf -
cd mudi-e750-tools-main
sh install.sh
```

The installer generates **random, secret ntfy topic names** for you and prints
them at the end. Install the **ntfy** app on your phone and subscribe (+) to
the printed `NTFY_TOPIC` (notifications) and `NTFY_CMD_TOPIC` (commands).
That's it - no file editing needed.

**Upgrading** from an older version: run the same commands again. Your config
is kept, new settings are appended with their defaults, the old
`mudi-remote-off.sh` is replaced by `mudi-cmd.sh` (your `OFF_WORD` becomes
`CMD_OFF`).

Forgot the topics? Show them again with:

```sh
grep NTFY_ /etc/mudi-tools.conf
```

### Changing settings without an editor

Every setting lives in `/etc/mudi-tools.conf`. If you don't know `vi`, change
any value with one `sed` command (`NAME` = setting, `VALUE` = new value):

```sh
sed -i 's|^NAME=.*|NAME=VALUE|' /etc/mudi-tools.conf
```

Examples:

```sh
# Czech notifications + Czech command words
sed -i 's|^MSG_LANG=.*|MSG_LANG=cs|' /etc/mudi-tools.conf
sed -i 's|^CMD_OFF=.*|CMD_OFF=vypni|; s|^CMD_WHERE=.*|CMD_WHERE=kde|; s|^CMD_FIX=.*|CMD_FIX=oprav|' /etc/mudi-tools.conf
# warn at 25 % battery instead of 20 %
sed -i 's|^BAT_WARN=.*|BAT_WARN=25|' /etc/mudi-tools.conf
# turn ON sending SMS via ntfy (generates a random topic and shows it)
T=mudi-sms-$(head -c 12 /dev/urandom | hexdump -v -e '12/1 "%02x"')
sed -i "s|^NTFY_SMS_TOPIC=.*|NTFY_SMS_TOPIC=$T|" /etc/mudi-tools.conf
grep NTFY_SMS_TOPIC /etc/mudi-tools.conf
# add a country code so you can type numbers without it
sed -i 's|^SMS_DEFAULT_CC=.*|SMS_DEFAULT_CC=420|' /etc/mudi-tools.conf
```

Changes take effect within a minute, no restart needed.

Don't want some feature? Delete its line in LuCI → System → Scheduled Tasks.
Remove everything with `sh uninstall.sh`.

### Configuration (`/etc/mudi-tools.conf`)

* `NTFY_TOPIC` / `NTFY_CMD_TOPIC` – **two different long random names**
  (the installer creates them for you).
  On public ntfy.sh, topic names are the only protection: whoever knows
  `NTFY_TOPIC` reads your notifications (including SMS text!), whoever knows
  `NTFY_CMD_TOPIC` can read your router status and cell, restart the modem or switch the router off (a wipe additionally needs `WIPE_CODE`). Messages are **not end-to-end
  encrypted** – the server operator can read them. If you receive 2FA codes by
  SMS, consider a self-hosted ntfy server or access tokens.
* `MODEM_BUS`, `MODEM_IFACE`, `WWAN_DEV` – defaults fit the Mudi. Check with
  `ubus list "network.interface.*"` and `ls /etc/spool/sms/incoming/`.
* `MSG_LANG` – `en` or `cs` (notifications, replies, OLED).
* Thresholds for battery and temperature. Why the cold alerts: Li-ion cells
  can discharge below 0 °C, but **charging below 0 °C plates lithium metal**
  on the anode – permanent capacity loss and a safety risk. The sensor sits
  inside the case, so the air outside is even colder than the reading.

### Remote commands

Post one word to `NTFY_CMD_TOPIC` from the ntfy app (or tap a button under a
battery / temperature / info notification). The router checks every minute and
answers to `NTFY_TOPIC`.

| Word (default) | What it does |
|---|---|
| `info` | Battery, charging, temperature, cycles, operator, band, signal (RSRP/RSRQ/SINR), internet + ping, uptime, data since boot, Wi-Fi clients, outages today, SMS sent today |
| `where` | Approximate location from the serving cell: address (optional), coordinates + map link, and the raw cell (MCC-MNC, TAC, CID, eNB/sector, band, RSRP). See *Location for `where`* below |
| `fix` | Restarts the modem (`AT+CFUN=1,1`), you get "internet OK" once it's back |
| `poweroff` | Powers the router off |
| `wipe CODE` | **Factory reset** (`firstboot`), only if `WIPE_CODE` is set. See below |

Each message is processed once (the position is saved *before* the command
runs, so a power-off never repeats after the next boot) and commands older than
10 minutes are ignored. Rename the words with `CMD_INFO`, `CMD_WHERE`,
`CMD_FIX`, `CMD_OFF`. `BUTTONS=0` removes the buttons from notifications.

### Location for `where` (optional)

The router only knows *which cell* it uses, not where that cell is. Two
optional steps turn it into an address - designed so that nobody learns where
you are from your queries:

1. **Offline cell database.** Create a free account at
   [opencellid.org](https://opencellid.org), copy your API token, then run once
   on the router: `mudi-celldb.sh`. It asks for the token (hidden, not stored),
   downloads the export for your country and keeps only the LTE cells of your
   own operator in `/etc/mudi-cells.csv` (a few hundred kB). The lookup then
   happens **on the router** - OpenCelliD only ever sees one download per
   country. Refresh it every few months the same way.
2. **Street and town (opt-in).** Set
   `GEOCODE_URL=https://nominatim.openstreetmap.org` and the coordinates are
   turned into "street, district, town" via OpenStreetMap. Nominatim sees the
   approximate coordinates of the cell - no account, no cell ID. Leave it empty
   to stay fully offline (you get coordinates and a map link).

Keep in mind this is the estimated position **of the cell**, not of you:
usually a few hundred metres in towns, kilometres in the countryside. The SMS
reply is transliterated to plain ASCII so it fits into one 160-character SMS.

### Commands by SMS (opt-in)

When mobile data is stuck, ntfy can't reach the router - but SMS still can.
Set a password and your number(s):

```sh
sed -i 's|^SMS_CMD_PASS=.*|SMS_CMD_PASS=SomeSecretWord|' /etc/mudi-tools.conf
sed -i 's|^SMS_CMD_ALLOW=.*|SMS_CMD_ALLOW=420777123456|' /etc/mudi-tools.conf
```

Then text the router's SIM `SomeSecretWord info` (or `where`, `fix`,
`poweroff`, `wipe CODE`). The command must come from an allowed number **and**
start with the password (case-sensitive; the command word isn't). The answer
comes back as a short SMS (at most `SMS_CMD_MAX` per day, default 10) and in
full to `NTFY_TOPIC`. Command SMS are not forwarded, so the password never
lands on ntfy. Anything else is forwarded as a normal SMS - including
attempts from other numbers. SMS sender numbers can be spoofed; the password
is the real protection, and it travels in plain text through the carrier.

### Remote wipe (opt-in)

`wipe CODE` sends a last urgent notification (and SMS), deletes the SMS stored
in the modem and runs `firstboot -y && reboot`: every setting is erased -
Wi-Fi passwords, VPN keys, ntfy topics, these scripts, stored SMS, logs **and
the saved SIM PIN**, so on the next boot the SIM stays locked. Enable it with a
random code (at least 6 characters):

```sh
C=$(head -c 4 /dev/urandom | hexdump -v -e '4/1 "%02x"')
sed -i "s|^WIPE_CODE=.*|WIPE_CODE=$C|" /etc/mudi-tools.conf
echo "wipe $C"
```

Limits: it only works while the router is on and connected; it is not a
forensic erase (flash memory can keep old blocks); there is no undo - keep a
backup (LuCI → System → Backup) somewhere safe. It is never offered as a button.

### Sending SMS (opt-in)

Set `NTFY_SMS_TOPIC` (a third random name – see the `sed` example above, it
generates one for you), subscribe to it in the ntfy app and post a message like `420777123456 Hello from the road`.
Within a minute the router sends it and reports the result to `NTFY_TOPIC`.

Safeguards: full international numbers only (premium short codes can't pass),
at most `SMS_MAX` per day (default 20), commands older than 10 minutes are
dropped, each command is processed once. For extra safety create
`/etc/mudi-ntfy2sms.allow` with one allowed number per line.
⚠️ Anyone who knows `NTFY_SMS_TOPIC` can send SMS from your SIM.

## Findings (things we learned the hard way)

* **The GL firmware doesn't really watch the connection.** Its
  `modem_net_monitor` (`/lib/functions/modem.sh`) exits immediately if a SIM PIN
  is configured, and even when it runs it only reacts when the interface has
  *no IP*. The common Mudi failure – IP present, display says online, but no
  data flows – is never detected. Only toggling standby helped. The watchdog
  here tests real traffic and restarts the modem instead.
* **`AT+CFUN=1,1`** is a software equivalent of toggling standby: the modem
  reboots, re-enumerates and GL redials (including entering the stored PIN).
* **`AT+QSCLK` is not persistent** – it's back to `1,1` after every reboot or
  standby toggle; hence the hotplug script.
* **BusyBox cron does not treat `%` specially.** Unlike classic cron, writing
  `\%` in a crontab breaks the command (the backslash stays in).
* **UCS2 SMS & shell variables:** messages with diacritics are stored by
  smstools3 as raw UCS-2BE. They contain NUL bytes, which `ash` silently drops
  from variables, so the text gets corrupted. There's no `iconv` on the
  firmware, so `mudi-sms2ntfy.sh` converts UCS-2 → UTF-8 itself, reading exactly
  `2 × Length` bytes from the end of the file.
* **"Mark as read" in the GL UI = moving the file** from
  `/etc/spool/sms/incoming/<bus>/` to `/etc/spool/sms/storage/<bus>/`.
  The OLED envelope icon follows the `incoming` folder.
* **Sending SMS = dropping a file** into `/etc/spool/sms/outgoing/<bus>/`
  (`To: <number>`, blank line, text). With the header `Alphabet: UTF-8`
  smstools3 converts the text to UCS2 by itself. Write the file on the same
  filesystem first and `mv` it in, so smsd never picks up a half-written file.
* **smsd's real config is generated** to `/tmp/smstools.cfg` at every start
  (`/etc/smsd.conf` is only a template), so the forwarder polls the spool folder
  instead of hooking into smsd.
* **OLED custom page:** `ubus call mcu cmd_json '{"display_mask":"1f","custom_en":"1","content":"..."}'`
  – up to 64 characters, wraps every 16. It's always the last screen.
* **Power off from software:** `ubus call mcu cmd_json '{"poweroff":"1"}'`.
  Plain `poweroff` only halts Linux; the MCU keeps the board powered.
* **ntfy action buttons:** an `Actions: http, Label, https://ntfy.sh/CMD_TOPIC, body=info`
  header makes the *phone* post `info` to the command topic when tapped – so a
  button works from anywhere, not just on the router's LAN.
* **Serving cell:** `AT+QENG="servingcell"` → CID and TAC are hex; eNB = CID / 256,
  sector = CID % 256 (that's what cellmapper.net shows).
* **The EM060K-GL has a GNSS receiver** (`AT+QGPS=1`, `AT+QGPSLOC=2`), but the
  Mudi has no GPS antenna: indoors it saw one satellite at SNR 18, no fix.
* **MCU status:** `ubus call mcu status` → `charge_percent`, `charging_status`
  (`1` = charging on this unit), `temperature`, `charge_cnt`.

## License

MIT

---

## Česky

Sada skriptů pro **GL.iNet GL-E750 (Mudi)**, které z něj udělají
samoobslužný router: notifikace na mobil přes ntfy, hlídání výpadků internetu
s automatickým restartem modemu, hlídání baterie (20/15/11/10 %) a teploty
(horko i mráz), vzdálené příkazy (stav, buňka, restart modemu, vypnutí,
smazání) přes ntfy **i přes SMS s heslem**, přeposílání SMS (i s diakritikou), odesílání SMS přes ntfy (volitelné) a živá
data na displeji.

**Instalace:** potřebuješ přístup do příkazové řádky routeru (SSH, nebo webový
terminál: GL panel → Applications → Plug-ins → `luci-app-ttyd`, pak LuCI →
Services → Terminal). Pak stačí příkazy ze sekce *Install* výše. Instalátor
sám vygeneruje tajné náhodné názvy ntfy kanálů a na konci je vypíše, takže je
jen přidáš do aplikace ntfy. Nic se nemusí editovat. Kdo chce něco změnit
(třeba vypínací slovo na `vypni`), najde hotové příkazy v sekci *Changing
settings without an editor*.

**Pozor:** názvy ntfy kanálů fungují jako hesla. Kdo zná `NTFY_TOPIC`, čte
tvoje notifikace včetně textu SMS. Kdo zná `NTFY_CMD_TOPIC`, může ti vypnout
router. Zprávy na ntfy.sh nejsou šifrované end-to-end.

Česky přepneš notifikace i příkazy takto:

```sh
sed -i 's|^MSG_LANG=.*|MSG_LANG=cs|' /etc/mudi-tools.conf
sed -i 's|^CMD_OFF=.*|CMD_OFF=vypni|; s|^CMD_WHERE=.*|CMD_WHERE=kde|; s|^CMD_FIX=.*|CMD_FIX=oprav|' /etc/mudi-tools.conf
```

**Příkazy** (do kanálu `NTFY_CMD_TOPIC`, nebo tlačítkem pod notifikací):
`info` (kompletní stav), `kde` (přibližná poloha podle buňky – adresa
a odkaz na mapu, když si jednou stáhneš offline databázi buněk příkazem
`mudi-celldb.sh` a volitelně zapneš `GEOCODE_URL`), `oprav` (restart
modemu), `vypni`, `wipe KÓD` (tovární reset, jen když nastavíš `WIPE_CODE`).
**Přes SMS** to funguje i bez dat: nastav `SMS_CMD_PASS` a `SMS_CMD_ALLOW`
a pošli na SIM routeru třeba `TvojeHeslo info`. Odpověď přijde SMSkou i do
ntfy, heslo se do ntfy nikdy nepřepošle.

**Aktualizace** ze starší verze: spusť instalaci znovu, nastavení zůstanou.

Nechceš některou funkci? Smaž její řádek v LuCI → System → Scheduled Tasks.
Odinstalace: `sh uninstall.sh`.
