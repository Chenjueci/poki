#!/bin/bash
# Generate both targets from original Sato artwork. Run before XcodeGen.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
ICON="$HERE/Artwork/Sato.png"
MARK="$HERE/Artwork/Signal.png"
meta='{"info":{"version":1,"author":"sato"}}'

catalog() { rm -rf "$1"; mkdir -p "$1"; echo "$meta" > "$1/Contents.json"; }
mark() {
  local path="$1/$2.imageset"
  mkdir -p "$path"
  sips -Z "$3" "$MARK" --out "$path/signal@3x.png" >/dev/null
  echo '{"images":[{"filename":"signal@3x.png","idiom":"universal","scale":"3x"}],"info":{"version":1,"author":"sato"}}' > "$path/Contents.json"
}
signals() {
  mark "$1" Signal 360
  mark "$1" SignalCompact 81
  mark "$1" SignalSmall 66
}
APP="$HERE/Sato/Assets.xcassets"
catalog "$APP"
mkdir -p "$APP/AppIcon.appiconset"
cp "$ICON" "$APP/AppIcon.appiconset/icon-1024.png"
echo '{"images":[{"filename":"icon-1024.png","idiom":"universal","platform":"ios","size":"1024x1024"},{"appearances":[{"appearance":"luminosity","value":"dark"}],"filename":"icon-1024.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"version":1,"author":"sato"}}' > "$APP/AppIcon.appiconset/Contents.json"
mkdir -p "$APP/AccentColor.colorset"
echo '{"colors":[{"idiom":"universal","color":{"color-space":"srgb","components":{"red":"0x59","green":"0x66","blue":"0xE8","alpha":"1.000"}}}],"info":{"version":1,"author":"sato"}}' > "$APP/AccentColor.colorset/Contents.json"
signals "$APP"
# The app icon as a picture for the app's own pages (the conversations' header), small: 64 points at 3x.
mkdir -p "$APP/SatoIcon.imageset"
sips -Z 192 "$ICON" --out "$APP/SatoIcon.imageset/icon@3x.png" >/dev/null
echo '{"images":[{"filename":"icon@3x.png","idiom":"universal","scale":"3x"}],"info":{"version":1,"author":"sato"}}' > "$APP/SatoIcon.imageset/Contents.json"
# Provider logos (Sato/ProviderIcons, see its README) as vector template images.
logos() {
  for svg in "$HERE"/Sato/ProviderIcons/*.svg; do
    name="Provider-$(basename "$svg" .svg)"
    mkdir -p "$1/$name.imageset"
    cp "$svg" "$1/$name.imageset/logo.svg"
    echo '{"images":[{"filename":"logo.svg","idiom":"universal"}],"info":{"version":1,"author":"sato"},"properties":{"preserves-vector-representation":true,"template-rendering-intent":"template"}}' > "$1/$name.imageset/Contents.json"
  done
}
logos "$APP"
# Connectors' own marks (Sato/ConnectorIcons) in their colours, as vectors: name.svg, with
# name-dark.svg for Dark Mode where the company draws the mark for a dark ground.
for svg in "$HERE"/Sato/ConnectorIcons/*.svg; do
  base="$(basename "$svg" .svg)"
  case "$base" in *-dark) continue ;; esac
  set="$APP/Connector-$base.imageset"
  mkdir -p "$set"
  cp "$svg" "$set/mark.svg"
  if [ -f "$HERE/Sato/ConnectorIcons/$base-dark.svg" ]; then
    cp "$HERE/Sato/ConnectorIcons/$base-dark.svg" "$set/mark-dark.svg"
    echo '{"images":[{"filename":"mark.svg","idiom":"universal"},{"appearances":[{"appearance":"luminosity","value":"dark"}],"filename":"mark-dark.svg","idiom":"universal"}],"info":{"version":1,"author":"sato"},"properties":{"preserves-vector-representation":true,"template-rendering-intent":"original"}}' > "$set/Contents.json"
  else
    echo '{"images":[{"filename":"mark.svg","idiom":"universal"}],"info":{"version":1,"author":"sato"},"properties":{"preserves-vector-representation":true,"template-rendering-intent":"original"}}' > "$set/Contents.json"
  fi
done
# A connector whose company publishes only its full logo, as a picture: name.png in Sato/ConnectorIcons.
for png in "$HERE"/Sato/ConnectorIcons/*.png; do
  set="$APP/Connector-$(basename "$png" .png).imageset"
  mkdir -p "$set"
  cp "$png" "$set/logo.png"
  echo '{"images":[{"filename":"logo.png","idiom":"universal"}],"info":{"version":1,"author":"sato"}}' > "$set/Contents.json"
done
# Proxy apps' own App Store icons (Sato/ProxyIcons, see its README) beside their names in Setup.
for png in "$HERE"/Sato/ProxyIcons/*.png; do
  name="Proxy-$(basename "$png" .png)"
  mkdir -p "$APP/$name.imageset"
  cp "$png" "$APP/$name.imageset/icon@3x.png"
  echo '{"images":[{"filename":"icon@3x.png","idiom":"universal","scale":"3x"}],"info":{"version":1,"author":"sato"}}' > "$APP/$name.imageset/Contents.json"
done
# Apps' own App Store icons (Sato/AppIcons) are not in the catalogue: the build copies the PNGs into
# the app and AppIconStore reads them there, so a stale catalogue cannot drop one.

LAUNCH="$HERE/Sato/LaunchArt"
LAUNCH_IMAGES="$HERE/Sato/LaunchImages"
rm -rf "$LAUNCH_IMAGES"
mkdir -p "$LAUNCH_IMAGES"
cp "$LAUNCH/LaunchBackdrop.png" "$LAUNCH_IMAGES/LaunchBackdrop.png"
swift "$HERE/scripts/make-launch-art.swift" "$HERE/Shared/Fonts/AlloRounded-Bold.ttf" "$LAUNCH/LaunchSignal.png" \
  "$LAUNCH_IMAGES/LaunchWordmark@3x.png" "$LAUNCH_IMAGES/LaunchSignal@2x.png" "$LAUNCH_IMAGES/LaunchWordmarkDark@3x.png"
LAUNCH_GROUND='"red":"0xF5","green":"0xF7","blue":"0xFA"'
LAUNCH_GROUND_DARK='"red":"0x05","green":"0x07","blue":"0x0D"'
LAUNCH_VERSION="$(cat "$LAUNCH/LaunchBackdrop.png" "$LAUNCH/LaunchBackdropDark.png" "$LAUNCH_IMAGES/LaunchWordmark@3x.png" \
  "$LAUNCH_IMAGES/LaunchWordmarkDark@3x.png" <(echo "$LAUNCH_GROUND $LAUNCH_GROUND_DARK") | shasum | cut -c1-10)"
dark='"appearances":[{"appearance":"luminosity","value":"dark"}],'
mkdir -p "$APP/LaunchBackdrop-$LAUNCH_VERSION.imageset" "$APP/LaunchWord-$LAUNCH_VERSION.imageset" "$APP/LaunchGround-$LAUNCH_VERSION.colorset"
cp "$LAUNCH/LaunchBackdrop.png" "$APP/LaunchBackdrop-$LAUNCH_VERSION.imageset/light.png"
cp "$LAUNCH/LaunchBackdropDark.png" "$APP/LaunchBackdrop-$LAUNCH_VERSION.imageset/dark.png"
echo "{\"images\":[{\"filename\":\"light.png\",\"idiom\":\"universal\",\"scale\":\"1x\"},{$dark\"filename\":\"dark.png\",\"idiom\":\"universal\",\"scale\":\"1x\"}],\"info\":{\"version\":1,\"author\":\"sato\"}}" > "$APP/LaunchBackdrop-$LAUNCH_VERSION.imageset/Contents.json"
cp "$LAUNCH_IMAGES/LaunchWordmark@3x.png" "$APP/LaunchWord-$LAUNCH_VERSION.imageset/light@3x.png"
cp "$LAUNCH_IMAGES/LaunchWordmarkDark@3x.png" "$APP/LaunchWord-$LAUNCH_VERSION.imageset/dark@3x.png"
echo "{\"images\":[{\"filename\":\"light@3x.png\",\"idiom\":\"universal\",\"scale\":\"3x\"},{$dark\"filename\":\"dark@3x.png\",\"idiom\":\"universal\",\"scale\":\"3x\"}],\"info\":{\"version\":1,\"author\":\"sato\"}}" > "$APP/LaunchWord-$LAUNCH_VERSION.imageset/Contents.json"
echo "{\"colors\":[{\"idiom\":\"universal\",\"color\":{\"color-space\":\"srgb\",\"components\":{$LAUNCH_GROUND,\"alpha\":\"1.000\"}}},{$dark\"idiom\":\"universal\",\"color\":{\"color-space\":\"srgb\",\"components\":{$LAUNCH_GROUND_DARK,\"alpha\":\"1.000\"}}}],\"info\":{\"version\":1,\"author\":\"sato\"}}" > "$APP/LaunchGround-$LAUNCH_VERSION.colorset/Contents.json"
sed "s/__V__/$LAUNCH_VERSION/g" "$LAUNCH/LaunchScreen.storyboard" > "$HERE/Sato/LaunchScreen.storyboard"
echo "launch pictures version $LAUNCH_VERSION"

WIDGET="$HERE/SatoWidgets/Assets.xcassets"
catalog "$WIDGET"
signals "$WIDGET"
# The calling agent's logo on the Live Activity.
logos "$WIDGET"
echo "assets in $APP and $WIDGET"
