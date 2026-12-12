# UnwatchedSpatial

What the visionOS player needs to show a 3D video, on top of `UnwatchedStereoCore` (what to
play) and `UnwatchedStereoPipeline` (playing it). The app links this package on every
platform; everything but `SpatialAvailability` is visionOS-only.

- `SpatialAvailability`: whether a video is 3D, from its raw VISIONOS player response. VR180
  and 360° count as `.none` for now, until the player shows them in a portal.
- `SpatialPlayback`: one video's playback. Picks the best stream within the device's decode
  budget and falls back to the next codec at the same position. The app's
  `SpatialPlayerBackend` drives it like any other engine and calls `forwardPlayerState()`
  from its tick.
- `StereoVideoSurface`: the RealityKit surface. `VideoMaterial` on a plane with
  `preferredViewingMode = .stereo`, covered in black (`StereoPresentationGate`) until
  RealityKit reports the stereo mode, the first samples are in and the surface has the eye's
  aspect ratio. Otherwise the packed double picture flashes in both eyes at the start. The
  renderer has to be bound before the pipeline delivers samples, so the surface is never
  hidden, only covered. After 30 s without stereo it gives up (`onPresentationTimeout`).

`swift test` runs on macOS and covers the availability check and the cover's state machine.
Whether the cover hides the start in both eyes can only be checked on a Vision Pro.
