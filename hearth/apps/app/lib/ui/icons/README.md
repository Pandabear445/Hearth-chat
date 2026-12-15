# Icons

Decision (M4 spec §4.4): the app uses **Material Icons**, which Flutter already bundles (`uses-material-design`),
through `CindrlyIcons` in `icons.dart`. Reasons: no new dependency and no generated font to keep in step for M4;
the shapes are close enough to the web's Lucide-style strokes at 20 px. Every screen names icons only through
`CindrlyIcons`, so converting the web's set (`public/js/util.js icons`) into an icon font later changes this one file.

The flame mark is the web client's own `boot-mark` SVG path, drawn with `svg_path.dart` (a small path-data reader for
the app's constant paths).
