# Nexus protocol v2

The Windows app (`desktop/`, Rust) and the Android app (`mobile/`, Flutter) speak this protocol. Both apps check their code against the same test vectors from `tools/vectors.py`.

## Identity

Each device has a long-term X25519 key pair. Its **ID** is the first 8 bytes of SHA-256(public key), written as 16 hex characters. Its **fingerprint** is the same 8 bytes in uppercase, split into groups of 4.

## Discovery: UDP port 47800

Every 2 seconds, each device broadcasts this JSON message to `255.255.255.255` and to the broadcast address of each of its networks:

```json
{"app":"nexus","v":1,"id":"…","name":"Gaming PC","os":"Windows","public_key":"<64 hex>","tcp_port":47801,"macs":["aa:bb:cc:dd:ee:ff"]}
```

A receiver ignores the message if `id` doesn't match `public_key`. A device counts as present for 7 seconds after its last announcement. `macs` (optional) lists the device's MAC addresses; a paired device remembers them so it can send a Wake-on-LAN packet later. Phones send an empty list.

## Control channel: TCP port 47801

Each message is one line of JSON. The `t` field gives its type. Either side can send `{"t":"error","reason":"…"}` at any time.

`‖` below means joining fields, each one preceded by its length as a 4-byte big-endian number.

### Pairing (numeric comparison with a commitment)

A is the device where someone tapped **Pair**. B is the device with **Allow pairing** turned on. Pairing stays allowed for 2 minutes and accepts at most 3 requests.

| Step | Message |
|---|---|
| A → B | `pair_hello {v:2, id, name, os, public_key: PKa}` |
| B → A | `pair_hello_ack {v:2, id, name, os, public_key: PKb, commit: HMAC-SHA256(key=Nb, "nexus-commit-v2" ‖ PKb ‖ PKa)}` |
| A → B | `nonce {nonce: Na}` (32 random bytes) |
| B → A | `nonce {nonce: Nb}` (32 random bytes). A checks `commit`. |
| both | code = first 4 bytes of SHA-256("nexus-sas-v2" ‖ PKa ‖ PKb ‖ Na ‖ Nb), read as a big-endian number, mod 1 000 000, shown as 6 digits |
| A ↔ B | `decision {accept: true/false}` after each person compares the screens |

Each device saves the other only if both send `accept: true`.

B commits to Nb before it sees Na. That means a device listening in the middle can't make the two codes match, except by a 1-in-a-million chance on each try.

### Status check

| Step | Message |
|---|---|
| A → B | `ping {id: A's id, nonce}` (16 random bytes) |
| B → A | `pong {mac: HMAC-SHA256(key=X25519(B, PKa), "nexus-ping-v2" ‖ nonce ‖ B's id ‖ A's id)}` |

Only the real B can produce the right `mac`. A sends a ping to every paired device every 5 seconds. A result counts for 15 seconds.

A `pong` may also carry live stats, signed on their own so older versions can ignore them:
`stats` (compact JSON `{"cpu":…,"ram":…,"battery":…}`, each a percent or null, and on PCs `"wake"`: `ready` / `wifi` / `off` / `unknown` — whether that PC can be woken with Wake-on-LAN; PCs also send `"user"` (who is signed in), `"today"` and `"total"` (seconds of use — the mouse or keyboard touched in the last 5 minutes — today and since Nexus started counting), and every device may send `"uptime"` (seconds since it started); PCs list disk warnings in `"disk"` (short texts for drives that are almost full — under 10 % or 5 GB free — or that Windows reports as failing; left out when all is fine, checked every 10 minutes); a phone resting in the background adds `"idle":true`, and is then checked about once a minute, its answer counting as online for 150 s) and
`stats_mac: HMAC-SHA256(key=X25519(B, PKa), "nexus-stats-v2" ‖ nonce ‖ stats)`. A trusts the stats only if `stats_mac` checks out.

### Remote command (lock / sleep / restart / shut down)

| Step | Message |
|---|---|
| A → B | `command {id: A's id, nonce (16 bytes), action: "lock"\|"sleep"\|"restart"\|"shutdown", mac: HMAC-SHA256(key=X25519(A, PKb), "nexus-cmd-v2" ‖ nonce ‖ action ‖ B's id ‖ A's id)}` |
| B → A | `command_ack {ok, message, mac: HMAC-SHA256(key=X25519(B, PKa), "nexus-cmdack-v2" ‖ nonce ‖ message)}` |

B runs the action only if `mac` is valid and A is a paired device, so only a paired device can trigger it. B replies **before** acting, since restart and shut down end its process. Phones can't run these and reply with `ok:false`.

### Wake-on-LAN

To wake a device that is asleep or off, Nexus broadcasts a standard magic packet (6 bytes of `0xFF` followed by the target MAC repeated 16 times) to UDP port 9, to `255.255.255.255` and to each network's broadcast address. The target's MAC comes from the `macs` field it announced while it was on. Waking requires Wake-on-LAN to be enabled in the target's BIOS and network card.

### File transfer

A separate TCP connection carries file browsing and transfer. It opens with a three-message mutual handshake so each side proves it is the paired device (A is the side that connected):

| Step | Message |
|---|---|
| A → B | `fs_hello {id: A's id, nonce: Na}` (16 bytes) |
| B → A | `fs_ready {nonce: Nb, mac: HMAC-SHA256(key=X25519(B, PKa), "nexus-fs-v2" ‖ Na ‖ Nb ‖ B's id ‖ A's id)}` |
| A → B | `fs_auth {mac: HMAC-SHA256(key=X25519(A, PKb), "nexus-fs-v2" ‖ Nb ‖ Na ‖ A's id ‖ B's id)}` |

B refuses the connection unless A is a paired device and `mac` checks out. After the handshake the connection is trusted and **encrypted**: every further line in either direction is `{"x":"<base64 of ciphertext ‖ 16-byte tag>"}`, sealed with ChaCha20-Poly1305. A → B uses the key `HMAC-SHA256(ss, "nexus-link-c2s-v1" ‖ Na ‖ Nb)`, B → A uses `HMAC-SHA256(ss, "nexus-link-s2c-v1" ‖ Na ‖ Nb)` (same length-prefixed HMAC as above, ss = X25519 shared secret), and the 12-byte nonce is four zero bytes followed by a per-direction message counter (64-bit little-endian, starting at 0). A line that fails to decrypt ends the connection. Inside, requests are JSON lines (no `t` field):

- `{op:"list", path}` → `{entries:[{name, dir, size}]}` — `path` is relative to the device's shared root (its home folder on a PC); `..` is refused.
- `{op:"get", path}` → `{size}`, then repeated `{data:"<hex>"}` frames (up to 256 KiB each) ending with `{eof:true}`.
- `{op:"put", name}` → `{ok:true}`; A then sends `{data:"<hex>"}` frames ending with `{end:true}`; B replies `{saved}`. Uploads land in a "Nexus Inbox" folder under the shared root. With `to:"photos"`, a PC saves it in Pictures\Nexus\<sender name> instead, under a new name if one is taken.
- `{op:"find", q}` → `{found:[{path, name, size, dir}], partial}` — every file and folder under the shared root whose name contains `q` (any case). Stops after 200 matches, 300 000 entries or 8 seconds (`partial:true`). Hidden folders, AppData and node_modules are skipped. A phone shares its whole storage once Android's "All files access" is on for Nexus, otherwise only its Nexus folder.
- `{op:"photos", limit?}` (phones) → `{items:[{path, name, size, t}]}` — the phone's pictures (DCIM, Pictures, Download), newest first; `t` is seconds since 1970 and `path` can be passed to `get`. Needs "All files access", otherwise `{error}`.
- `{op:"thumb", path, size?}` (phones) → `{data:"<hex JPEG>"}`, a preview about `size` (default 240) pixels on its short side, or `{error}`.
- `{op:"bye"}` closes the connection.

Any request may be answered with `{error:"…"}`. File transfers are authenticated so only paired devices can reach them, and everything after the handshake is encrypted as described above. The maximum JSON line is raised to 8 MiB so a data frame (or a sharp screen frame) fits.

All binary values on the wire are lowercase hex.

### Screen viewing and remote control

A separate TCP connection authenticated and encrypted exactly like file transfer, using `screen_hello` / `screen_ready` / `screen_auth` and the label `"nexus-screen-v2"` (the link keys use the same `nexus-link-…` labels). After the handshake the viewer's first (encrypted) JSON line chooses the purpose:

- `{op:"start", fps, maxw, quality?, monitor?}` — the host streams `{op:"frame", w, h, seq, data:"<base64 JPEG>", mon, mons}` of monitor number `monitor` (0 = the main monitor, then the others from left to right; a missing monitor falls back to 0) until the viewer closes the connection. `mon` is the monitor shown and `mons` how many the host has. `fps` may be up to 60. A viewer that sends `codec:"h264"` gets real video instead: each frame then carries `codec:"h264"` and `data` is a piece of H.264 Annex-B video (the first is a full picture, later ones only what changed); a host that can't make video, or an older one, keeps sending JPEG frames, so viewers must handle both. Frames are only sent when the picture changed (and at least once a second, so the viewer knows the link is alive); the host lowers the JPEG quality by itself when the network can't keep up, and raises it back to `quality` when it can. Control events may carry `m`, the monitor their `x`/`y` fractions refer to (default 0).
- `{op:"control"}` — the host answers `{op:"ready"}` (or `{error}` if "Allow remote control" is off) and then carries out input events from the viewer: `move {x,y}`, `button {b, down, x?, y?}`, `click {b, x, y, n?}`, `scroll {dy?, dx?}`, `text {s}`, `key {k, mods?}`. Positions are fractions 0–1 of the shared screen; `b` is `left`/`right`/`middle`; `mods` may contain `ctrl`, `alt`, `shift`, `win`. The viewer sends `{op:"ping"}` every few seconds while idle and `{op:"bye"}` when done.

- `{op:"monitor"}` — "apps and monitoring". The viewer sends `{op:"snapshot"}` (every ~2 s) and gets `{op:"snapshot", cpu?, ram_used?, ram_total?, uptime?, battery?, cores?, disks:[{name,total,free}], apps:[{name,cpu,mem,count,protected}], can_end, note?}`; `{op:"end", name}` ends every process of that program (only while "Allow remote control" is on; core Windows programs are refused) and is answered `{op:"ended", name, count}` or `{error}`. A phone answers with its battery only, because Android does not let apps see other running apps.
- `{op:"auto"}` — automations (rules a PC runs by itself). Requests: `{op:"list"}` → `{op:"rules", rules:[…], devices:[{id,name,os}], can_edit}`; `{op:"save", rules:[…]}` replaces the whole list (checked by the PC; answered with the new `rules` listing or `{error}`); `{op:"run", id}` runs one now → `{op:"ran", id}`. Saving and running need "Allow remote control". A rule is `{id, name, enabled, when, action, target}` where `when` is `{type:"time", hour, minute, days:[0=Mon…6=Sun]}` (empty days = every day), `{type:"idle", minutes}` or `{type:"startup"}`; `action` is `{type:"lock"|"sleep"|"restart"|"shutdown"|"wake"}`, `{type:"open", what}` or `{type:"end_app", name}`; `target` is a paired computer's id for power actions and wake, or null for the PC itself. Phones answer `{error}`.
- `{op:"clip", text}` — shared clipboard: puts `text` (at most 1,000,000 bytes) on the receiving device's clipboard. Answered `{op:"ok"}`, or `{error}` when shared clipboard is turned off there. Each device sends new copied text to its paired devices that are online; text that just arrived is not sent back. Android only lets the app in front read the clipboard, so a phone sends when Nexus is opened or when asked.
- `{op:"clipfiles", items:[{path, size, dir}]}` — copied files, between any two devices (a PC sends what was copied in File Explorer; a phone sends photos and files shared to Nexus, picked in Nexus, or on its clipboard). `path` uses "/" between folders and must stay inside the copy (no "..", no drive letters). The receiver answers `{op:"ready"}` (or `{error}`), then for each item that is not a folder, in order, the sender sends `{data: base64}` chunks followed by `{next:true}`, and finally `{done:true}`. The receiver saves everything in a fresh folder inside its data folder, puts the top-level items on its clipboard as files (CF_HDROP), and answers `{op:"ok"}`. A phone answers `{op:"ok"}` as soon as everything has arrived, then saves loose pictures and videos to Pictures/Nexus and Movies/Nexus, everything else to Download/Nexus (keeping folders), and puts the saved files on its clipboard. At most 4 GB and 10,000 items.
- `{op:"ring", on}` — Find my phone: a phone plays its alarm sound at full volume (even on silent) and vibrates until `on:false` arrives, Stop is tapped, Nexus is opened, or two minutes pass. Answered `{op:"ok"}`.
- `{op:"labels", labels:[{id, nick, icon, group, t}]}` — nicknames, icons and groups, shared by all paired devices. Each entry is one device (the sender itself included); `t` is when it last changed (seconds since 1970). The receiver keeps, per device it knows, whichever entry is newest, and answers `{op:"ok"}`. Sent whenever labels change and whenever a paired device comes online. One extra entry `{id:"main", main:"<device id or empty>", t}` says which PC is the main PC (shown first, with a star); it is merged the same way, newest `t` wins.
- `{op:"update"}` — update Nexus. A PC downloads the newest release and restarts into it, answering `{op:"ok", build}` (or `{error}` when it is already the newest); a phone answers `{op:"ok"}` and shows a notification, because Android asks before installing.
- `{op:"wu", action}` — Windows Update on a PC. `action` is `"status"`, `"check"` (look for updates in the background) or `"install"` (start the system task made by "Set up" on that PC). Answered `{op:"wu", status:{busy, waiting, titles, restart, checked, ready, no_surprise, note}}` or `{error}`. Stats now also carry `"build"`, the Nexus build each device runs.
- `{op:"download", url}` — a PC downloads an http(s) link into its Downloads folder and answers `{op:"ok", job:{id, name, url, done, total, state, error, by}}`. `{op:"downloads"}` → `{op:"downloads", jobs:[…newest first], folder}`; `{op:"dlcancel", id}` stops one. `state` is downloading, done, failed or cancelled. Phones answer `{error}`.
- `{op:"sleepwhy"}` — a PC says what keeps it awake: `{op:"sleepwhy", report:{after_ac, after_dc, idle, reasons:[{who, why, keeps}], full, summary}}`. `after_ac`/`after_dc` are Windows' "sleep after" seconds plugged in / on battery (0 = never), `idle` seconds since the mouse or keyboard was used, `keeps` is `pc` (stops sleep) or `screen` (keeps the screen on), and `full` says whether the list of programs could be read (needs the one-time Set up). Phones answer `{error}`.
- `{op:"sleepignore", kind, who, on}` — tells Windows on that PC to ignore (`on: true`) or stop ignoring (`on: false`) one thing that keeps it awake (`kind` is `PROCESS`, `SERVICE` or `DRIVER`, `who` its name as reported); answers with a fresh `{op:"sleepwhy", report}` whose `ignored` lists what is ignored and `can_ignore` whether this works there (needs the Set up from build 52). Reasons also carry `kind`.
- `{op:"audio"}` — sound sharing: the host records what its speakers play and answers `{op:"audio", rate, channels:2}` (or `{error}`), then sends `{pcm:"<base64 16-bit little-endian stereo samples>"}` chunks, and `{op:"quiet"}` every half second while nothing plays, until the viewer closes the connection. A phone can share its sound too (Android 10+), but only while its screen is shared and the user has allowed audio recording; otherwise it answers `{error}`.
- `{op:"volume", level?, mute?}` — reads (no fields) or changes a PC's own Windows volume (`level` 0–100, `mute` true/false) and answers `{op:"volume", level, mute}` with the result. Phones answer `{error}`.

Like file transfer, these connections are authenticated but not yet encrypted on the wire.
