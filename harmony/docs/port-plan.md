# OpenCode Mobile: HarmonyOS port plan

Draft, 28 Dec 2026. An experiment, not meant for publishing yet. Based on this repo at `6a943ab`,
the DevEco Studio install on this Mac and Huawei's documentation.
[What was checked](#what-was-checked) says how far to trust each part.

## Summary

A native ArkTS and ArkUI app can cover the core product: pair with a server, list sessions, follow a
streaming transcript, send prompts and answer requests. It will not be a full copy of the iOS app.
Two platform limits matter:

- **Notifications:** the extension that could decrypt them runs only for text-to-speech pushes,
  allowed for order, payment and medical apps ([message][tts], [permission][perm]). So no decrypted
  previews and no Allow/Deny on a notification.
- **Dictation:** on-device speech recognition is Mandarin only ([Huawei][asr]), so there is no
  English dictation on device.

## Defaults for the experiment

- **Voice calls:** left out. It is about 35,000 lines on each existing app and needs a WebRTC port
  with no official library.
- **Notification content:** keep end-to-end encryption, show a fixed "New activity" alert and
  decrypt when the app opens.

## Scope

For scale, the Android app is about 236,000 lines of Kotlin plus 125,000 of tests. Leaving out voice
and developer tools leaves about 197,000.

| Area | HarmonyOS approach | v1 |
| --- | --- | --- |
| Server REST and live events | Network Kit `requestInStream`, own SSE parser, resync over REST | Yes |
| Pairing | Scan Kit, `opencode://` links, typed address | Yes |
| Plain HTTP to LAN and VPN hosts | The app enforces the same host list iOS does | Yes |
| Secrets | Asset Store Kit | Yes |
| Transcript list | `List` with `LazyForEach`, own scroll following ([result](#spike-1-result-streaming-transcript)) | Yes |
| Markdown, code highlighting | Port Android's own parser and highlighter; render as styled text | Yes, spike first |
| Math | KaTeX in ArkWeb, or a native library if one proves out | Yes, spike first |
| Mermaid | The bundled Pele script in ArkWeb, as Android does | Yes |
| Selection across a whole reply | Probably per block plus "Copy reply" | Reduced |
| Composer: steer, queue, stop, drafts, mentions, commands | Plain port | Yes |
| Permissions, questions, forms | Plain port | Yes |
| Camera, photos, files, location | System pickers and Camera Kit | Yes |
| Drawer, search, Catch Up, multiple servers | Plain port; simpler motion | Yes |
| Media viewer, drawing, video, documents | Image, AVPlayer, Canvas, Preview Kit | Yes |
| In-app browser (experimental) | ArkWeb | Later |
| Themes | Convert the desktop themes Android already generates | Yes |
| Languages | Convert Android's strings | Yes |
| Push | Push Kit alert, encrypted box carried to the app, decrypted on tap | Yes, reduced |
| Share from other apps | Share Kit | Yes |
| Tablets and foldables | Adaptive two-pane layout | Yes |
| Home screen widgets | Form Kit | Later |
| Live status on lock screen | Live View Kit; eligibility for agent runs unknown | Later |
| Dictation | Core Speech, Mandarin only | Later |
| Siri equivalent | Intents Kit, enterprise developers only | No |
| Voice calls | See the defaults above | No |
| Liquid Glass | The system's immersive material ([how](#glass)) | Yes |
| Metal shaders, iOS motion | Standard springs and transitions | No |
| Tuning panel, diagnostics | Developer tools, not ported | No |

Do not copy `ios/OpenCode/Fonts/BerkeleyMonoVariable.ttf` (commercial) or SF Symbols (Apple only).

## Architecture

- **Folder:** `harmony/` beside `ios/` and `android/`, with its own `AGENTS.md`.
- **References:** behaviour, copy, layout and look follow iOS, with sizes from its Tunables and its
  `opencode` theme. Module layout and tests follow Android.
- **Pinned source:** port from `6a943ab`. Android's parity tables lag iOS (319 files under
  `ios/OpenCode` changed since its 12 Dec sync), so it is a guide, not the spec.
- **UI:** ArkUI state management V2 and `Navigation`.
- **Modules:** `entry` (app and extension abilities), then libraries `core`, `server`, `media`,
  `system`, `transcript`, `composer`, `settings`, `session`, `drawer`. Same one-way graph as Android.
- **State:** a small TCA-style store where reducers change `@ObservedV2` state in place and return
  cancellable effects. It stays close to the Swift, fits how ArkUI observes change and lets the iOS
  tests carry over. A test store needs a deep-compare helper, because ArkTS has no built-in
  structural equality. Prove this in a spike.
- **Server models:** hand-written or generated from the server's `/openapi.json`; ArkTS has no
  `Codable` or kotlinx.serialization.
- **Off the UI thread:** TaskPool for Markdown parsing and large JSON.
- **SDK:** DevEco Studio 26.0.0. Target and minimum are both 26.0.0, for the glass material.

## Changes outside the app

Only push needs these.

**Relay** (`relay/`), your own deployment:

- Add a `harmony` environment in `src/seal.ts` (lines 5, 26, 28).
- `src/index.ts:99` lowercases every token that is not FCM, which would corrupt a Huawei token.
- `src/index.ts:156` sends everything that is not FCM to APNs.
- New `src/harmony.ts`: `POST https://push-api.cloud.huawei.com/v3/{projectId}/messages:send`,
  authorised by a PS256 service-account JWT. Huawei advises against fixing the token length.

**OpenCode server:** it accepts only `android` and `ios` as push platforms. Register as `android`,
which builds the same message, so the server needs no change. Check that it accepts callback URLs
from your relay.

**Wire format:** unchanged (P-256 ECDH, HKDF-SHA256, AES-256-GCM, all in Crypto Architecture Kit).

## What you need to set up

- [ ] Huawei developer account with identity verification.
- [x] DevEco Studio 26.0.0 and a HarmonyOS phone. No emulator image is set up on this Mac.
- [ ] A working package registry: `ohpm.openharmony.cn` timed out from this Mac.
- [ ] AppGallery Connect project, signing certificate and profile, Push Kit enabled.

For push, send test messages. Ordinary ones count as marketing until Huawei approves your app's
categories, and are capped at 2 or 5 per device per day ([permission][perm]).

## Phases

Each phase starts when the one before meets its exit test. Publishing is left out.

| Phase | Work | Done when |
| --- | --- | --- |
| 0. Setup | Accounts and tools | A signed hello-world runs on the emulator |
| 1. Spikes | The five below, throwaway code | Each has a yes, or a chosen fallback |
| 2. Foundation | Project, modules, store, server client, secrets, design tokens, strings, parity tables, CI | Ported server tests pass; it connects to `session-lab.py` |
| 3. Core loop | Pair, session list, streaming transcript, send, steer, stop, requests | A real task can be run from the app end to end |
| 4. Parity | Model and agent pickers, mentions, commands, attachments, drawer, settings, offline outbox, media | Parity tables show no `todo` for v1 scope |
| 5. System | Push and relay, share, links, tablet and foldable layout | Alerts arrive with the app closed; share works |
| Later | Widgets, live view, dictation, browser, voice | Each decided on its own |

### Spikes, riskiest first

1. **Streaming transcript:** 2,000 mixed rows, tokens arriving, stick to bottom, hold position when
   older rows load. Measure frames, on a phone if you have one.
2. **Store:** one real iOS reducer and its tests in ArkTS.
3. **Connection:** pairing, SSE over plain HTTP on the LAN, background and resume.
4. **Rich text:** Markdown, highlighting, math and Mermaid while streaming. Compare our own renderer
   with `FluidMarkdown` and `ArkGenie` (both Apache-2.0).
5. **Push end to end:** real token, relay send, decrypt on tap, with a byte-for-byte crypto check
   against the Node vector in Android's tests.

### Spike 1 result: streaming transcript

**Passed**, 28 Dec 2026: 2,000 mixed rows with text streaming every 50 ms, on a VDE-AL10 with
HarmonyOS 7.0, release build. Code in `entry/src/main/ets/spikes/transcript/`.

| Check | Result |
| --- | --- |
| Pinned to the bottom while streaming | Stays at the bottom |
| Reading back, near the end and far up | Text does not move |
| Loading 200 older rows, four times | Text does not move |
| Flinging through history | 95th percentile frame 17 ms, none over 34 ms |
| Real swipes: drag back, swipe to the end | Following stops, then resumes |
| One 20,000-character reply | Follows and holds, but 95th percentile 34 ms when reading inside it |

What the real transcript has to do:

- Use `LazyForEach` with `maintainVisibleContentPosition(true)`. `Repeat` lost the reader's place.
- Send every change through `onDatasetChange`. Mixing it with `onDataAdd` crashes the app.
- Leave `stackFromEnd` off. With it on, the reader's text moved while a row grew.
- Scroll to the end after each change while following, and once on open. The list does not follow
  appended rows by itself.
- Don't jump to the end during a fling. Reaching the end hides the jump button, which resizes the
  footer; following that at once cut the bounce short. It now waits for the list to rest.
- Load older rows from 15 rows below the top, so a fling up runs through page after page.
- Resume following from `onReachEnd` after a forward swipe. `isAtEnd()` at scroll stop misses it,
  because a row can arrive in between.
- Split a reply into one row per block, so streaming only lays out the last one.

Limits of the test: rows were plain text (Markdown is spike 4); one phone; frames were timed on the
UI thread, so render-service drops would not show. A 67 ms frame turns up about once a second with
nothing running, and no more often while streaming; its cause is unknown. Not tried: rows that change
height after loading, the keyboard opening, unfolding or rotation.

### Spike 2 result: store

**Passed**, 28 Dec 2026: 14 tests on a VDE-AL10 with HarmonyOS 7.0, debug build. The store is in
`core/src/main/ets/store/`, the port of `FolderBrowserFeature` in `feature/session`, and the tests in
`entry/src/main/ets/spikes/store/` (tap **Store Tests** in the app).

- Seven tests are ported from iOS under their Swift names; three of those drive a small stand-in for
  `SessionFeature`. Two iOS tests of the Project sheet are left out. Seven more test the store.
- Reducers change `@ObservedV2` state in place. The test store builds the state twice and compares
  the two, so state types need no `copy()` or equality code. The comparison sees `@Trace` arrays,
  maps and nested child state.
- With cancellation deliberately broken, both cancellation tests failed.

What differs from TCA:

- Actions are classes matched with `instanceof`. Unlike a Swift `switch`, the compiler does not check
  that every action is handled.
- Dependencies are passed to the reducer's constructor.
- A child action arriving after its sheet has gone is not reported.
- Not built yet, because this reducer needed none of them: bindings, `forEach`, `onChange`,
  debounce and clocks.

The test library is a small stand-in, because hypium's registry was unreachable.

### Spike 3 result: connection

**Passed**, 28 Dec 2026, against `ios/scripts/session-lab.py`, on a VDE-AL10 with HarmonyOS 7.0,
debug build. The client is in `server/`, the screen and its reducer in
`entry/src/main/ets/spikes/connection/`, and the app's **Connect** button opens it.

| Check | USB forward | Wi-Fi with pairing |
| --- | --- | --- |
| Connect, list the session, read its messages | Passed | Passed |
| Streamed reply: 16 deltas spell exactly what REST saves | Passed | Passed |
| Stream still open after 75 idle seconds | Passed | Passed |
| Server drops the stream: reopen and reload | Passed | Passed |
| Home, then back: stream closes, then the app reloads | Passed | Passed, with a reply missed while away |

The Wi-Fi run paired with a single-use code and Basic auth over plain HTTP, through
`scripts/lan-lab.py`, which puts the lab on the local network. Twelve more tests cover pairing links
(nine ported from iOS), which hosts may use plain HTTP, and the event parser: 26 tests in all pass.

What the client has to do:

- Set `requestInStream`'s `readTimeout` to 0. At the 60 s default the stream was cut after exactly
  60 s, heartbeats or not. Keep its own deadlines: 4.5 s to the first line, 45 s between lines.
- Enforce the plain-HTTP host list itself. The system let the app reach a LAN address with no
  configuration.
- Close the stream in the background and reload over REST when it reopens; nothing is replayed.
- Decode chunks as a stream: a line or a character can be split between two.

Not tried: a real `opencode` server, scanning a QR code, several candidate addresses, Tailscale or
other VPNs, moving between Wi-Fi and mobile data, or a long stay in the background.

### Spike 4 result: rich text

**Passed** for Markdown and code highlighting, 28 Dec 2026, on the same phone. Math, Mermaid and the
comparison with `FluidMarkdown` and `ArkGenie` were left out.

- The parser covers headings, nested and task lists, quotes, fenced code, tables, dividers, links and
  emphasis: the common part of Android's, not all of it. The highlighter follows Android's token rules.
- With 2,000 Markdown rows and a reply streaming, following, holding place and flinging measured the
  same as plain text. Parsing took 1.7 ms per update on average and 3.5 ms at worst.
- Frame timing did not catch the one real bug: streamed words froze half-written, because a `@Builder`
  copies its arguments once. Anything that changes has to be a component. Check the words, not only
  the frames.

## Glass

HarmonyOS 26 draws its immersive material only inside a page's title bar or tab bar. Elsewhere it
logs "Material inactive: out of scope" and shows nothing. `GlassScope` (`core`) therefore lays the
whole app out as a full-height title bar over an empty page. Two rules follow:

- The page must keep its size. Resizing it, as the keyboard does by default, rebuilds everything in
  it, so the keyboard is set to avoid nothing and views rise by `windowInsets.keyboard`.
- This goes around a limit the system sets on purpose. An update could close it, and an app store
  review could object. `Glass.ets` is the one place to swap in a plain blur.

Measured in the real app, release build: no frame over 34 ms while flinging, streaming or dragging
the drawer, on the UI thread.

## v1 status

Built and tried on the phone, 28 and 29 Dec 2026, against the iOS test server, then real OpenCode 2.0.29 and 2.6.7
servers with a scripted model, then paired with a desktop app's own server. All 82 tests
passed, and every main screen was looked at in both languages.

| Area | State |
| --- | --- |
| Connect: address, pairing link, several servers | Works, pairing tried over Wi-Fi |
| Connect: QR scan | Built, not tried |
| Drawer: recents, pins, search, archive, rename, delete, running and unread marks | Works. Archiving needs a newer OpenCode than 2.0.29, which ignores it; the app says so |
| Session: history, streaming, tools, Working, stop, steer, retry, jump to latest | Works, also through a dropped connection. Words sent during the drop appear when the reply ends |
| New session, project and folder choice | Works; the folder's title menu goes up |
| Permissions and questions | Works: allow once, deny, choices. “Always” and typed answers not tried live |
| Model and thinking level | Works, with models a folder adds itself |
| Attachments: photos, camera, files | Pickers not tried; the server takes the format they send |
| Attachments in messages: photo tiles with a zooming viewer, file cards, system preview | Works for photos, PDF and text |
| Compaction: spinner from the tap, then the summary in place | Works on 2.6.7 |
| The ten sessions left last open at once and keep hearing events; memory only | Works, also with the server paused |
| Motion: arriving messages, opening rows, picture zoom and drag away, jump glide, loading placeholder | Works; reduced motion not tried |
| Simplified Chinese, following the phone's language | Built |
| Haptics | Built, felt only by whoever holds the phone |
| About: credits and the MIT notice | Works |
| Light, dark, system appearance | Works |
| Wide screens | Side-by-side layout built, not tried |

Still missing from the v1 scope above: push, share from other apps, Catch Up, mentions and command
suggestions, images in replies, video, math, Mermaid, the offline outbox, drafts kept between
launches, themes, languages other than English and Simplified Chinese, message revert, subagent pages, link opening, parity tables and CI.
Forms with conditional, hidden or external fields aren't handled; the question tool doesn't use them.
Not tried by us: a run with a real model.

## How to run it

- One owner per module, so agents can work in parallel once phase 2 fixes the interfaces.
- Keep `harmony/docs/parity/` like Android's and reuse `android/scripts/ios-sync.py` so iOS changes
  are tracked from day one.
- Port iOS tests under the same names (hypium). Test against `ios/scripts/session-lab.py`; `hdc rport`
  can forward its port to the device.
- Add `harmony/**` to CI. Linux CI needs the command-line tools, and the emulator there needs KVM.

## Other risks

- **Remote access to the server:** we found no official Tailscale client for HarmonyOS NEXT. LAN
  pairing works; anything further needs a tested answer.
- **Moving target:** iOS changes daily.
- **Existing client:** [KettuAI/harmonyos](https://github.com/KettuAI/harmonyos) is a native client
  that already drives OpenCode. It is AGPL-3.0, so copy no code into this MIT repo.

## What was checked

- **Checked directly:** the relay lines, the installed SDK and its kits, the registry timeout and the
  linked Huawei pages.
- **From research agents, not re-checked:** feature inventory and line counts, the server API,
  emulator limits, library names and the upstream server's platform list.
- **Unknown:** token format, and how ArkUI handles the transcript. Nothing has been built.

[tts]: https://developer.huawei.com/consumer/en/doc/harmonyos-guides/push-send-extend-noti
[perm]: https://developer.huawei.com/consumer/en/doc/harmonyos-guides/push-apply-right
[asr]: https://developer.huawei.com/consumer/en/doc/harmonyos-guides/speechrecognizer-guide
