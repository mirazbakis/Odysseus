<p align="center"><img src="Images/logo.png" width="128" alt="Odysseus"></p>

<h1 align="center">Odysseus</h1>

<p align="center"><b>An app store and signer that runs on your iPhone.</b><br>
Browse your sources, sign with your own certificate or Apple ID, and install.</p>

<p align="center">
<a href="https://github.com/mirazbakis/Odysseus/releases/latest/download/Odysseus.ipa"><b>Download the IPA</b></a> ·
<a href="https://altdirect.app/?url=https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json">Add the source</a> ·
<a href="https://github.com/mirazbakis/Odysseus/releases/latest">What's new</a>
</p>

<p align="center">
<img src="Images/discover.png" width="260" alt="Discover, with featured and new apps">
&nbsp;&nbsp;
<img src="Images/files.png" width="260" alt="The file manager">
</p>

## One tap from store to Home Screen

Odysseus puts every app from your sources in one catalog. Tap **Get**, and it downloads, signs and installs the app.

- **Discover** has featured apps, new and updated apps, categories and search. An app that's in several sources shows up once, and you choose where to get it.
- **Opens right away.** Your sources are kept on your iPhone and shown at once, while new versions load in the background. Sources with more than 15,000 apps are no problem.
- **Updates.** Odysseus tells you when a source has a newer version of an app you signed, and installs it over the old one. Update All does every app in one go.

## Sign your way

- **Your certificate.** Import a `.p12` and `.mobileprovision`, and see whether Apple still accepts it. Odysseus asks Apple directly and can warn you, or stop, before you sign with a revoked one.
- **Your Apple ID.** Odysseus makes its own certificate on your account, with the private key made on your iPhone. Refresh All signs those apps for another 7 days.
- **Many apps at once.** Select them in the Library, and sign, install or delete them together.

## Make apps your own

- Change the name, icon, bundle ID, version and minimum iOS
- Add tweaks: `.dylib`, `.deb`, or a `.zip` with a `.framework` or `.bundle`
- Use your own entitlements, or keep the app's keychain groups
- Turn on file sharing, ProMotion or Game Mode, and turn Liquid Glass on or off

## A file manager built in

Look inside any app in your Library before you sign it. Edit text files and property lists, unzip archives, move and rename files, and package an app folder as an `.ipa` again. The folders Odysseus needs are locked, so you can't break your Library by accident.

## Also in there

- Installs through a local server, or with a pairing file and LocalDevVPN
- Reminders before a certificate or app runs out
- Sources by link or QR code, with import and export
- 12 languages: English, Arabic, Chinese (Simplified), German, Italian, Japanese, Korean, Lithuanian, Polish, Russian, Turkish and Vietnamese

## Install

You need iOS 17 or later. Liquid Glass needs iOS 26.

1. [Download Odysseus.ipa](https://github.com/mirazbakis/Odysseus/releases/latest/download/Odysseus.ipa). It isn't signed.
2. Sign and install it with the tool you already use, such as AltStore, SideStore or [AltLoad](https://github.com/mirazbakis/AltLoad).
3. Open Odysseus, then add your certificate in the Library or sign in under Settings → Apple ID.

Odysseus doesn't come with certificates.

## Build it yourself

With Xcode 26 on a Mac:

```sh
git clone https://github.com/mirazbakis/Odysseus
cd Odysseus
make iphoneos   # → packages/Odysseus.ipa
```

GitHub Actions builds every push, and a tag like `v1.0` publishes a release. The Xcode project and target are still called `Feather`.

## License

Odysseus is free software under the **GPL-3.0** (see [LICENSE](LICENSE)), like Feather and FreeSign.

Apple ID signing uses **SideSign** from SideStore / Catalyst, vendored in [`SideSign/`](SideSign) under the **AGPL-3.0** ([SideSign/LICENSE](SideSign/LICENSE)), with its dependencies CodeSignKit, GSACryptoKit and AnisetteKit. GPL-3.0 section 13 allows combining with AGPL-3.0 code; the SideSign parts stay under the AGPL-3.0. The signing engine in [`Zsign/`](Zsign) is under the MIT license ([Zsign/LICENSE](Zsign/LICENSE)).

## Credits

- **Miraz Bakis**: Odysseus
- [Samara](https://github.com/khcrysalis): [Feather](https://github.com/claration/Feather), the original app
- [Frizzle](https://github.com/FrizzleM): [FreeSign](https://github.com/FrizzleM/FreeSign)
- [SideStore](https://github.com/SideStore) and [Magesh K](https://github.com/mahee96): SideSign, CodeSignKit, AnisetteKit, GSACryptoKit
- [zsign](https://github.com/zhlynn/zsign) and [Zsign-Package](https://github.com/CLARATION/Zsign-Package): on-device signing
- [idevice](https://github.com/jkcoxson/idevice): installs over the pairing file
- [Vapor](https://github.com/vapor/vapor), [Nuke](https://github.com/kean/Nuke), [Zip](https://github.com/marmelroy/Zip), [SWCompression](https://github.com/tsolomko/SWCompression)
- [plistserver](https://github.com/nekohaxx/plistserver): hosted at api.palera.in
- [LiveContainer](https://github.com/LiveContainer/LiveContainer): Mach-O fixes
- [Asspp](https://github.com/Lakr233/Asspp): server setup code
