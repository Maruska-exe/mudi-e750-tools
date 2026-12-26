# mudi-e750-tools

Shell tools for the **GL.iNet GL-E750 (Mudi)** portable 4G router, in two parts:

1. **[Fix for random internet outages](#part-1-mudi-randomly-loses-internet)** –
   probably why you are here.
2. **[Everything else](#part-2-everything-else)** – push notifications, battery
   and temperature guards, remote commands (status, cell location, modem
   restart, power-off, wipe) via ntfy **or SMS**, SMS forwarding and live data
   on the OLED.

Everything runs on the stock GL.iNet firmware: plain BusyBox `sh`, cron and
[ntfy](https://ntfy.sh) for notifications. No extra packages, no cloud account.

> Tested on **GL-E750V2**, firmware **4.3.31** (OpenWrt 22.03.4), Quectel
> EM060K modem, Czech carrier O2. Other versions may need small changes. Use at
> your own risk.

🇨🇿 [Česky níže – včetně návodu krok za krokem](#česky)

# Part 1: Mudi randomly loses internet

### What happens

After a short signal drop the modem gets a new IP from the operator, but the
router keeps using the old one. It shows "connected", yet nothing gets through,
until the modem is restarted or the lease expires (up to 2 hours).

GL has its own check for this (`check_ip` in `/lib/functions/modem.sh`, runs
every 30 s), but it **never fires** when the operator also assigns IPv6: the
`grep -v '0.0.0.0'` filter, meant to skip "no address", drops the whole line
because the IPv6 address in dotted-byte form contains zeros. Reported to GL.

### The fix

Install these tools ([Install](#install) below). `mudi-watchdog.sh` is part of them and
needs no setup:

* every 2 minutes it pings through the modem,
* on failure it writes the state of every layer to `/root/netlog.txt`,
* after ~4 minutes it restarts the modem (`AT+CFUN=1,1`) and, once the internet
  is back, sends you an ntfy notification *"internet outage at 17:38, modem
  restarted"*.

A faster fix is in testing (branch `test`): it compares the modem's and the
router's address every minute and renews the address in ~2 seconds, without a
modem restart.

### What does NOT help

* **Turning off the SIM PIN** – GL's check doesn't depend on it.
* **Turning off IPv6 in the GL admin panel** – that only affects the LAN side;
  the modem still dials IPv4v6, so the operator assigns IPv6 to it anyway.
* **`ifup modem_1_1_2_4`** – the interface disappears and only a modem restart
  brings it back.

### Details for the curious

* **The GL firmware doesn't really watch the connection.** Its
  `modem_net_monitor` (`/lib/functions/modem.sh`) exits immediately if a SIM PIN
  is configured, and even when it runs it only reacts when the interface has
  *no IP*. Its `check_ip` (every 30 s) should catch a stale IP, but it never
  fires when the operator assigns IPv6: `grep -v '0.0.0.0'` drops the whole
  `+CGPADDR` line because the dotted IPv6 part contains zeros
  (`…134.90.0.0.0.0.38…`). So the common Mudi failure – IP present, display
  says online, but no data flows – is never detected. Only toggling standby
  helped. The watchdog here tests real traffic and restarts the modem instead.
* **`AT+CFUN=1,1`** is a software equivalent of toggling standby: the modem
  reboots, re-enumerates and GL redials (including entering the stored PIN).
* **`AT+QSCLK` is not persistent** – it's back to `1,1` after every reboot or
  standby toggle; hence the hotplug script.

## Install

Quick version for people who already have a shell on the router:

```sh
cd /tmp && rm -rf mudi-e750-tools-main
curl -fsSL https://github.com/Maruska-exe/mudi-e750-tools/archive/refs/heads/main.tar.gz | gzip -dc | tar -xf -
sh mudi-e750-tools-main/install.sh
```

The installer generates **random, secret ntfy topic names** for you and prints
them at the end. Install the **ntfy** app on your phone and subscribe (+) to
the printed `NTFY_TOPIC` (notifications) and `NTFY_CMD_TOPIC` (commands).
That's it - no file editing needed.

### Step by step (first time, no Linux knowledge needed)

> 🛟 **Don't panic.** Afraid of the terminal? A point-and-click version, an app you install and set up right in the router's web interface, is in development. Until then, the steps below hold your hand.

1. **Get a terminal on the router.** In the GL admin panel (usually
   `http://192.168.8.1`) go to *Applications → Plug-ins*, search for
   `luci-app-ttyd` and install it. Then open LuCI (*System → Advanced
   Settings*) and go to *Services → Terminal*. Log in as `root` with your
   admin password.

   **Then secure the terminal (important, don't skip).** In LuCI open
   *Services → Terminal → Config* and set:
   - **Check origin:** ticked. Without it, a foreign web page you happen to
     have open could try to connect to the router's terminal.
   - **Max clients:** `1` – only one person can have the terminal open.
   - **Interface:** `lan` – the terminal is reachable only from your own
     network, never from the internet.
   - **Command:** `/bin/login` – the terminal always asks for the password.

   Save with **Save & Apply**. *Interface* and *Command* are usually set like
   this already, but checking costs nothing.
2. **Install the ntfy app** on your phone (Google Play, F-Droid or App Store).
   Nothing to set up yet.
3. **Paste the three install lines** from the box above into the terminal and
   press Enter. Wait for `Done.`
4. **Subscribe to your topics.** Don't make anything up and don't register
   anywhere. **The installer created the topic names by itself** – random and
   secret – and printed them at the end, for example:
   ```
   NTFY_TOPIC=mudi-3f9a…         ← the router writes to you here (notifications)
   NTFY_CMD_TOPIC=mudi-cmd-81c2… ← you write to the router here (commands)
   ```
   The name is everything after `=`. You don't create the topic on ntfy.sh – it
   exists as soon as you subscribe to it. In the ntfy app tap **+**, type the
   first name, keep the server `ntfy.sh`, subscribe. Same with the second one.
   Treat both names like passwords and never show them to anyone. Forgot them?
   See *Your ntfy topics* below.
5. **Try it.** Open the command topic in the ntfy app, type `info` into the
   message box at the bottom and send it. Within a minute a status report like
   the one in the picture arrives in the first topic. Tap **[Info]** under it to
   refresh.
6. **Optional extras** – each is described below: Czech messages and
   commands, commands by SMS, sending SMS from the router, the address for
   `where`, remote wipe.
7. **Later:** to update, paste the same three lines again (your settings are
   kept). To remove everything: `sh /tmp/mudi-e750-tools-main/uninstall.sh`
   after downloading, or delete single features in LuCI → System → Scheduled
   Tasks.

**Upgrading** from an older version: run the same commands again. Your config
is kept, new settings are appended with their defaults, the old
`mudi-remote-off.sh` is replaced by `mudi-cmd.sh` (your `OFF_WORD` becomes
`CMD_OFF`).

Forgot the topics? Show them again with:

```sh
grep '^NTFY_' /etc/mudi-tools.conf
```

### Your ntfy topics

Everything is done in the **router's terminal** (step 1 above). Pick the
situation that applies to you and do only that one.

**A) I forgot my topic names.** Paste this line and press Enter:
```sh
grep '^NTFY_' /etc/mudi-tools.conf
```
It prints your topics, e.g. `NTFY_TOPIC=mudi-3f9a…`. The name is everything
after `=`.

**B) Someone may have seen my topic name** (a screenshot, a shared screen…).
Create new topics. Copy the **whole block at once** and paste it:
```sh
R() { head -c 12 /dev/urandom | hexdump -v -e '12/1 "%02x"'; }
sed -i "s|^NTFY_TOPIC=.*|NTFY_TOPIC=mudi-$(R)|; s|^NTFY_CMD_TOPIC=.*|NTFY_CMD_TOPIC=mudi-cmd-$(R)|" /etc/mudi-tools.conf
grep '^NTFY_' /etc/mudi-tools.conf
```
The **new** names are printed at the end. Then in the ntfy app:
1. **Unsubscribe from the old topics**: long-press them → *Unsubscribe*.
2. **Add the new ones** with **+**, like during installation.
3. Send `info` to the new command topic and check that the answer arrives.

Buttons under **old** notifications won't work any more. That's fine – that's
exactly why you changed the topics.

**C) I want my own name.** In this line replace `WRITE-NAME-HERE` with your
name first, and only then paste it:
```sh
sed -i 's|^NTFY_TOPIC=.*|NTFY_TOPIC=WRITE-NAME-HERE|' /etc/mudi-tools.conf
```
Rules for the name: only letters without accents, digits, `-` and `_`, no
spaces. **The longer and more random, the safer** – whoever guesses the name
can read your notifications. For the command topic do the same, just write
`NTFY_CMD_TOPIC` instead of `NTFY_TOPIC`.

# Part 2: Everything else

<p align="center"><img src="docs/info-notification.png" width="560" alt="info notification with [Power off] and [Info] buttons"><br>
<sub>Reply to the <code>info</code> command (Czech messages, <code>MSG_LANG=cs</code>)</sub></p>

## Features

| Script | Runs | What it does |
|---|---|---|
| `mudi-watchdog.sh` | every 2 min | Pings through the modem. On failure logs the state of every layer to `/root/netlog.txt`; after ~4 min restarts the modem (`AT+CFUN=1,1`) and notifies you once the internet is back |
| `99-mudi-qsclk` (hotplug) | on modem up | Disables modem sleep (`AT+QSCLK=0,0`), which the modem forgets on every restart |
| `mudi-battery.sh` | every 2 min | While discharging: warning at 20 %, urgent at 15 % and 11 % ("plug me in now"), notifies and powers off at 10 %. Notifications carry **[Power off] [Info]** buttons |
| `mudi-temp.sh` | every 2 min | Hot: warning at 45 °C, urgent at 51 °C. Cold: warning at 3 °C, urgent at 0 °C (extra loud if it is charging in frost). Hysteresis, no spam |
| `mudi-cmd.sh` | every minute | Remote commands from anywhere (works behind CGNAT): status report, serving cell, modem restart, power-off, factory reset. Via a private ntfy topic, optionally also by **SMS with a password** - works even when mobile data is down |
| `mudi-sms2ntfy.sh` | every minute | Forwards every SMS (incl. diacritics / UCS2) to ntfy, then marks it read so the envelope icon disappears |
| `mudi-ntfy2sms.sh` | every minute | **Opt-in.** Send an SMS from the router's SIM by posting `NUMBER TEXT` to a private ntfy topic. You get the real result: sent ✅ or failed ❌ with the reason (UTF-8/diacritics, daily limit that survives a reboot, optional whitelist, stale commands ignored) |
| `mudi-celldb.sh` | by hand, once | **Opt-in.** Downloads an offline database of your operator's cells, so `where` can show an approximate address |
| `mudi-display.sh` | every minute | Battery %, temperature and charge cycles on the OLED (last screen, short-press the button) |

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
full to `NTFY_TOPIC`. If a reply SMS cannot be sent (no credit, no network),
you get a notification with the reason. The daily counter is stored on flash,
so it survives a reboot. Command SMS are not forwarded, so the password never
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
Within a minute the router hands it to smstools and then reports the **real
result** to `NTFY_TOPIC`: `sent (3/20 today)`, `FAILED: <reason>` (e.g. no
credit), or `still queued after 3 min`. The `info` report shows today's
counts (`SMS today: 3/20 sent, 1/10 replies`).

Safeguards: full international numbers only (premium short codes can't pass),
at most `SMS_MAX` per day (default 20, counted on flash so a reboot doesn't
reset it; a damaged counter blocks sending until midnight), commands older than
10 minutes are dropped, each command is processed once, nothing is sent in
the first 2 minutes after boot (the clock may still be wrong). For extra safety create
`/etc/mudi-ntfy2sms.allow` with one allowed number per line.
⚠️ Anyone who knows `NTFY_SMS_TOPIC` can send SMS from your SIM.

## Findings (things we learned the hard way)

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

Skripty pro **GL.iNet GL-E750 (Mudi)** ve dvou částech:

1. **Oprava náhodných výpadků internetu** – nejspíš důvod, proč jsi tady.
2. **Všechno ostatní** – notifikace na mobil přes ntfy, hlídání baterie
   (20/15/11/10 %) a teploty (horko i mráz), vzdálené příkazy (stav, buňka,
   restart modemu, vypnutí, smazání) přes ntfy **i přes SMS s heslem**,
   přeposílání SMS (i s diakritikou), odesílání SMS přes ntfy (volitelné)
   a živá data na displeji.

### Část 1: Mudi náhodně ztrácí internet

**Co se děje:** po krátké ztrátě signálu dostane modem od operátora novou IP
adresu, ale router dál používá starou. Ukazuje „připojeno“, ale nic neprojde,
a tak to zůstane až do restartu modemu nebo vypršení adresy (až 2 hodiny).
GL má na tohle vlastní kontrolu (`check_ip` v `/lib/functions/modem.sh`, běží
každých 30 s), ta ale **nikdy nezasáhne**, když operátor přidělí i IPv6
adresu: filtr `grep -v '0.0.0.0'`, který má vyřadit „žádná adresa“, zahodí
celý řádek, protože IPv6 adresa zapsaná po bajtech nuly obsahuje. Nahlášeno GL.

**Oprava:** nainstaluj tyhle skripty podle návodu níže. Je mezi nimi
`mudi-watchdog.sh` a nic se na něm nenastavuje:

* každé 2 minuty zkusí ping přes modem,
* když selže, zapíše stav všech vrstev do `/root/netlog.txt`,
* po zhruba 4 minutách restartuje modem (`AT+CFUN=1,1`) a jakmile internet
  zase jede, pošle ti do ntfy *„výpadek internetu v 17:38, modem restartován“*.

Rychlejší oprava je v testu (větev `test`): každou minutu porovná adresu
modemu a routeru a obnoví adresu za ~2 vteřiny, bez restartu modemu.

**Co NEpomůže:**

* **vypnout PIN na SIM** – kontrola GL na něm nezávisí,
* **vypnout IPv6 v administraci GL** – to platí jen pro zařízení na Wi-Fi,
  modem se dál připojuje jako IPv4v6 a operátor mu IPv6 přidělí stejně,
* **`ifup modem_1_1_2_4`** – rozhraní zmizí a vrátí ho jen restart modemu.

#### Návod krok za krokem (i bez znalosti Linuxu)

> 🛟 **Nepanikařte.** Bojíte se terminálu? Klikací verze, tedy aplikace, kterou si nainstalujete a nastavíte přímo ve webovém rozhraní routeru, je ve vývoji. Do té doby vás provede tenhle návod.

1. **Terminál v routeru.** V administraci GL (obvykle `http://192.168.8.1`)
   otevři *Applications → Plug-ins*, vyhledej `luci-app-ttyd` a nainstaluj ho.
   Pak otevři LuCI (*System → Advanced Settings*) a jdi do *Services →
   Terminal*. Přihlas se jako `root` heslem do administrace.

   **Pak zabezpeč terminál (důležité, nepřeskakuj).** V LuCI otevři
   *Services → Terminal → Config* a nastav:
   - **Check origin:** zaškrtnout. Bez toho by se k terminálu mohla zkusit
     připojit cizí webová stránka, kterou máš zrovna otevřenou.
   - **Max clients:** `1` – terminál smí mít otevřený jen jeden člověk.
   - **Interface:** `lan` – terminál je dostupný jen z tvé sítě, nikdy
     z internetu.
   - **Command:** `/bin/login` – terminál vždy chce heslo.

   Ulož tlačítkem **Save & Apply**. *Interface* a *Command* bývají nastavené
   správně už ve výchozím stavu, ale kontrola nic nestojí.
2. **Aplikace ntfy** do mobilu (Google Play, F-Droid nebo App Store). Zatím
   nic nenastavuj.
3. **Vlož do terminálu tyhle tři řádky** a zmáčkni Enter. Počkej na `Done.`

   ```sh
   cd /tmp && rm -rf mudi-e750-tools-main
   curl -fsSL https://github.com/Maruska-exe/mudi-e750-tools/archive/refs/heads/main.tar.gz | gzip -dc | tar -xf -
   sh mudi-e750-tools-main/install.sh
   ```

4. **Přihlas se k odběru kanálů.** Nic nevymýšlej a nikde se neregistruj.
   **Instalátor si názvy kanálů vytvořil sám** – náhodné a tajné – a na konci
   instalace je vypsal, třeba:
   ```
   NTFY_TOPIC=mudi-3f9a…         ← sem ti Mudi píše (notifikace)
   NTFY_CMD_TOPIC=mudi-cmd-81c2… ← sem píšeš ty jemu (příkazy)
   ```
   Název je všechno za `=`. Kanál na ntfy.sh nemusíš zakládat – vznikne tím, že
   se k němu přihlásíš. V aplikaci ntfy ťukni na **+**, napiš první název,
   server nech `ntfy.sh` a potvrď. Totéž s druhým. Oba názvy ber jako hesla
   a nikomu je neukazuj. Když je zapomeneš, viz *Tvoje ntfy kanály* níže.
5. **Vyzkoušej to.** Otevři v ntfy příkazový kanál (`mudi-cmd-…`), dole do
   pole napiš `info` a odešli. Do minuty ti do prvního kanálu přijde přehled
   jako na obrázku nahoře. Tlačítkem **[Info]** pod ním si ho obnovíš.
6. **Čeština:**

   ```sh
   sed -i 's|^MSG_LANG=.*|MSG_LANG=cs|' /etc/mudi-tools.conf
   sed -i 's|^CMD_OFF=.*|CMD_OFF=vypni|; s|^CMD_WHERE=.*|CMD_WHERE=kde|; s|^CMD_FIX=.*|CMD_FIX=oprav|' /etc/mudi-tools.conf
   ```

7. **Volitelné doplňky** (podrobně v anglických sekcích výše): příkazy přes
   SMS, odesílání SMS z routeru, adresa pro `kde`, smazání na dálku.
8. **Aktualizace:** znovu vlož ty tři řádky z bodu 3, nastavení zůstanou.
   **Odinstalace:** `sh /tmp/mudi-e750-tools-main/uninstall.sh` (po stažení),
   nebo smaž jednotlivé funkce v LuCI → System → Scheduled Tasks.

#### Tvoje ntfy kanály

Všechno se dělá v **terminálu routeru** (krok 1 návodu). Vyber si situaci,
která se tě týká, a udělej jen ji.

**A) Zapomněla/zapomněl jsem názvy kanálů.** Vlož tenhle řádek a zmáčkni Enter:
```sh
grep '^NTFY_' /etc/mudi-tools.conf
```
Vypíše tvoje kanály, třeba `NTFY_TOPIC=mudi-3f9a…`. Název je všechno za `=`.

**B) Někdo mohl vidět název mého kanálu** (screenshot, sdílená obrazovka…).
Vytvoř nové kanály. Zkopíruj **celý blok najednou** a vlož ho:
```sh
R() { head -c 12 /dev/urandom | hexdump -v -e '12/1 "%02x"'; }
sed -i "s|^NTFY_TOPIC=.*|NTFY_TOPIC=mudi-$(R)|; s|^NTFY_CMD_TOPIC=.*|NTFY_CMD_TOPIC=mudi-cmd-$(R)|" /etc/mudi-tools.conf
grep '^NTFY_' /etc/mudi-tools.conf
```
Na konci se vypíšou **nové** názvy. Pak v aplikaci ntfy:
1. **Odhlas staré kanály** – podrž na nich prst → *Unsubscribe*.
2. **Přidej nové** přes **+**, jako při instalaci.
3. Do nového příkazového kanálu pošli `info` a ověř, že odpověď přijde.

Tlačítka pod **starými** notifikacemi už fungovat nebudou. To je v pořádku –
právě proto jsi kanály měnil(a).

**C) Chci vlastní název.** V tomhle řádku přepiš `SEM-NAPIS-NAZEV` na svůj
název a teprve pak ho vlož:
```sh
sed -i 's|^NTFY_TOPIC=.*|NTFY_TOPIC=SEM-NAPIS-NAZEV|' /etc/mudi-tools.conf
```
Pravidla pro název: jen písmena bez diakritiky, čísla, `-` a `_`, bez mezer.
**Čím delší a náhodnější, tím bezpečnější** – kdo název uhodne, čte tvoje
notifikace. Pro příkazový kanál totéž, jen místo `NTFY_TOPIC` napiš
`NTFY_CMD_TOPIC`.

### Část 2: Co dalšího to umí

**Příkazy** (do kanálu `NTFY_CMD_TOPIC`, nebo tlačítkem pod notifikací):
`info` (kompletní stav), `kde` (přibližná poloha podle buňky – adresa
a odkaz na mapu, když si jednou stáhneš offline databázi buněk příkazem
`mudi-celldb.sh` a volitelně zapneš `GEOCODE_URL`), `oprav` (restart
modemu), `vypni`, `wipe KÓD` (tovární reset, jen když nastavíš `WIPE_CODE`).
**Přes SMS** to funguje i bez dat: nastav `SMS_CMD_PASS` a `SMS_CMD_ALLOW`
a pošli na SIM routeru třeba `TvojeHeslo info`. Odpověď přijde SMSkou i do
ntfy, heslo se do ntfy nikdy nepřepošle. Když odpověď neodejde (třeba došel
kredit), dozvíš se to v ntfy.

**Odesílání SMS přes ntfy** (`číslo text` do třetího kanálu): router ti
nahlásí skutečný výsledek – *odeslána (3/20 dnes)*, *nepodařilo se: důvod*,
nebo *i po 3 min ve frontě*. Denní limity (20 odeslaných, 10 odpovědí) se
počítají na flash, takže je restart nevynuluje.

**Pozor:** názvy ntfy kanálů fungují jako hesla. Kdo zná `NTFY_TOPIC`, čte
tvoje notifikace včetně textu SMS. Kdo zná `NTFY_CMD_TOPIC`, může ti router
vypnout nebo restartovat modem. Zprávy na ntfy.sh nejsou šifrované end-to-end.
