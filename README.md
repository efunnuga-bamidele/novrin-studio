# Novrin Studio

Cuts out, tidies up and resizes pictures, one or hundreds at once. For the Mac.

- **Drop pictures in**: JPEG, PNG, HEIC, TIFF and WebP, or a whole folder. Opening and pasting work too. What cannot be opened is named.
- **Take the background away.** Apple's Vision finds the subject on this Mac. A brush adds or takes away, the edge can be soft, and behind it comes nothing, a colour, the blurred background or a picture of yours.
- **Enlarge** 2, 3 or 4 times, or make pictures exactly as large as a shop, a document or a social page wants them. There are ready sizes.
- **Crop, turn, mirror, straighten.** Light, contrast, colour, warmth, sharpness, noise. Frames and round corners. Your name or logo as a watermark.
- **Recipes**: save the steps under a name and use them on as many pictures as you like. You see them on your pictures first.
- **Export** as JPEG, PNG, HEIC or TIFF, with the file size shown before you save, and names from a pattern such as `Shop {number} {name}`. When something goes wrong, a list says with which picture and why.
- **Undo** for everything.

## Please note

- **Enlarging is not AI.** It calculates between the dots that are there. The picture gets larger, not more detailed. We compared what macOS offers; the numbers are in [docs/design.md](docs/design.md).
- **Nothing is made up.** The app does not invent parts of a picture and does not change faces or bodies.
- **Fine hair, fur and glass** are hard to cut out, and the brush may be needed.
- **JPEG cannot be clear.** Clear parts become white there; PNG, HEIC and TIFF keep them.

## Your pictures are safe

- The originals are only read. No export ever replaces a picture that is open, whatever name you choose.
- A file that is already in the target folder is replaced only after a question, and then goes to the Trash.
- An export gets its name only when it is complete. When you stop, no half pictures are left.
- Your open pictures and all steps come back after a crash. When you quit, you can keep them for the next time.

All rules are in [docs/design.md](docs/design.md).

## Privacy

The app never uses the internet. Exports hold no place, time or camera, unless you switch that on for this run of the app. Recipes, and pasted pictures while they are open, stay in `~/Library/Application Support/Novrin Studio`.

## Keys

| Key | Does |
|---|---|
| ⌘O and ⌘V | open, paste |
| ⌘E | export |
| Arrow keys | next and previous picture |
| ⌘A, ⇧⌘A | pick all; same steps for all |
| ⌘L and ⌘R | turn left, right |
| ⌘B | show the original |
| ⌘0 and ⌘1 | whole picture, real size |
| ⌫ | take the picked pictures out of the list |

## Limits

- A picture can have up to 200 million dots and 200 MB, and 2,000 can be open at a time.
- Only the first picture of a file with several is used. No RAW photos, no moving pictures.
- HDR brightness is not kept: the normal picture is used.
- It has been tried on one Mac with Apple silicon, with drawn test pictures. It has not been tried with real photos, on Intel or on other Macs yet.

## Install

Needs macOS 14 or later and Apple silicon. The app is not signed with a paid Apple account, so macOS blocks it the first time. Try to open it once, then choose **Open Anyway** in System Settings, Privacy & Security.

## Build

- `macos/Sources/StudioCore`: pictures, steps, cutting out, recipes and export, without the window.
- `macos/Sources/NovrinStudio`: the app. It uses `novrin-kit`, which must be in the folder next to this one.

```bash
cd macos && swift test
```

```bash
macos/package.sh
```

The app and the disk image are then in `macos/dist`. The tests work only with pictures they draw themselves, in temporary folders. `NOVRIN_BIG=1` adds the ones with 200 million dots and with 500 large pictures.

For trying things out, in a debug build only:

| Setting | Does |
|---|---|
| `NOVRIN_DATA=<folder>` | keeps recipes and open pictures there |
| `NOVRIN_DEMO=1` | keeps everything in a temporary folder of its own |
| `NOVRIN_SNAPSHOT=<file.png>` | draws the window into a file and quits; `NOVRIN_SCENE` is `start`, `cut`, `brush`, `crop`, `light`, `size`, `mark`, `recipes`, `try`, `export` or `report`, `NOVRIN_SIZE` is `1240x780` or `smallest`, `NOVRIN_LOOK` is `light` or `dark` |
| `NOVRIN_SELFTEST=<empty folder>` | drives the app with invented pictures through its keys, buttons, mouse, clipboard and files, crashes a second one, and ends with code 0 when all was right. With `NOVRIN_PART=big` it does the part with 300 pictures |
