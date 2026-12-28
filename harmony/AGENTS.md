# OpenCode HarmonyOS: agent rules

An unofficial, experimental native port (ArkTS, ArkUI). Releases are tagged `harmony/v*` and carry the
unsigned HAP: a signed one holds the certificate and device IDs of whoever built it. The plan and what v1 has are in
[docs/port-plan.md](docs/port-plan.md). Behaviour, copy, layout and look follow `../ios`: take sizes
from its Tunables. Module layout and tests follow `../android`.

## Modules

| Module | Folder | May import |
| --- | --- | --- |
| `entry` (app) | `entry` | everything |
| `core` | `core` | nothing |
| `server` | `server` | core |
| `media` | `feature/media` | core, server |
| `system` | `feature/system` | core, server |
| `transcript` | `feature/transcript` | core, server, media |
| `composer` | `feature/composer` | core, server, media |
| `settings` | `feature/settings` | core, server, system |
| `session` | `feature/session` | core, server, media, system, transcript, composer |
| `drawer` | `feature/drawer` | core, server, system, session, settings |

Each library is a HAR whose package name equals its module name (hvigor warns otherwise) and
exports through its `Index.ets`. Never add an
upward or cyclic dependency; move the type down instead. `system` is still empty.

## Code

- State management V2 (`@ComponentV2`, `@ObservedV2`, `@Trace`) and `Navigation`. No V1 decorators.
- Log only through `AppLog` in `core`: IDs, counts, statuses, timings. Never tokens, addresses,
  pairing codes or message text.
- Colours and text sizes come from resources, so dark mode works.

## Look

- Glass comes from `Glass.ets` and works only inside `GlassScope` ([why](docs/port-plan.md#glass)). It is
  for controls and navigation, never message, code or card backgrounds.
- Never resize the page for the keyboard; rise by `windowInsets.keyboard`.
- A `@Builder` with arguments copies them once. Use a `@ComponentV2` for anything that changes.
- A view keeps only its last `bindSheet`; put each sheet on its own view.
- Key a `LazyForEach` view by its data source: given another one, it can keep showing the old rows.
- A spacer over other content needs `hitTestBehavior(HitTestMode.None)`, or it takes the touch.

## State

TCA's shape, from `core` ([spike 2](docs/port-plan.md#spike-2-result-store)): reducers change
`@ObservedV2` state in place and return `Effect`s; actions are classes; dependencies go in the
constructor; `TestStore` takes a function that builds the state. Port the iOS tests with each reducer.

## Server

Proven in spike 3 ([docs/port-plan.md](docs/port-plan.md#spike-3-result-connection)): every request
goes through `endpoint()` (it enforces the plain-HTTP host list), the event stream sets
`readTimeout: 0`, and a reopened stream reloads over REST. `scripts/lan-lab.py` serves the iOS lab
to a phone on the local network.

## Transcript list

Proven in spike 1 ([docs/port-plan.md](docs/port-plan.md#spike-1-result-streaming-transcript)):
`List` with `LazyForEach` (not `Repeat`), `maintainVisibleContentPosition(true)`, `stackFromEnd` off,
`onDatasetChange` for every change, scroll to end while following, one row per reply block.
The app's own words go through `t()` from core, with their Chinese in `core/src/main/ets/ui/Words.ets`.
Translate where text is shown, never in state or errors that code compares, and never what people, models or
servers wrote.
Timings and haptics come from `Motion` and `Haptics` in core. Haptics confirm what the finger did;
navigation and background arrivals stay quiet. Under reduced motion, movement goes and fades stay.
Never jump while the list is `moving`: it cuts a fling or its bounce short.

## Build

`./build.sh` builds the debug HAP with DevEco Studio's own tools (`BUILD_MODE=release` to measure). `./build.sh run` also installs it
on the connected device, which needs signing first: open `harmony/` in DevEco Studio, then
File > Project Structure > Signing Configs > Automatically generate signature.

That writes your certificate paths and encrypted passwords into `build-profile.json5`. **Don't commit
that block.**

Package versions start at 1.0.0 or higher; hvigor rejects 0.x.

The SDK is 26.0.0, target and minimum. There is no CI yet. Tests run on a device from a stand-in
runner (Settings > Developer > **Tests**, or `aa start ... --ps spike store`), because `ohpm.openharmony.cn`, which serves hypium, was
unreachable.
