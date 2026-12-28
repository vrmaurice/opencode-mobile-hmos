# OpenCode for HarmonyOS (unofficial)

An unofficial, experimental port of the [OpenCode mobile app](https://github.com/anomalyco/opencode-mobile) to
HarmonyOS NEXT, written in ArkTS and ArkUI. It is not made, reviewed or supported by Anomaly.

非官方的 OpenCode 移动应用鸿蒙原生移植版，使用 ArkTS 和 ArkUI 编写，属于个人实验项目，与 Anomaly 官方无关。

<p>
  <img src="docs/media/en-chat.png" width="24%" alt="A reply with code and a table">
  <img src="docs/media/en-permission.png" width="24%" alt="Approving an edit">
  <img src="docs/media/zh-photos.png" width="24%" alt="A chat with photos, in Chinese">
  <img src="docs/media/zh-chats.png" width="24%" alt="The list of chats, in Chinese">
</p>

The app is a remote for OpenCode running on your own computer: it needs that computer to do anything.

## What it does

- Start, read, steer and stop sessions, with replies streaming in as they are written
- Approve or deny edits and commands, and answer questions
- Markdown, highlighted code, tables, photos and files
- Pin, rename, search, archive, fork and compact sessions; pick the model and the project
- Light and dark, HarmonyOS glass, English and Simplified Chinese (follows the phone)

Not there yet: push notifications, sharing, voice, math and Mermaid. The full list is in
[docs/port-plan.md](docs/port-plan.md).

## Install

You need HarmonyOS with API 26 or later, and OpenCode on your computer. It has only been tried on one phone;
tablets and PCs are untested.

1. Take the `.hap` from [Releases](https://github.com/vrmaurice/opencode-mobile-hmos/releases). It is **not signed**, so
   sign it with your own Huawei developer certificate before installing.
2. On your computer, run `opencode pair`, then scan the code with the app.

To build it yourself, see [AGENTS.md](AGENTS.md#build).

## Credits

OpenCode is by [Anomaly](https://github.com/anomalyco) and its contributors. The iPhone and Android apps this one is
ported from are by Dan Smolsky, Kit Langton, Ryan Vogel, Adam Hearn and everyone who contributed. The HarmonyOS port is
by Maurice Vanrumbeke and Claude 🙂. [MIT license](../LICENSE).
