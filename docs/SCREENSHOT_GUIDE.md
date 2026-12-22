# Application screenshot capture guide

**Maintainer:** Amirali Yazdani

The source archive used for the 1.1.0 update did not include genuine screenshots of the running app. Capture these on macOS after launching the built application. Do not substitute the app icon, source mockups, or generated concept art for screenshots of implemented features.

## Capture set

Save the images in `docs/screenshots/` using these names:

| Filename | Capture | Suggested framing |
| --- | --- | --- |
| `01-workspace.png` | Main editor, inspector, toolbar, and output | Show a real sample program with syntax highlighting and the selected application/editor theme. |
| `02-debugger.png` | Paused execution | Show the `Paused · Line … · Process … · Processor …` banner, variables, watches, and breakpoint hit count. |
| `03-processes.png` | Processes tab | Include multiple simulated processes, state badges, and processor assignments. |
| `04-activity.png` | Activity tab | Include the processor lanes, workload metrics, and recent event list. |
| `05-settings.png` | Settings panel | Show application appearance, accent, and editor theme controls. |

Optional: record a short 10–20 second demonstration showing Compile → Run → breakpoint pause → Step Over → process/activity inspection. Export it as `docs/screenshots/demo.gif` or host a video and link it from the README.

## Capture commands

Build and launch the app on a Mac:

```sh
swift build -c release --product MultiPascalMac
chmod +x BuildMacApp.command
./BuildMacApp.command
open "Multi-Pascal Mac.app"
mkdir -p docs/screenshots
```

For an interactive region capture, focus the app window and run:

```sh
screencapture -i docs/screenshots/01-workspace.png
```

Repeat for each UI state. Use the same window size for the four workspace screenshots, hide unrelated windows, and use a realistic sample from `Samples/`. Avoid including personal file paths, notifications, or unrelated desktop content.

Before committing the screenshots, verify that each image is a capture of the actual current build and that text remains legible at the size it will appear in the README. Then add a README gallery, for example:

```markdown
![Multi-Pascal Mac workspace](docs/screenshots/01-workspace.png)
```
