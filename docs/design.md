# Novrin Studio for Mac: first version

Cuts out backgrounds, enlarges, crops, corrects and labels pictures, one or hundreds at once. For somebody who is not technical: drop the pictures in, choose what should happen, press Export.

## Safety rules

These come before every feature. When a rule and a feature disagree, the feature goes.

1. **An original is only read.** No picture that is open in the app is ever the place of an export, whatever name is chosen; the export gets a number instead.
2. **Nothing in the target folder is replaced without a yes.** The yes counts for exactly the files that were there when the app asked: same name, same file, same time of change. They go to the Trash. Anything that turns up later is kept, and the export gets a number, never one that another picture of the same export is called by. Pictures that are opened while an export runs count as originals too.
3. **An export is written as a new file, read back, and only then gets its name**, in one step. A stop or a crash leaves no half picture under a real name. (On a disk that cannot give a name only when it is free, such as exFAT, the name is first taken with an empty file; a crash in that moment leaves the empty file.) A stop waits until what is just being written is complete or gone, at most 10 seconds for a disk that does not answer. Halves that a crash left are hidden files, `.novrin-studio-partial-…`; the next export into the folder takes them away when they are older than a day.
4. **Pictures are never mixed up.** Each export carries its own picture, steps and name from beginning to end. When a file is no longer the one that was opened (size, time, file number; not the number of the disk, which macOS changes), it is not exported, and the app says so.
5. **Exports hold no photo data**: place, time, camera, serial numbers, names. They are built from dots alone. Two switches, off at every start, add "Camera and date" and "Place"; also then only from a list of known fields, never serial numbers or an owner's name. The colour profile is one of the Mac's own, never the one in the file, because screenshots carry the name of the display. Dots that were made clear keep no colour, so a removed background cannot be brought back. What can be seen through a little, the soft rim around the subject, keeps the colour it had. (HEIC is not exact to the dot: at the edge of the subject a few clear dots get a trace of its colour.)
6. **What goes wrong is listed**, picture by picture, with the reason. A picture that failed has no export.
7. **Nothing is invented.** No parts of a picture are made up, no faces or bodies are changed. Enlarging only calculates between the dots that are there.
8. **Files from strangers have limits** (below), and are checked before they are unpacked.
9. **Everything can be undone**, also taking pictures out and deleting recipes: the last 200 steps, until the app ends. Two things cannot, and the app asks before: giving up changes when quitting, and forgetting pictures that are not there any more.
10. **No network.** No model is downloaded.

## The steps, always in this order

The order is fixed, so that a recipe gives the same result however it was put together.

| # | Step | How | Measured in |
|---|---|---|---|
| 1 | Upright | The turn that the camera noted, all eight kinds | |
| 2 | Cut out | See below | parts of the picture |
| 3 | Noise | `CINoiseReduction` | dots of the picture |
| 4 | Warmth, light, contrast, colour | White point, exposure in stops, contrast around the middle on the eye's scale, saturation | −100 to 100 |
| 5 | Blurred background | When chosen: the background alone is blurred, so that the subject leaves no glow in it | parts of the picture |
| 6 | Turn, mirror | Quarters: no dot is changed | |
| 7 | Straighten | Up to 45°. The frame shrinks to the largest one of the same shape without empty corners | degrees |
| 8 | Crop | In parts of what is left | 0 to 1 |
| 9 | Size | Own size, 2 to 4 times, a longest side, or an exact box (whole picture inside, filled, or with a margin) | dots |
| 10 | Sharpness | `CIUnsharpMask` | dots of the result |
| 11 | Background | Clear, a colour, or a picture that fills the sheet | |
| 12 | Corners and frame | Rounded corners, a frame lying on the edge: the size stays exact | parts of the short side |
| 13 | Watermark | Text or a picture, nine places inside the frame, size, strength | parts of the result |

A step that is at zero is left out, not calculated with zero: a picture without steps comes out with the same dots.

"A longest side" and "whole picture inside" never enlarge. "Filled" and "with a margin" give exactly the size asked for, and enlarge when they must; the app then says by how much.

## Cutting out

Apple's `VNGenerateForegroundInstanceMaskRequest`, on this Mac. It gets the upright picture with at most 2,048 dots on the long side and gives a mask of the same size. All subjects it finds are kept. The window and the export use the same mask.

Then, in this order: the brush strokes (add or take away; a stroke is a line with round ends, kept as places from 0 to 1 and a width in parts of the long side), "pull in" (makes the mask up to 0.5% of the long side smaller, against a rim of the old background), "soft edge" (blurs it by up to 1%).

When no subject is found and nothing was painted, the picture is not exported and listed. With paint alone the mask is what was painted.

Measured on drawn things whose outline is known (a mug with a handle, a bottle, a toy duck): the overlap with the true outline is 96 to 99%. The tests ask for at least 95%, and for no more than 1% of wrong dots. Hair, glass and fur are harder; the README says so. Vision's own mask is 512 dots wide and scaled up along the edges, so fine hair is lost.

## Colour

- **Working space**: linear, with the wide primaries of ITU-R 2020, in 16-bit floating numbers. All usual photo colours fit in it without being cut off.
- **Export**, "the picture's own" (standard): sRGB, Display P3, Adobe RGB, ProPhoto or ITU-R 2020 stay what they are. Any other profile is converted: to Display P3 when it is wider than sRGB, otherwise to sRGB. Grey, indexed and CMYK pictures become sRGB. "sRGB for the web" converts everything.
- **Depth**: PNG and TIFF keep 16 bits when the original has more than 8. JPEG and HEIC are written with 8.
- **HDR** brightness (gain maps, HLG, PQ) is not kept: the normal picture is used.
- **Transparency** is kept in PNG, HEIC and TIFF. In JPEG it becomes white.

## Enlarging: what macOS offers

Drawn test pictures (1920 × 1280: text, coloured shapes, a scene with leaves and thin lines) were made 2 and 4 times smaller by averaging, enlarged again, and compared with the true ones. Higher is closer to the truth (PSNR in dB, and structural similarity).

| | Text 2× | Shapes 2× | Scene 2× | Text 4× | Shapes 4× | Scene 4× |
|---|---|---|---|---|---|---|
| Lanczos (Core Image), on the eye's scale | 26.2 / 0.964 | 35.1 / 0.987 | 28.1 / 0.944 | 20.8 / 0.885 | 30.0 / 0.953 | 23.2 / 0.815 |
| Lanczos, linear light | 24.7 / 0.965 | 33.8 / 0.983 | 27.5 / 0.940 | 20.5 / 0.890 | 29.2 / 0.946 | 22.9 / 0.811 |
| MetalFX spatial scaler | 27.1 / 0.974 | 37.4 / 0.993 | 28.8 / 0.954 | 20.8 / 0.894 | 31.1 / 0.965 | 23.2 / 0.824 |
| VideoToolbox low-latency super resolution (Apple's small model) | 26.2 / 0.947 | 27.4 / 0.966 | 25.6 / 0.934 | 21.2 / 0.857 | 26.5 / 0.927 | 22.2 / 0.809 |
| VideoToolbox super resolution | not tried: macOS has to download its model first | | | | | |

The averaging was done on the eye's scale, which favours enlarging on the same scale a little.

**Decision**: Lanczos on the eye's scale, and the step is called **Enlarge**, not "AI". Apple's small model is made for video calls: it is worse than Lanczos on most of these pictures and paints bright rims. MetalFX is a little better at 2 times (0.6 to 2.3 dB), hardly at 4 times, and next to each other the pictures look almost the same; it is no AI either, knows no transparency and leaves dotted edges. That is not worth a second way.

### Models that could be added later

The user decides. None is in the app. Sizes are those of the published files; converted for the Mac (Core ML, 16 bit) about half. Licences are those of the code repositories; before one is used, the terms of its weights and training pictures must be looked at as well.

| Model | For | Licence | Size | Note |
|---|---|---|---|---|
| Real-ESRGAN general x4v3 | enlarging | BSD 3-Clause | 5 MB | small and fast; makes up texture |
| Real-ESRGAN x4plus | enlarging | BSD 3-Clause | 67 MB | crisp; makes up texture, faces can change |
| SwinIR-M classical x4 | enlarging | Apache 2.0 | 68 MB | stays close to the truth, slow |
| Swin2SR real-world x4 | enlarging | Apache 2.0 | 48 MB | also cleans JPEG marks, slow |
| Apple's VideoToolbox super resolution | enlarging | part of macOS | unknown | only 4 times, up to 1,920 dots; macOS downloads it from Apple |
| BiRefNet lite | cutting out | MIT | 178 MB | finer edges than Vision |
| BiRefNet | cutting out | MIT | 444 MB | finest edges, hair |
| RMBG 2.0 | cutting out | its own, not for business use without a contract | 885 MB | not suitable |

Models that make up texture disagree with rule 7. They would have to be a choice of their own that says so.

## Recipes

A recipe is all steps with their settings, without the brush strokes, which belong to one picture. Turn, mirror, straighten and crop are its "place"; a recipe holds them only when asked, and otherwise each picture keeps its own.

Kept in `~/Library/Application Support/Novrin Studio/recipes.json`:

```json
{
  "format": "novrin-studio-recipes", "version": 1,
  "recipes": [{
    "id": "…", "name": "Shop",
    "steps": {
      "cut": {"isOn": true, "soft": 0.1, "pull": 0.1, "ground": "colour", "colour": "FFFFFF", "blur": 0.5, "picture": null},
      "tone": {"light": 0, "contrast": 0.1, "colour": 0, "warmth": 0, "noise": 0, "sharp": 0.2},
      "size": {"kind": "box", "times": 2, "side": 2048, "width": 2000, "height": 2000, "how": "margin", "margin": "FFFFFF", "dpi": 72},
      "frame": {"round": 0, "width": 0, "colour": "FFFFFF"},
      "mark": {"kind": "none", "text": "", "font": "plain", "colour": "FFFFFF", "picture": null, "size": 0.3, "strength": 0.6, "place": 8, "tilt": 0}
    },
    "place": null
  }]
}
```

- Every number is brought into its range when it is read. A missing field gets its standard. `version` goes up with every change.
- A file from a newer version is left alone: recipes can then be used in this run but are not saved, and the app says so. A damaged file is moved aside, never deleted, and as long as it lies there the app throws away none of its copied or pasted pictures.
- Pictures for backgrounds and watermarks are copied into the app's folder under their SHA-256, so a recipe keeps working when the file is moved. When one is missing, the export of that picture fails and says why.

## Limits

A file up to 200 MB. A picture and a result up to 200 million dots and 30,000 dots on a side. Up to 2,000 pictures in the window. 2,000 brush strokes for each picture. Only the first picture of a file with several is used; the app says so. A file that was not copied completely, or a PNG whose check numbers are wrong, is refused, because macOS would show it with missing or wrong parts without a word. Damage in the middle of a JPEG cannot be told.

At most three pictures are exported at a time, and together no more than 200 million dots, so 500 large pictures need no more memory than a few: 500 pictures of 24 million dots, cut out and made smaller, took 40 s and at most 0.8 GB on an M1 Max. A single picture of 200 million dots needs up to 4.6 GB. The window keeps a limited number of drawn pictures and masks.

## Names

A pattern with `{name}`, `{number}`, `{date}`, `{width}` and `{height}`. `/`, `:` and control characters become `-`, a name does not begin with a dot and has at most 200 bytes. Two pictures with the same name get a number behind it. Upper and lower case count as the same, as on the Mac's disk.

## Where the work lives

The list of open pictures with their steps and strokes is saved two seconds after a change into the app's folder. After a crash it is opened again. After a normal end it is gone; when something was changed and not exported, the app asks first, and can keep everything for the next time. A pasted picture counts as not exported even without steps, because there may be no other. Pictures that are not there at the next start (moved, changed, on a disk that is not connected or says nothing for 5 seconds) are named, kept with their steps, and looked for again at every start until the user has them forgotten. Pasted pictures and those that come from Photos or Mail have no file of their own; they are kept in the app's folder until then.

Pictures for backgrounds and watermarks that no recipe and no open picture uses are thrown away at the next start.

Only one copy of the app works at a time.

## The window

The list of pictures at the left, the picture in the middle, the tools at the right. A change goes to all picked pictures; brush strokes only to the one that is shown. Cropping pulls a frame over the straightened picture and can keep a shape; picked pictures of another shape get the largest part of it with that shape. While the brush is on, the upright original is shown and what is taken away is dark red. The middle shows at most 8,192 dots on a side; the export has all of them.

A recipe is first shown on up to six of the pictures it is meant for, before and after, and used only then. Before an export every new name is listed beside the old one with its measures. The size of a single file is that of a real one, made for this; for many it is worked out from up to three and called "about".

## Work beside the window

Files are read and written on threads of their own, one for each, because a server that does not answer would otherwise hold up everything. Calculating is done by three threads that are not Swift's. What is on the screen goes first. Each disk has a line of its own for reading previews. An export reads three pictures at a time and waits for a disk that does not answer until it is stopped. Everything long shows how far it is and can be stopped.

## Parts

`StudioCore` (no window, tested) and `NovrinStudio` (the app, on NovrinKit and NovrinUI).

## Later

- Choosing among several subjects; moving the subject to the middle with an even margin.
- Taking the old background's colour out of half-clear edges.
- Recipes as files to pass on. A project file.
- More than one page of a TIFF, moving pictures, RAW photos.
- HDR.
- A better model for enlarging or cutting out, if the user wants one.
- Windows and Linux.
