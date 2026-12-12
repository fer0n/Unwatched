# UnwatchedSpatial

What the visionOS player needs to show a 3D video, on top of `UnwatchedStereoCore` (what to
play) and `UnwatchedStereoPipeline` (playing it). The app links this package on every
platform; everything but `SpatialAvailability` is visionOS-only.

- `SpatialAvailability`: whether a video is 3D, from its raw VISIONOS player response: `.stereo`
  (frame-packed, on a flat surface) or `.immersive` (VR180, 360°, mono or 3D).
- `SpatialPlayback`: one video's playback. Picks the best stream within the device's decode
  budget and falls back to the next codec at the same position. The app's
  `SpatialPlayerBackend` drives it like any other engine and calls `forwardPlayerState()`
  from its tick.
- `StereoVideoSurface`: the RealityKit surface in the window, seen through a portal the size of
  the view (`PortalShapeAnimation` follows its size and corners frame by frame). Behind it either
  a flat `VideoMaterial` plane with `preferredViewingMode = .stereo`, or the stream's projection
  mesh (`ProjectionMeshEntity`) 3 m around the window. Covered in black
  (`StereoPresentationGate`) until RealityKit reports the stereo mode (for packed streams), the
  first samples are in and a flat surface has the eye's aspect ratio. Otherwise the packed double
  picture flashes in both eyes at the start. The renderer has to be bound before the pipeline
  delivers samples, so the surface is never hidden, only covered. After 30 s it gives up
  (`onPresentationTimeout`).
- `SpatialImmersiveSurface`: the projection mesh 20 m around the viewer, for the app's immersive
  space, in its own coordinates (level, facing the system's front, which the app anchors the sound
  to and recentering moves), with a black sphere inside as the cover. One renderer feeds one
  surface: the window shows black while the space is open
  (`SpatialPlaybackSurface(isShownImmersive:)`).
  AVFoundation throws when a `VideoMaterial` takes a renderer that has already been fed, so every
  surface claims its renderer first (`LeanStereoPlayer.claimVideoRenderer`): at the switch
  between window and space the pipeline puts in a fresh renderer and feeds it from where it was.

`swift test` runs on macOS and covers the availability check and the cover's state machine.
Whether the cover hides the start in both eyes can only be checked on a Vision Pro.
