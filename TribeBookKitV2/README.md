# Tribe Book Kit v2 — sculpted matte leather

Updated articulated asset, texture-generation code, native SwiftUI/RealityKit transition starter, and software-rendered previews. **This replaces v1.** The generated visual reference in `Reference/visual_target_leather.png` remains the aesthetic target, not the actual mesh.

## Install into the existing Swift project

1. Add `Assets/TribeBook.usdz` and `Assets/sample_portrait.jpg` to Copy Bundle Resources; add `Swift/TribeBook.swift` to the target. Only one model with the base name TribeBook should exist in the app bundle.
2. Add `Assets/TribeStudio.skybox` to Xcode as a **folder reference**, selecting target membership. Xcode should compile its equirectangular HDR into a RealityKit environment resource called `TribeStudio`. The fallback is the built-in three-light rig if the resource is missing. Validate orientation, brightness, and import on iOS. The light rig is not baked into the mesh.
3. Present `TribeBookDemo()` on a debug screen to check orbit, open, swipe back/cancel, close, and runtime portrait/name customization. Assumed deployment target iOS 18+. Verify SDK types and import in Xcode first.
4. Supply the real profile data and existing native profile content:

```swift
TribeBookStage(person: .init(
    id: friend.id.uuidString,
    name: friend.displayName,
    photo: portraitUIImage,
    coverColor: UIColor(red: 0.79, green: 0.74, blue: 0.67, alpha: 1),
    photoRevision: friend.photoVersion
)) {
    ExistingFriendProfileView(friend: friend)
}
```

Adapt the sample properties to the existing data model. `autoOpen: true` starts opening after the model loads. The sample closes back to its own resting 3D view; the library cell transition and app navigation must be integrated in the real project.

## Asset and materials

- 8,224 triangles, 5 mesh parts. Front cover is a watertight mesh with a real 2.25 mm recessed portrait well, a 96-segment circular lip, rounded corners and approximately 6.5 mm cover bevel. Default is a warm stone/taupe matte color; runtime color is configurable. Approximate dimensions 21 x 27.4 x 7.1 cm, local coordinates in metres.
- `TribeBook.usdz`: portable USDZ package containing the model and example maps. `TribeBook.usda` and adjacent PNG maps: editable USD fallback. `TribeBook.glb`: alternative model for 3D editors, preserves named hierarchy and normal maps. GLB round-trip and USDZ ZIP structure checked, not validated by Apple importer or OpenUSD.
- `cover_example.png`: reference albedo with sample portrait and faint tint in the engraving. `cover_normal.png`: example tangent-space normal map for the name and leather. `leather_normal.png`: shared low-amplitude grain normal map for back/spine. `page_edges.png`: cream page layers. Roughness 0.76, metallic 0. No baked realistic lighting on the cover.
- `TribeStudio.skybox/studio.hdr`: synthetic broad studio lights in an equirectangular HDR, generated for image-based lighting. Use as a starting rig, tune in RealityKit. `TribeCoverTexture.make` creates personalized albedo. `makeNormal` renders a grayscale name mask, smooths and depresses it in a height field, and combines with fine leather grain to generate a new tangent-space normal map. The portrait gets flat normal-map shading; its physical inset comes from the mesh itself. Engraving is **shading-based, not actual engraved geometry**; this is intentional to support arbitrary names. Normal map math runs in a detached task; only once per identity/name/appearance change, never during animation. The runtime-generated noise is not pixel-identical to the offline Python texture. Confirm vertical orientation and normal-map green channel in RealityKit, then tune depth/contrast on device.
- No wraparound elastic strap in this version. A rigid one would intersect the swinging cover. Add a separately animated strap only if it serves the design. Interior intentionally plain; no page flipping or readable 3D text.

Hierarchy (do not flatten):

```
TribeBook
├── BackCover
├── PageBlock
├── Spine
└── FrontHinge  (pivot x=-0.097 m, z=0.022 m, rotation about -Y)
    ├── FrontCover  (recessed photo; UV-mapped name and leather)
    └── InsideCover
```

## Motion

Single scalar progress 0–1 drives the book and the native screen. Closed: drag horizontal yaw through 360°, vertical tilt bounded to ±1.15 rad. Tap aligns to front over the first 30% of progress, begins opening at 13%, then advances toward the viewer (5.5 cm closer to the camera + up to 11% scale) while the screen begins moving in at 22%. The book and its render layer fade from progress 38–86%, leaving only the ordinary profile by completion. Open approximately 580 ms, close 460 ms. Swipe back scrubs the same shared timeline; partial swipes can be cancelled. Haptic at close and Reduce Motion are included. No separate NavigationStack push should destroy the book while closing. `Assets/motion_preview.gif` is an offline simulation of the actual GLB with a Pillow stand-in for the profile UI, not a recording of SwiftUI or RealityKit. The app will look and time differently until tested on a device. `preview_closed.png`, `preview_orbit.png`, `preview_open.png`, `preview_front.png` are actual model software renders, with approximated soft lighting and silhouette shadows, not AI concept art or iOS screenshots.

## Performance / library integration

One live renderer for selected friend only. Lazy SwiftUI cells display cached personalized thumbnail images. Use a cache keyed by friend ID, name, color, photo version, and material version. Make and cache images asynchronously, then start the transition after the corresponding live asset is ready. Match the selected cell's position/size and pose before promoting it. On close, reverse into that cell, restore thumbnail, release or suspend renderer. The starter does not implement the production library, thumbnail cache, cell-to-screen matching, preloading, or actual frame-on-demand rendering. Do not equate hiding ARView with GPU suspension. The two 768×1024 personalized textures are ~6 MiB total raw RGBA before mipmaps. Limit the texture cache, downsample input portraits, and measure actual memory/GPU usage. Target 60 fps on oldest supported iPhone; 120 Hz where practical. No performance claims without benchmarks.

## Codex integration brief

Integrate v2 into the existing Tribe Swift codebase. First validate USDZ import and Swift compilation; test whether the HDR `.skybox` loads and preserves the portrait/name normal maps. If needed, import GLB into Blender and re-export USDZ without flattening the named hinge. Retain actual recessed geometry and dynamic stamped name normal map. Use the matte-leather reference as north star. Verify the normal map is in tangent space, photo/name UV orientation matches, and lighting responds as the book orbits. Tune material roughness, studio exposure, subtle grain, and tone to match the actual app background. Preserve the single interruptible progress value, forward approach and fade, and native profile drawer. Implement the lazy friends library with cached stills, single live renderer, preloading and matched cell transition. Respect accessibility, dark mode, safe areas, long names, and horizontal/vertical gesture conflict. Test on hardware. Do not rewrite unrelated screens or claim production readiness until verified.

## Reproducibility and verification

`Tools/build_book.py`: Python 3, numpy, scipy, Pillow, trimesh, rebuilds model and maps. `Tools/preview.py`: CPU renderer from exported GLB (with mapped normals). `Tools/motion_preview.py`: offline GIF using the same progress formulas. A system serif font is used for previews; no fonts bundled. The HDR resource is included as a generated asset. Sample portrait cropped from generated visual concept, not a real profile. Actual Swift syntax parse passed via Linux `swiftc -frontend -parse`. GLB normals were explicitly exported; front mesh watertight/winding verified after import. USDZ ZIP integrity, storage and 64-byte member offsets checked. No Apple SDK typecheck, Xcode build, simulator, RealityKit render, USD parser, or iPhone testing available. This is an engineering/art iteration, not final production quality. Validate on device and refine the remaining aesthetic difference from the reference; the seam between spine and cover is simplified. RealityKit API documentation: https://developer.apple.com/documentation/realitykit/physicallybasedmaterial/normal-swift.property and https://developer.apple.com/documentation/realitykit/environmentresource
