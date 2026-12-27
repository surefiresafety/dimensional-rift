# The tablet app

`web3d/rift3d.html` inside a small Android app. Everything is in the app, so it plays with no internet.
Tablets on the same Wi-Fi (or on one tablet's hotspot) can play together: Play together, Open a room / Find a room.

- `src/.../MainActivity.java`: the full-screen window. It serves the game from inside the app and opens no web pages.
- `src/.../Relay.java`: rooms on the local network (TCP 47231, found over UDP 47230). Local addresses only, six players, short messages only. No Android code in it, so `test/Desk.java` can run it on a computer.
- `page.mjs`: makes the app's page from the browser game, with the fonts (SIL Open Font License) beside it.
- `build.sh`: builds and signs the app without Gradle. It needs Android build-tools 35, `android.jar` for API 35, Java 11 or later, Node and zip. The settings are at the top of the file. Raise `VERSION` for every release.

The signing key is **not** in this repository. Tablets only accept an update signed with the same key as the app they have.

## Playing from different houses

Not switched on yet. The game side is written: one player gets a code such as `OTTER-PICKLE-427`, up to three others type it in,
and the tablets then talk directly (WebRTC), or through the service when a direct line cannot be made. `page.mjs` turns it on
when `android/online.json` names the service. It speaks Supabase Realtime's public protocol. Without that file the app shows same-Wi-Fi rooms only.
