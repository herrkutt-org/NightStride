# Bundled fonts

Drop these files here (SIL Open Font License, from github.com/google/fonts):

| Source path in google/fonts | Save as |
| --- | --- |
| `ofl/cabin/Cabin[wdth,wght].ttf` | `Cabin-VariableFont_wdth,wght.ttf` |
| `ofl/montserrat/Montserrat[wght].ttf` | `Montserrat-VariableFont_wght.ttf` |
| `ofl/cabin/OFL.txt` | `OFL-Cabin.txt` |
| `ofl/montserrat/OFL.txt` | `OFL-Montserrat.txt` |

Then add both `.ttf` file names to `UIAppFonts` in `NightStride/Resources/Info.plist`.
Until the files exist, `ThemeFont` falls back to the system font.
