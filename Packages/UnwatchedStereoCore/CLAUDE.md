# UnwatchedStereoCore

Decides what to play for a 3D, VR180 or 360° video, from YouTube's raw player response
(VISIONOS InnerTube client). No platform code: it builds and tests on macOS with `swift test`.

- `StereoStreamCatalog` parses the response. Unlike `PlayerInfo` it keeps `stereoLayout`,
  `projectionType`, `initRange` and `indexRange`. Media URLs are accepted only as https on
  `googlevideo.com`.
- `StereoPlaybackPlan` picks one video and one AAC audio stream per codec, best first.
  `.frameCompatible` is frame-packed 3D on a flat surface, `.immersive` is VR180/360.
- `StereoDecodeBudget` caps codecs a device can't decode in real time and breaks ties
  (hardware before software). The pipeline provides the device's budget.
- `StereoPlaybackSession` drives an engine through the plans and falls back to the next codec
  at the same position when loading, decoding or seeking fails.

## What YouTube delivers (probed 2026-12-06)

- Frame-packed 3D: `RECTANGULAR` with `STEREO_LAYOUT_TOP_BOTTOM`/`LEFT_RIGHT`, in AV1, VP9
  and H.264 (H.264 often only at low resolution, so automatic selection never picks it).
- VR180 and 360°: `projectionType: MESH` without `stereoLayout`. Whether it's stereo and the
  mesh itself are only in the WebM init segment, so a mesh plan carries the smallest WebM
  rendition as `projectionSource`. 3D-360 sometimes comes as plain
  `EQUIRECTANGULAR_THREED_TOP_BOTTOM`.
- No HEVC/MV-HEVC: spatial iPhone uploads come back frame-packed.

Fixtures are trimmed live responses with the URLs replaced; never commit real stream URLs,
visitor data or session data.
