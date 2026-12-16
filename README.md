# Redact — hide the emails, keys and card numbers in a screenshot before you share it

[![CI](https://github.com/monsefknk/Redact/actions/workflows/ci.yml/badge.svg)](https://github.com/monsefknk/Redact/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

Paste or drop a screenshot. Redact reads it **on your Mac** and finds what you didn't mean to share: email addresses, phone numbers, API keys and passwords, card numbers, IBANs, IP addresses and faces. Each one gets a solid box. Click a box to uncover it, drag to cover anything else, then copy or save. The result carries no metadata, so a photo's location doesn't go with it either.

| Light | Dark |
|---|---|
| ![Redact in light mode](screenshots/redact-light.png) | ![Redact in dark mode](screenshots/redact-dark.png) |

| Before | After (what you share) |
|---|---|
| ![A support email full of personal details](screenshots/before.png) | ![The same email with every detail covered](screenshots/after.png) |

<!-- GIF placeholder: ⇧⌘⌃4 → ⌘V in Redact → boxes appear → ⌘C → paste into Slack -->

## Features

- **On-device and offline.** Text recognition and face detection use Apple's Vision framework. Redact never touches the network.
- **Finds the usual leaks**, each with a check that keeps false alarms down:

  | Kind | How Redact decides |
  |---|---|
  | Keys & passwords | Known token formats (OpenAI, Anthropic, Stripe, GitHub, Slack, AWS, Google, JWTs, private-key headers), values after labels like `password:` or `token=` (the label stays readable), and long random-looking strings, judged by entropy. Git hashes and plain words are left alone |
  | Card numbers | 13–19 digits that pass the Luhn checksum, so order numbers aren't flagged |
  | Bank accounts | IBANs that pass the ISO 13616 mod-97 check |
  | Email addresses | Standard address pattern |
  | Phone numbers | Apple's phone-number detector, 7–15 digits |
  | IP addresses | IPv4 and IPv6. A time like 10:30:45 isn't an address |
  | Faces | Vision face detection |

- **Solid boxes only**, black or white. Blur and pixelation can be partly reversed on text ([Depix](https://github.com/spipm/Depix) shows how), so Redact doesn't offer them.
- **No metadata on export.** EXIF, GPS location, camera and software tags are all dropped.
- **You stay in charge.** Click a box to toggle it, drag to add one, or cover or uncover a whole category from the sidebar. The sidebar shows masked previews like `ja•••om`, so Redact never displays a secret in full.
- Opens images from **⌘V**, drag and drop, the Dock icon, or Finder's **Open With → Redact**.
- A **command-line mode** for scripts: `-scan` and `-redact`.

## Install

1. Download `Redact.zip` from the [latest release](https://github.com/monsefknk/Redact/releases/latest), unzip it and move **Redact** to Applications.
2. The first time you open it, macOS will block it because it isn't notarized: open **System Settings → Privacy & Security** and click **Open Anyway**.

A Homebrew cask is on the roadmap.

## Usage

1. Take a screenshot to the clipboard (**⇧⌘⌃4**) and press **⌘V** in Redact, or drop an image on the window.
2. Look over the boxes. A dashed orange outline means *not covered*; click any box to switch it. Drag across the image to cover something Redact missed.
3. Press **⌘C** to copy the result or **⌘S** to save it as a PNG.

### From the command line

```bash
/Applications/Redact.app/Contents/MacOS/Redact -scan shot.png
/Applications/Redact.app/Contents/MacOS/Redact -redact shot.png shot-redacted.png
```

`-scan` lists what it would cover, without repeating it:

```
email   ja•••om  at 297,109 size 355×30
phone   +1•••32  at 131,277 size 237×30
card    42•••42  at 196,327 size 288×28
secret  9f•••3H  at 260,472 size 312×38
```

`-redact` covers everything it finds and writes a metadata-free PNG.

## How it works

The logic lives in **RedactKit**, a Swift package with no dependencies:

- `Detectors` takes one line of text and returns the sensitive ranges. It's plain Swift: regular expressions, the Luhn and IBAN checksums, an entropy test for random strings, and overlap rules (a card number isn't also reported as a phone number).
- `Scanner` runs `VNRecognizeTextRequest` with language correction **off**, because keys and emails aren't words and "correcting" them would break matches. `VNRecognizedText.boundingBox(for:)` turns each match into a box around just those characters.
- `Renderer` draws the boxes and writes a PNG through ImageIO with no properties attached.

```bash
cd RedactKit && swift test   # 14 tests, including one that renders text, reads it back with Vision and checks the box
```

## Build from source

```bash
brew install xcodegen
xcodegen generate
open Redact.xcodeproj
```

Requires Xcode 16 or later. `Redact -snapshot screenshots` re-renders the images in this README from a made-up email.

## Roadmap

- Homebrew cask
- Watch the Screenshots folder and offer to clean new screenshots
- Your own patterns, such as internal host names or ticket IDs
- Names and street addresses
- PDFs, and a Services menu item ("Redact Image")

## Known limitations

- **Not signed or notarized** (that needs a paid Apple Developer account). Use **Open Anyway** as described above, or run `xattr -dr com.apple.quarantine /Applications/Redact.app`.
- **Always look before you share.** OCR can miss tiny, rotated, low-contrast or handwritten text. Drag to cover anything it missed.
- Face detection finds faces but doesn't recognise them, and it can miss small or side-on faces.
- Names and street addresses aren't detected yet.
- The first scan after installing can take up to a minute while macOS prepares its text-recognition model. After that a screenshot takes about 0.3 s.

## Contributing

Bug reports and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md). New detectors should come with tests that show both a match and a near miss.

## License

MIT © Monsef Kounka
