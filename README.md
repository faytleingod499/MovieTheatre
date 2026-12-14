# Movie Theatre

A big white drive-in screen you can put anywhere, including out on the lake, with YouTube on it.

This mod was coded with AI.

## How to use
1. Press **M** or click the clapperboard button (drag it to move it).
2. **Place a screen**: it follows your mouse over the ground and the water. Left/Right or the mouse wheel turns it, +/- resizes it, click or Enter places it, right click or Esc cancels.
3. Paste a YouTube link and press **Play**. Pause, skip 30 seconds and Stop are under it.

**Tune in:** the menu lists every screen that's up (who owns it, what's on, how far away). Other players' screens only appear when you tune in to them, so they never block each other. Press **Close** to stop watching. The sound plays the same everywhere, like a drive-in's car radio. Tick **Mute other sounds** to silence the game while you watch.

Only the player who placed a screen controls it. Everyone who wants to watch needs the mod and the helpers.
Volume (0% to 200%) and "Mute other sounds" are your own settings.

## What it downloads, and what it connects to
The first time the game starts with the mod, it fetches these in the background from their makers' GitHub
releases (about 250 MB to download, more once unpacked), checks each against its published SHA-256, and keeps them in
`%APPDATA%\Godot\app_userdata\webfishing_2_newver\movietheatre`:

- [yt-dlp](https://github.com/yt-dlp/yt-dlp)
- [Deno](https://github.com/denoland/deno) (yt-dlp needs it for YouTube)
- [ffmpeg](https://github.com/BtbN/FFmpeg-Builds) (LGPL build)

While a film runs, your PC connects to YouTube itself. When someone else plays a video on their screen near you,
your PC loads it too; untick **Show films** if you don't want that. Only the video's ID is shared between players.

## Limits
- Windows only.
- 640x360 picture.
- YouTube changes break yt-dlp now and then. The mod looks for a newer yt-dlp every 3 days, and right away when a video fails.
- Live, private and age-restricted videos may not play.
- Fetching videos this way is against YouTube's Terms of Service. Use it at your own risk.
