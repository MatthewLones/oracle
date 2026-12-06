# LeatherBook

A rigged, realistic leather book for iOS 18+ (RealityKit + SwiftUI) with a name that is stamped into the
leather at runtime, plus a pinch-to-open transition that hands off to a 2D page.

## What's inside

| Path | What it is |
|---|---|
| `Sources/LeatherBook/BookScene.swift` | Loads the book, builds the engraved leather material, lighting, camera, spring-driven open/close, haptics |
| `Sources/LeatherBook/NameEngraver.swift` | Text raster (CoreText, bundled Cinzel) + image I/O around the engraving core |
| `Sources/LeatherBook/EngraverCore.swift` | Pure-Swift engraving maths. Port of `scripts/engrave.py`, verified pixel-for-pixel against it |
| `Sources/LeatherBook/BookViews.swift` | `BookExperienceView` (3D + gestures + 2D hand-off), `PageView`, `BookCustomizerView` |
| `Sources/LeatherBook/Resources/Books/<variant>/` | Lean app USDZ (mesh, rig, `Open` clip) + base cover maps used by the engraver |
| `Sources/LeatherBook/Resources/Shared/` | `BookSpec.json`, Cinzel font (OFL), paper texture, `StudyEnvironment.exr` |
| `Example/LeatherBookDemoApp.swift` | A complete demo app file |

## Run it

1. Xcode 16+ → File → New → Project → iOS App (SwiftUI). Deployment target iOS 18.
2. File → Add Package Dependencies… → Add Local… → pick this `LeatherBook` folder → add the library to the app target.
3. Delete the template's `ContentView.swift` and `…App.swift`; add `Example/LeatherBookDemoApp.swift` to the target.
4. Run on a device (the simulator works but is slow with RealityKit).

Tip: the engraver is plain Swift loops. In a Debug build it runs unoptimised (a few hundred ms per keystroke,
still debounced). In Release it takes about 10–30 ms on a modern iPhone. If you want Debug to be fast too, set
the package's optimisation level for Debug in your scheme, or build Release.

## How the name looks "ingrained"

The name is not a decal. `NameEngraver` rewrites the cover's own albedo, normal, roughness and metallic
atlases (2560 x 1672) inside the name plate:

- **Impression:** a 0.4 mm deep height field with a soft shoulder, turned into normals in physical units.
- **Grain:** flattened by 85% inside the impression, because leather compresses under a hot die.
- **Pressed leather:** darker and glossier where it was pressed (burnished).
- **Foil:** only in the core of each stroke, breaking up slightly in the grain pores. It is metallic and
  smooth, with a leather shoulder visible around it.

Finishes: `.gold`, `.silver`, `.blind` (blind is a deboss with no foil). Any finish works on any leather.

## Rig and animation

The skeleton `BookRig` has two chains:
- `Root → J1 → J2 → J3 → Cover`: a four-segment hinge, so the joint leather bends instead of folding like a door.
- `Root → Leaf1 → Leaf2 → Leaf3`: the title page lifts as the cover passes and then settles.

The clip `Open` is 60 frames at 30 fps. Frame 0 is closed, frame 60 is open on the title page.
`BookScene` keeps it paused and scrubs it: `progress` 0…0.65 opens the cover while the camera dives, then
0.65…1 squares the camera onto the page. At progress 1 the page fills the screen exactly, and the 2D
`PageView` draws the same paper texture, so the cross-fade is invisible.

## Tuning

- `scene.environmentIntensityExponent`: brightness of the environment lighting (the image-based light).
- If highlights land on the wrong side, change the angle of `ibl.orientation` in `setUpStage()` (0 or π).
  This is the one thing I could not check without a device.
- Key light: `setUpStage()` → `key.light.intensity` and `key.look(...)`.
- Spring feel: `tick()` → `w` (higher is snappier).
- Engraving depth, shoulder and so on: `BookSpec.json`. Keep it in sync with `scripts/engrave.py` if you
  re-bake previews.

## Regenerating assets (Blender)

See `../scripts/`. Everything is procedural and runs headless (`pip install bpy usd-core numpy pillow scipy`):

```
python3 scripts/textures.py                  # four leathers + paper/edges
python3 scripts/engrave.py "Your Name"       # bake a default name into the preview maps
python3 scripts/build_book.py navy_croc --export --render hero,name,open
python3 scripts/build_book.py navy_croc --app      # lean USDZ for the app
```
