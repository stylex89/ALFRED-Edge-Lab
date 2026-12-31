# ALFRED Edge Lab for Mac

**v0.2.0 · Apple Silicon · macOS 14 or later**

ALFRED Edge Lab reads Sony DualSense Edge stick positions over USB. Use it to check how the sticks settle, compare response curves and plan settings to try in a game. The interface is in German. The labels below match the app.

## Build and test

Install Xcode with Swift 5.9 or later and Swift Package Manager (SwiftPM). The JavaScript reference tests and Swift parity tests require Node.js 18 or later on your PATH. Run these commands from the project root.

```sh
node --test
swift test
Tools/BuildMac.sh
```

The tests use synthetic inputs. The build script creates an ad hoc signed app at `dist/ALFRED Edge Lab.app` and a ZIP in `dist/`. The app is not notarized. It runs without Node.js.

## Console video without USB

Keep your controller connected to the console. Stand still in a training area, hold the right stick fully sideways, maintain the same zoom and capture at least four steady rotations without cuts. Try a 15-second MP4. Copy it to the Mac and select **PS5-Clip**. Select the same optic, then open the video. The app estimates turning speed from recurring scenery. Symmetric scenery can produce an incorrect period. Verify in another location. Supply the actual sensitivity or multiplier from the recording before comparing a slower or faster setting.

## First measurement

1. Open the app in **Simulation** to try the workflow with generated examples. This mode leaves USB devices untouched.
2. For a real measurement, connect one DualSense Edge with a USB data cable, choose **USB** and wait for live stick readings. If needed, check the cable and select **Erneut suchen** to scan again. See the [USB guide](USB.md).
3. In **Stickmonitor**, put the controller down and run **Ruhetest** for 10 or 30 seconds. Check the center offset, noise and brief peaks. For a deadzone estimate, run **Kompletttest**. Let both sticks rest, release each from eight directions, move slowly to each axis limit and back, then trace the outer rim.
4. Repeat with the same controller and active profile. Review quality warnings before trying a value in the game. **Verlauf** keeps recent runs separately for each source during the session. Use **JSON sichern** to export a result. See [measurements and quality checks](METRICS.md).

## Explore the other tabs

| Tab | What to try |
| --- | --- |
| [Kalibrierung](CALIBRATION.md) | Select a valid full test. Compare the incoming point with a preview that corrects the center and scales each direction independently. Adjust the response at half travel. |
| [Sticktempo](SPEED.md) | Move each stick outward and release it three times. Compare travel times between 10% and 80% radius. A fast return may have too few samples to measure. |
| [CoD-Werte](GAME.md) | Enter game settings in **Spiel & Sticks** and multipliers in **ADS & Zoom**. Choose **PS5-Clip** to estimate horizontal turning speed from a local video. The **Stoppuhr** tab is optional. Review the **Werteblatt** and try one change at a time. |
| [Zieltest](AIM.md) | Use the right stick to compare the baseline with 10% slower and faster responses on local targets. Simulation previews the targets without scoring. |

## Limits

The app leaves controller calibration, firmware, onboard profiles and game settings unchanged. You can save menu values on the Mac and enter them in the game yourself. The active controller profile can filter movement before the Mac receives it. USB report intervals cannot establish sensor frequency or end-to-end game latency. The response models and manual timing estimates are starting points for comparison. Confirm their effect in the actual game.
