# Forever chat characters

Native chat does **not** render modern emoji (😀 etc.). What shows is whatever glyph exists in the chat font, plus raid-mark tokens.

Message limit: **255 UTF-8 bytes** (accented letters / symbols can use more than one byte each).

Coverage checked against Forever client fonts (2026-09-19). Other players may see `?` / boxes if their font differs, or if the server filters a character.

---

## Always works

### ASCII (U+0020–007E)

```
 !"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\]^_`abcdefghijklmnopqrstuvwxyz{|}~
```

### Raid mark tokens (not Unicode — type these literally)

In chat these become the colored raid icons (same marks you put on mobs). Approximate look:

| Renders as | Color / shape | Type this | Also |
|------------|---------------|-----------|------|
| ![star](raid-marks/1-star.png) | yellow **star** | `{star}` | `{rt1}` |
| ![circle](raid-marks/2-circle.png) | orange **circle** | `{circle}` | `{rt2}` |
| ![diamond](raid-marks/3-diamond.png) | purple **diamond** | `{diamond}` | `{rt3}` |
| ![triangle](raid-marks/4-triangle.png) | green **triangle** | `{triangle}` | `{rt4}` |
| ![moon](raid-marks/5-moon.png) | white **moon** (crescent) | `{moon}` | `{rt5}` |
| ![square](raid-marks/6-square.png) | blue **square** | `{square}` | `{rt6}` |
| ![cross](raid-marks/7-cross.png) | red **cross / X** | `{cross}` or `{x}` | `{rt7}` |
| ![skull](raid-marks/8-skull.png) | white **skull** | `{skull}` | `{rt8}` |

Example: `{skull} on me` shows the skull icon, then the text ` on me`.

Icons in `docs/raid-marks/` are simple stand-ins for the in-game textures (`Interface\TargetingFrame\UI-RaidTargetingIcon_1` … `_8`).

---

## Default chat font — Friz Quadrata (`Fonts\FRIZQT__.TTF`)

132 characters beyond ASCII. **No** ♥ ☺ ←→ ♪ ♫ in this font.

### All Friz extras (one line)

```
¡¢£¤¥¦§¨©ª«¬®¯°±²³´µ¶·¸¹º»¼½¾¿ÀÁÂÃÄÅÆÇÈÉÊËÌÍÎÏÐÑÒÓÔÕÖ×ØÙÚÛÜÝÞßàáâãäåæçèéêëìíîïðñòóôõö÷øùúûüýþÿıŁłŒœŠšŸŽžΔΩμπ–—‘’“”†‡•…‰€™∂∆∏∑√∞∫≈≠≤≥

```

### Friz by code point

| Char | Code | Char | Code | Char | Code | Char | Code |
|------|------|------|------|------|------|------|------|
| ¡ | U+00A1 | ¢ | U+00A2 | £ | U+00A3 | ¤ | U+00A4 |
| ¥ | U+00A5 | ¦ | U+00A6 | § | U+00A7 | ¨ | U+00A8 |
| © | U+00A9 | ª | U+00AA | « | U+00AB | ¬ | U+00AC |
| ® | U+00AE | ¯ | U+00AF | ° | U+00B0 | ± | U+00B1 |
| ² | U+00B2 | ³ | U+00B3 | ´ | U+00B4 | µ | U+00B5 |
| ¶ | U+00B6 | · | U+00B7 | ¸ | U+00B8 | ¹ | U+00B9 |
| º | U+00BA | » | U+00BB | ¼ | U+00BC | ½ | U+00BD |
| ¾ | U+00BE | ¿ | U+00BF | À | U+00C0 | Á | U+00C1 |
| Â | U+00C2 | Ã | U+00C3 | Ä | U+00C4 | Å | U+00C5 |
| Æ | U+00C6 | Ç | U+00C7 | È | U+00C8 | É | U+00C9 |
| Ê | U+00CA | Ë | U+00CB | Ì | U+00CC | Í | U+00CD |
| Î | U+00CE | Ï | U+00CF | Ð | U+00D0 | Ñ | U+00D1 |
| Ò | U+00D2 | Ó | U+00D3 | Ô | U+00D4 | Õ | U+00D5 |
| Ö | U+00D6 | × | U+00D7 | Ø | U+00D8 | Ù | U+00D9 |
| Ú | U+00DA | Û | U+00DB | Ü | U+00DC | Ý | U+00DD |
| Þ | U+00DE | ß | U+00DF | à | U+00E0 | á | U+00E1 |
| â | U+00E2 | ã | U+00E3 | ä | U+00E4 | å | U+00E5 |
| æ | U+00E6 | ç | U+00E7 | è | U+00E8 | é | U+00E9 |
| ê | U+00EA | ë | U+00EB | ì | U+00EC | í | U+00ED |
| î | U+00EE | ï | U+00EF | ð | U+00F0 | ñ | U+00F1 |
| ò | U+00F2 | ó | U+00F3 | ô | U+00F4 | õ | U+00F5 |
| ö | U+00F6 | ÷ | U+00F7 | ø | U+00F8 | ù | U+00F9 |
| ú | U+00FA | û | U+00FB | ü | U+00FC | ý | U+00FD |
| þ | U+00FE | ÿ | U+00FF | ı | U+0131 | Ł | U+0141 |
| ł | U+0142 | Œ | U+0152 | œ | U+0153 | Š | U+0160 |
| š | U+0161 | Ÿ | U+0178 | Ž | U+017D | ž | U+017E |
| Δ | U+0394 | Ω | U+03A9 | μ | U+03BC | π | U+03C0 |
| – | U+2013 | — | U+2014 | ‘ | U+2018 | ’ | U+2019 |
| “ | U+201C | ” | U+201D | † | U+2020 | ‡ | U+2021 |
| • | U+2022 | … | U+2026 | ‰ | U+2030 | € | U+20AC |
| ™ | U+2122 | ∂ | U+2202 | ∆ | U+2206 | ∏ | U+220F |
| ∑ | U+2211 | √ | U+221A | ∞ | U+221E | ∫ | U+222B |
| ≈ | U+2248 | ≠ | U+2260 | ≤ | U+2264 | ≥ | U+2265 |

---

## Richer font — Arial Narrow (`Fonts\ARIALN.TTF`)

308 characters beyond ASCII. Chat may fall back to this for some messages. Includes hearts, card suits, music notes, arrows, smiley.

### All Arial extras (one line)

```
¡¢£¤¥¦§¨©ª«¬®¯°±²³´µ¶·¸¹º»¼½¾¿ÀÁÂÃÄÅÆÇÈÉÊËÌÍÎÏÐÑÒÓÔÕÖ×ØÙÚÛÜÝÞßàáâãäåæçèéêëìíîïðñòóôõö÷øùúûüýþÿĀāĂăĄąĆćĈĉĊċČčĎďĐđĒēĔĕĖėĘęĚěĜĝĞğĠġĢģĤĥĦħĨĩĪīĬĭĮįİıĲĳĴĵĶķĸĹĺĻļĽľĿŀŁłŃńŅņŇňŉŊŋŌōŎŏŐőŒœŔŕŖŗŘřŚśŜŝŞşŠšŢţŤťŦŧŨũŪūŬŭŮůŰűŲųŴŵŶŷŸŹźŻżŽžſΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡΣΤΥΦΧΨΩαβγδεζηθικλμνξοπρστυφχψω–—‘’“”†‡•…‰€™←↑→↓↔↕∂∆∏∑√∞∩∫≈≠≤≥☺♠♣♥♦♪♫

```

### Arial-only symbols (not in Friz)

```
← ↑ → ↓ ↔ ↕ ∩ ☺ ♠ ♣ ♥ ♦ ♪ ♫
```

(plus the wider Latin / Greek ranges present in Arial but not Friz)

### Arial by code point

| Char | Code | Char | Code | Char | Code | Char | Code |
|------|------|------|------|------|------|------|------|
| ¡ | U+00A1 | ¢ | U+00A2 | £ | U+00A3 | ¤ | U+00A4 |
| ¥ | U+00A5 | ¦ | U+00A6 | § | U+00A7 | ¨ | U+00A8 |
| © | U+00A9 | ª | U+00AA | « | U+00AB | ¬ | U+00AC |
| ® | U+00AE | ¯ | U+00AF | ° | U+00B0 | ± | U+00B1 |
| ² | U+00B2 | ³ | U+00B3 | ´ | U+00B4 | µ | U+00B5 |
| ¶ | U+00B6 | · | U+00B7 | ¸ | U+00B8 | ¹ | U+00B9 |
| º | U+00BA | » | U+00BB | ¼ | U+00BC | ½ | U+00BD |
| ¾ | U+00BE | ¿ | U+00BF | À | U+00C0 | Á | U+00C1 |
| Â | U+00C2 | Ã | U+00C3 | Ä | U+00C4 | Å | U+00C5 |
| Æ | U+00C6 | Ç | U+00C7 | È | U+00C8 | É | U+00C9 |
| Ê | U+00CA | Ë | U+00CB | Ì | U+00CC | Í | U+00CD |
| Î | U+00CE | Ï | U+00CF | Ð | U+00D0 | Ñ | U+00D1 |
| Ò | U+00D2 | Ó | U+00D3 | Ô | U+00D4 | Õ | U+00D5 |
| Ö | U+00D6 | × | U+00D7 | Ø | U+00D8 | Ù | U+00D9 |
| Ú | U+00DA | Û | U+00DB | Ü | U+00DC | Ý | U+00DD |
| Þ | U+00DE | ß | U+00DF | à | U+00E0 | á | U+00E1 |
| â | U+00E2 | ã | U+00E3 | ä | U+00E4 | å | U+00E5 |
| æ | U+00E6 | ç | U+00E7 | è | U+00E8 | é | U+00E9 |
| ê | U+00EA | ë | U+00EB | ì | U+00EC | í | U+00ED |
| î | U+00EE | ï | U+00EF | ð | U+00F0 | ñ | U+00F1 |
| ò | U+00F2 | ó | U+00F3 | ô | U+00F4 | õ | U+00F5 |
| ö | U+00F6 | ÷ | U+00F7 | ø | U+00F8 | ù | U+00F9 |
| ú | U+00FA | û | U+00FB | ü | U+00FC | ý | U+00FD |
| þ | U+00FE | ÿ | U+00FF | Ā | U+0100 | ā | U+0101 |
| Ă | U+0102 | ă | U+0103 | Ą | U+0104 | ą | U+0105 |
| Ć | U+0106 | ć | U+0107 | Ĉ | U+0108 | ĉ | U+0109 |
| Ċ | U+010A | ċ | U+010B | Č | U+010C | č | U+010D |
| Ď | U+010E | ď | U+010F | Đ | U+0110 | đ | U+0111 |
| Ē | U+0112 | ē | U+0113 | Ĕ | U+0114 | ĕ | U+0115 |
| Ė | U+0116 | ė | U+0117 | Ę | U+0118 | ę | U+0119 |
| Ě | U+011A | ě | U+011B | Ĝ | U+011C | ĝ | U+011D |
| Ğ | U+011E | ğ | U+011F | Ġ | U+0120 | ġ | U+0121 |
| Ģ | U+0122 | ģ | U+0123 | Ĥ | U+0124 | ĥ | U+0125 |
| Ħ | U+0126 | ħ | U+0127 | Ĩ | U+0128 | ĩ | U+0129 |
| Ī | U+012A | ī | U+012B | Ĭ | U+012C | ĭ | U+012D |
| Į | U+012E | į | U+012F | İ | U+0130 | ı | U+0131 |
| Ĳ | U+0132 | ĳ | U+0133 | Ĵ | U+0134 | ĵ | U+0135 |
| Ķ | U+0136 | ķ | U+0137 | ĸ | U+0138 | Ĺ | U+0139 |
| ĺ | U+013A | Ļ | U+013B | ļ | U+013C | Ľ | U+013D |
| ľ | U+013E | Ŀ | U+013F | ŀ | U+0140 | Ł | U+0141 |
| ł | U+0142 | Ń | U+0143 | ń | U+0144 | Ņ | U+0145 |
| ņ | U+0146 | Ň | U+0147 | ň | U+0148 | ŉ | U+0149 |
| Ŋ | U+014A | ŋ | U+014B | Ō | U+014C | ō | U+014D |
| Ŏ | U+014E | ŏ | U+014F | Ő | U+0150 | ő | U+0151 |
| Œ | U+0152 | œ | U+0153 | Ŕ | U+0154 | ŕ | U+0155 |
| Ŗ | U+0156 | ŗ | U+0157 | Ř | U+0158 | ř | U+0159 |
| Ś | U+015A | ś | U+015B | Ŝ | U+015C | ŝ | U+015D |
| Ş | U+015E | ş | U+015F | Š | U+0160 | š | U+0161 |
| Ţ | U+0162 | ţ | U+0163 | Ť | U+0164 | ť | U+0165 |
| Ŧ | U+0166 | ŧ | U+0167 | Ũ | U+0168 | ũ | U+0169 |
| Ū | U+016A | ū | U+016B | Ŭ | U+016C | ŭ | U+016D |
| Ů | U+016E | ů | U+016F | Ű | U+0170 | ű | U+0171 |
| Ų | U+0172 | ų | U+0173 | Ŵ | U+0174 | ŵ | U+0175 |
| Ŷ | U+0176 | ŷ | U+0177 | Ÿ | U+0178 | Ź | U+0179 |
| ź | U+017A | Ż | U+017B | ż | U+017C | Ž | U+017D |
| ž | U+017E | ſ | U+017F | Α | U+0391 | Β | U+0392 |
| Γ | U+0393 | Δ | U+0394 | Ε | U+0395 | Ζ | U+0396 |
| Η | U+0397 | Θ | U+0398 | Ι | U+0399 | Κ | U+039A |
| Λ | U+039B | Μ | U+039C | Ν | U+039D | Ξ | U+039E |
| Ο | U+039F | Π | U+03A0 | Ρ | U+03A1 | Σ | U+03A3 |
| Τ | U+03A4 | Υ | U+03A5 | Φ | U+03A6 | Χ | U+03A7 |
| Ψ | U+03A8 | Ω | U+03A9 | α | U+03B1 | β | U+03B2 |
| γ | U+03B3 | δ | U+03B4 | ε | U+03B5 | ζ | U+03B6 |
| η | U+03B7 | θ | U+03B8 | ι | U+03B9 | κ | U+03BA |
| λ | U+03BB | μ | U+03BC | ν | U+03BD | ξ | U+03BE |
| ο | U+03BF | π | U+03C0 | ρ | U+03C1 | σ | U+03C3 |
| τ | U+03C4 | υ | U+03C5 | φ | U+03C6 | χ | U+03C7 |
| ψ | U+03C8 | ω | U+03C9 | – | U+2013 | — | U+2014 |
| ‘ | U+2018 | ’ | U+2019 | “ | U+201C | ” | U+201D |
| † | U+2020 | ‡ | U+2021 | • | U+2022 | … | U+2026 |
| ‰ | U+2030 | € | U+20AC | ™ | U+2122 | ← | U+2190 |
| ↑ | U+2191 | → | U+2192 | ↓ | U+2193 | ↔ | U+2194 |
| ↕ | U+2195 | ∂ | U+2202 | ∆ | U+2206 | ∏ | U+220F |
| ∑ | U+2211 | √ | U+221A | ∞ | U+221E | ∩ | U+2229 |
| ∫ | U+222B | ≈ | U+2248 | ≠ | U+2260 | ≤ | U+2264 |
| ≥ | U+2265 | ☺ | U+263A | ♠ | U+2660 | ♣ | U+2663 |
| ♥ | U+2665 | ♦ | U+2666 | ♪ | U+266A | ♫ | U+266B |

---

## Does not work natively

- Modern emoji / emoji ZWJ sequences (😀 🔥 ❤️ etc.)
- Most symbols outside the font tables above
- Relying on Windows emoji panel / phone emoji paste

Addon texture/shortcode emoji packs can *display* emoji locally; they are not real Unicode in chat for everyone else.

---

## Notes

- Typing `U+2665` as text does nothing — paste/insert the actual character `♥`.
- Windows Alt codes (CP1252), e.g. Alt+0169 → `©`, only help for characters the font actually has.