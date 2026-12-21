# mudi-e750-tools

Small shell tools that make the **GL.iNet GL-E750 (Mudi)** portable 4G router
look after itself: push notifications, a connectivity watchdog, battery and
temperature guards, remote power-off, SMS forwarding and live data on the OLED.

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
| `mudi-battery.sh` | every 5 min | Warns at 20 %, notifies and powers off at 10 % (only while not charging) |
| `mudi-temp.sh` | every 2 min | Warns at 45 °C, urgent alert at 51 °C, with hysteresis (no spam) |
| `mudi-remote-off.sh` | every 5 min | Power the router off from anywhere by posting a word to a private ntfy topic (works behind CGNAT) |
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
vi /etc/mudi-tools.conf      # set your ntfy topics (see below)
```

Then install the **ntfy** app on your phone and subscribe to `NTFY_TOPIC`.

Don't want some feature? Delete its line in LuCI → System → Scheduled Tasks.
Remove everything with `sh uninstall.sh`.

### Configuration (`/etc/mudi-tools.conf`)

* `NTFY_TOPIC` / `NTFY_CMD_TOPIC` – **two different long random names.**
  On public ntfy.sh, topic names are the only protection: whoever knows
  `NTFY_TOPIC` reads your notifications (including SMS text!), whoever knows
  `NTFY_CMD_TOPIC` can switch your router off. Messages are **not end-to-end
  encrypted** – the server operator can read them. If you receive 2FA codes by
  SMS, consider a self-hosted ntfy server or access tokens.
* `MODEM_BUS`, `MODEM_IFACE`, `WWAN_DEV` – defaults fit the Mudi. Check with
  `ubus list "network.interface.*"` and `ls /etc/spool/sms/incoming/`.
* Thresholds for battery and temperature.

### Remote power-off

Post the word set in `OFF_WORD` (default `poweroff`) to `NTFY_CMD_TOPIC`
from the ntfy app. The router checks every 5 minutes. Commands are ignored for
the first ~7 minutes after boot, so an old message can't switch it off again.

### Sending SMS (opt-in)

Set `NTFY_SMS_TOPIC` (a third random name) in the config, subscribe to it in
the ntfy app and post a message like `420777123456 Hello from the road`.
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
* **MCU status:** `ubus call mcu status` → `charge_percent`, `charging_status`
  (`1` = charging on this unit), `temperature`, `charge_cnt`.

## License

MIT

---

## Česky

Sada skriptů pro **GL.iNet GL-E750 (Mudi)**, které z něj udělají
samoobslužný router: notifikace na mobil přes ntfy, hlídání výpadků internetu
s automatickým restartem modemu, hlídání baterie a teploty, vzdálené vypnutí,
přeposílání SMS (i s diakritikou), odesílání SMS přes ntfy (volitelné) a živá
data na displeji.

**Instalace:** potřebuješ přístup do příkazové řádky routeru (SSH, nebo webový
terminál: GL panel → Applications → Plug-ins → `luci-app-ttyd`, pak LuCI →
Services → Terminal). Pak stačí příkazy ze sekce *Install* výše a vyplnit
`/etc/mudi-tools.conf`.

**Pozor:** názvy ntfy kanálů fungují jako hesla. Kdo zná `NTFY_TOPIC`, čte
tvoje notifikace včetně textu SMS. Kdo zná `NTFY_CMD_TOPIC`, může ti vypnout
router. Zprávy na ntfy.sh nejsou šifrované end-to-end.

Nechceš některou funkci? Smaž její řádek v LuCI → System → Scheduled Tasks.
Odinstalace: `sh uninstall.sh`.
