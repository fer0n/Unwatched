# UnwatchedStereoPipeline

Plays a `StereoPlaybackPlan` from `UnwatchedStereoCore`: YouTube's separate adaptive video
and AAC streams, read by byte range, decoded and handed to `AVSampleBufferVideoRenderer` /
`AVSampleBufferAudioRenderer` under one `AVSampleBufferRenderSynchronizer`. RealityKit shows the
video renderer through `VideoMaterial`; that part lives in the app's visionOS player.

**Why not AVPlayer:** YouTube's HLS variants are mono. The stereo layout exists only on the
separate DASH formats, and AVPlayer doesn't play DASH. So this package demuxes fMP4 and WebM
itself and marks each sample as frame-packed (`kCMFormatDescriptionExtension_ViewPackingKind`),
which is what makes visionOS show it in stereo.

- `DASHTrack` / `MP4*`: fMP4 with `sidx` (AV1, H.264, AAC). `WebMTrack`: WebM with Cues (VP9).
- `VideoToolboxDecoder`: H.264 and VP9 in hardware. VP9 needs the supplemental decoder
  (`VTRegisterSupplementalVideoDecoderIfAvailable`, visionOS 26.2). AV1 in hardware where the
  chip has a decoder (M3 and later).
- `AV1Decoder`: dav1d in software for AV1 on an M2 Vision Pro, converting to NV12 in bands on
  all cores. Capped at 4K60 by `StereoDecodeBudget.leanPipeline` (measured on the device:
  51 fps for YouTube's 8K VR180 with the copy), and VP9 wins a tie there. dav1d is built
  from VideoLAN's sources by `scripts/build-dav1d.sh` into a static xcframework that
  is committed next to `Package.swift`. dav1d is BSD-2-Clause: shipping it requires showing
  its licence (`dav1d.xcframework/COPYING`), which the app does on a page of its own
  under Settings → Licenses (visionOS only).
- `LeanStereoEngine`: decode and audio workers, presentation reordering (H.264 B-frames),
  seeking. `LeanStereoPlayer`: the `@MainActor` face the UI uses.
- `ImmersiveLayout` / `ProjectionMesh`: for VR180/360 the geometry comes from the WebM init
  segment (`ProjectionPrivate`, `mshp`). YouTube's VR180 mesh is warped (denser towards the
  centre), not plain half-equirectangular, so visionOS' own `HalfEquirectangular` projection
  would distort it. Render the mesh, don't swap in the system projection.

Limits: 8-bit SDR, full side-by-side or top-bottom packing, AAC only.

Tests run on macOS with `swift test`. The video fixtures are generated test patterns (256×288
top-bottom, 3 s); the `*-init.webm` files are only YouTube's init segments (headers and mesh, no
frames). The VideoToolbox AV1 test runs only on a Mac with an AV1 hardware decoder; VP9 tests
need the supplemental decoder.
