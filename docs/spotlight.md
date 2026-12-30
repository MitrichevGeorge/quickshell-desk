# Spotlight

Press Alt+Space to open Spotlight. Tab changes sections, Alt+Up recalls recent queries and Esc closes the panel.

## Web addresses

In All and Web, Enter opens HTTP or HTTPS links, domain names, IP addresses, and localhost in a new Zen tab or the default browser. Down then Enter creates a QR for that address instead. For ordinary queries, select Google, Yandex or DuckDuckGo.

An explicit scheme wins. Plain domains use HTTPS. IPs, local names and addresses with a port use HTTP by default, except port 443. Use square brackets around an IPv6 address when specifying a port. Use an explicit protocol to override the default.

## QR generator

Choose QR generator under Actions or type qr and press Enter. To prefill the editor, type qr followed by a space and your text. Use Ctrl+L to select the text and Ctrl+V to paste. Choose the colors, shape, background and export size. The checkerboard previews transparency and is omitted from the export. Place transparent codes on light backgrounds.

- Ctrl+Enter copies a PNG image.
- Ctrl+Shift+Enter copies a vector SVG image.
- Right-click Copy SVG for the SVG source as text.
- The circular arrow restores the default style and keeps your named themes. Esc from the main screen clears the content and closes the generator.

### Custom themes

Press Ctrl+E or click Edit next to Theme. Pick Start, Middle, End or Paper and use the color square and hue strip, or enter a six-digit hex color. Selecting Paper turns off transparency so you can see your choice. Drag the arrow or slider, or enter a clockwise angle in degrees. Zero points right. Hold Shift while dragging the arrow to snap to 45° steps. The button next to the angle reverses the gradient.

Esc or the back arrow applies the colors as Custom. Undo restores the palette you opened. Enter a name and press Ctrl+S or Save to keep a named copy. Edit a saved theme and choose Update to replace it, enter a different name to save a copy, or click the trash button twice to remove it. Scroll the theme row or use its arrows to find more palettes.

Colors, paper and angle belong to the theme. Shape, export size and transparency stay selected when you switch themes. The generator restores these settings and the last palette, including an unnamed custom gradient, from qr-style.json in the QuickShell state directory. QR content is excluded. Low contrast triggers a warning and leaves the colors as chosen.

The 1,663-byte UTF-8 limit uses QR error correction level Q. Generation is local and uses qrencode, librsvg, PyGObject, cairo and wl-clipboard. The general-purpose generator copies to the normal clipboard, where history tools can retain the result. For Wi-Fi passwords use the dedicated Wi-Fi sharing panel instead.
