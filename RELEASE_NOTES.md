# Basic Fan 1.2.0

- The plugged-in RPM is now a minimum instead of a fixed speed. The fans speed up above 70°C and reach full speed by 95°C, using the hotter of the CPU and GPU averages.
- Manual mode turns itself off and returns control to macOS when the Mac stays at 95°C. It stays off until you apply it again.
- If the temperature cannot be read, both modes return control to macOS.
- Your saved RPM carries over as the minimum.

Quit Basic Fan before opening the package; the app and helper must be updated together.

346 automated checks passed. On a 16-inch M1 Max MacBook Pro, the minimum and the speed-up at 70°C were confirmed on the real fans. Full speed at 95°C and Manual turning itself off have only been tested in simulation.

The app remains ad-hoc signed and the installer unsigned and not notarized.
