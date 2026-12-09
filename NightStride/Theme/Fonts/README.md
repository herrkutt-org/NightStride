# Bundled fonts

Both fonts are under the SIL Open Font License 1.1 (licence texts alongside), from github.com/google/fonts:

| Source path in google/fonts | Saved as |
| --- | --- |
| `ofl/cabin/Cabin[wdth,wght].ttf` | `Cabin-Variable.ttf` |
| `ofl/montserrat/Montserrat[wght].ttf` | `Montserrat-Variable.ttf` |
| `ofl/cabin/OFL.txt` | `OFL-Cabin.txt` |
| `ofl/montserrat/OFL.txt` | `OFL-Montserrat.txt` |

They are registered through `UIAppFonts` in `NightStride/Resources/Info.plist`.
If a font can't be found at runtime, `ThemeFont` falls back to the system font.
