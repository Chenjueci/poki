# Sato for iPhone

<img alt="Sato" src="native/ios-app/Artwork/Sato.png" width="112">

Sato brings a voice session, screen sharing and phone tasks together on an iPhone. The home screen has direct entry points for live voice, models and WeChat names. The signal changes with the call state. It rests in Low Power Mode, under thermal pressure or when Reduce Motion is on.

This tree contains the phone app, widgets, optional local tunnel, on-device engine, Rust launcher, voice adapter, signing CLI, Mac companion and optional self-hosted relay. It builds without a checkout of the original project. See [the source and license notice](NOTICE.md).

## Install

Choose the **sato** branch in Codemagic, select **Sato unsigned IPA (external)** and start a manual build. The workflow uses Xcode 27.2 and generates the assets, native libraries and Xcode projects. Download **Sato-external-unsigned.ipa**, **Sato-signing.zip** and **SHA256SUMS** from the same build. These artifacts must be signed for your device before installation.

On a supported computer with Rust stable, build the optional setup CLI from the repository root and point it at those local files. Use an Apple developer identity you control.

~~~sh
cargo build --release --manifest-path desktop/Cargo.toml -p sato-setup-cli
desktop/target/release/sato-setup install --ipa Sato-external-unsigned.ipa --signing-zip Sato-signing.zip
~~~

Follow device prompts to trust the computer and enable Developer Mode. The external edition also requires a compatible external loopback connection. Follow **Settings → Setup** to select your connection, pair this iPhone and turn automation on. Keep pairing files and authentication links private.

Sato uses com.chenjueci.sato and group.com.chenjueci.sato before signing. Keep that identity separate from other apps. Existing sign-ins, chat history, contact mappings, shortcuts and pairing records do not automatically transfer. Reuse your own relay base URL if necessary, then create new agent links in Sato. There is no default relay or bundled user key. Deploying a Worker is optional.

## First task

1. Open **Models** and sign in with ChatGPT for live voice. For text tasks, select a supported provider and configure its credentials.
2. Review **Settings → Approvals**. Start with confirmations enabled.
3. Open **WeChat names** and save the contact's exact WeChat remark. 老婆 and 女朋友 share a mapping.
4. Open **Talk live**. Try “打开微信”, then “给老婆写一句晚安，先别发送”. Check the recipient and draft. Available phone actions depend on pairing and connection status.
5. In a connected ChatGPT call on iOS 27 or later, use **Share Screen** to choose a display. Sharing can include notifications and other apps. **Pause Actions** pauses phone operations. Stop sharing separately to end screen access. Screen History is a separate optional feature.

For reconnect automation, follow the in-app guide to make a local shortcut named **Sato Loopback** with the **Reconnect Sato** action. Run it once before enabling Screen History. Add a Wi-Fi automation if desired.

## Checks

~~~sh
node --test test/*.test.mjs
swift test --package-path native/ios/SatoCore
npm ci --prefix deploy/cf-relay
npm --prefix deploy/cf-relay test
npm ci --prefix sato-cli
npm --prefix sato-cli run typecheck
~~~

Use macOS with Xcode for the NetworkExtension package, native UI tests and signing. The full build steps are in [codemagic.yaml](codemagic.yaml). The app uses XcodeGen. Edit its YAML specifications and run native/ios-app/scripts/make-assets.sh before generating either project. The fork has no signed update feed configured. Distribute the matching source with each build.
