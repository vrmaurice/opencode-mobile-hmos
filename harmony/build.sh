#!/bin/sh
# Builds the debug HAP with the tools inside DevEco Studio.
#   ./build.sh          build
#   ./build.sh run      build, install on the connected device and launch
#   BUILD_MODE=release ./build.sh ...   optimised build, for measuring
set -e
cd "$(dirname "$0")"
D=/Applications/DevEco-Studio.app/Contents
export DEVECO_SDK_HOME="$D/sdk" JAVA_HOME="$D/jbr/Contents/Home" NODE_HOME="$D/tools/node"
export PATH="$JAVA_HOME/bin:$NODE_HOME/bin:$PATH"
"$D/tools/ohpm/bin/ohpm" install --all
"$D/tools/hvigor/bin/hvigorw" assembleHap --mode module -p product=default -p buildMode="${BUILD_MODE:-debug}" --no-daemon

if [ "$1" = "run" ]; then
  HDC="$D/sdk/default/openharmony/toolchains/hdc"
  HAP=entry/build/default/outputs/default/entry-default-signed.hap
  if [ ! -f "$HAP" ]; then
    echo "No signed HAP. Set up signing once in DevEco Studio (see AGENTS.md)." >&2
    exit 1
  fi
  "$HDC" install -r "$HAP"
  BUNDLE=$(sed -n 's/.*"bundleName": "\([^"]*\)".*/\1/p' AppScope/app.json5)
  "$HDC" shell aa start -a EntryAbility -b "$BUNDLE"
fi
