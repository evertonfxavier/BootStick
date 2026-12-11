# Third-party notices

## Ventoy

BootStick is **based on [Ventoy](https://www.ventoy.net/)** by longpanda. Ventoy does the actual booting: BootStick writes
the Ventoy boot files onto a stick the way Ventoy's own installer does (which exists only for Windows and Linux).

- BootStick **does not include or copy Ventoy**. It downloads the official release from
  <https://github.com/ventoy/Ventoy/releases> when you use it, checks its SHA-256, and writes the three files it needs
  (`boot.img`, `core.img`, `ventoy.disk.img`) to the stick.
- Ventoy is free software under the **GNU General Public License, version 3**:
  <https://github.com/ventoy/Ventoy/blob/master/COPYING>. The files on a stick made by BootStick are Ventoy's, under that
  license.
- BootStick's own code is MIT. What it does was learned by reading Ventoy's open scripts and tools and written again in
  Swift.
- BootStick is not part of, affiliated with or endorsed by the Ventoy project.

## Fonts of the boot menu

The boot menu theme (`Resources/theme`) is drawn with two fonts, both under the **SIL Open Font License 1.1**. The font
files are in `assets/theme/fonts/` with their licenses, and the Inter bitmap font written to a stick
(`/ventoy/theme/fonts/Inter-SemiBold-26.pf2`) is a derivative of Inter, converted to GRUB's `.pf2` format.

| Font | Copyright | License text |
| --- | --- | --- |
| Inter | 2020 The Inter Project Authors (<https://github.com/rsms/inter>) | [OFL-Inter.txt](assets/theme/fonts/OFL-Inter.txt) |
| Montserrat | 2024 The Montserrat.Git Project Authors (<https://github.com/JulietaUla/Montserrat.git>) | [OFL-Montserrat.txt](assets/theme/fonts/OFL-Montserrat.txt) |

The icons and artwork of the theme are BootStick's own drawings (MIT); they contain no logo of any operating system.
