# Changelog

## 1.9.0
- New time bar in the menu with the film's position and length (like 1:23 / 4:56). The screen's owner can click or drag it to jump to any part of the film; viewers see where it is.

## 1.8.2
- The number of playing screens now sits in the middle of the button, so it stays visible when the button is moved to the edge of the screen.

## 1.8.1
- Films start faster when YouTube's first connection stalls: it's retried after 2.5 seconds instead of 6.

## 1.8.0
- The clapperboard button shows a number in a small circle: how many screens near you are playing a film right now.
- The button now hides while a game window is open (inventory, shop, menus, options), like other buttons on screen.

## 1.7.4
- Films should start faster: the video player now identifies itself to YouTube the same way yt-dlp did, and a stalled start is retried after 6 seconds instead of 10.

## 1.7.3
- Fixed the film itself being muted when "Mute other sounds" was already on before it started.

## 1.7.2
- Fixed the game stuttering every couple of seconds while "Mute other sounds" was on.

## 1.7.1
- Fixed videos often staying on "Loading" until you pressed Stop and Play: if no picture comes through within 10 seconds, the mod starts the stream again by itself.
- The menu shows what it's waiting for while a film loads, and the log notes how long each step took.
- "Mute other sounds" now silences everything except the film, including speech voices (modded ones too), the campfire and fishing reels.

## 1.7.0
- Other players' screens only appear for you when you tune in to them, so no screen can block another. Your own screen always shows.
- The Screens list shows every screen that's up. The one you're watching has a Close button; "Nearest screen" and "Show films" are gone.
- The film sounds the same from every side and at any distance.
- New "Mute other sounds" checkbox: while you watch a film, the game's music and sounds are muted. They come back when you close the film or untick it.
- The film has its own sound channel: the game's main volume still applies, its music and effects sliders don't.

## 1.5.0
- Grab and move, like Plushie: while placing or moving your screen, it follows your mouse over the ground and the water. Click to put it down, right click or Esc to cancel.
- Turn it with Left/Right or the mouse wheel; +/- still resizes it. It faces you by default.
- Moving your screen keeps its size.

## 1.4.3
- Fixed videos not loading under Proton (Steam Deck, Linux): the mod now uses yt-dlp's unpacked Windows build. The single-file one can't start under Proton. It also starts a little faster on Windows.
- yt-dlp is downloaded again once (about 24 MB) after updating.

## 1.4.2
- Better chances on Steam Deck, Linux and Proton: if a video won't load, it tries again without Deno, and accepts more of YouTube's stream types.
- When a video fails, the log now shows exactly what yt-dlp said.

## 1.4.1
- Fixed "Could not download yt-dlp" on some PCs: the helpers are now downloaded and unzipped by the game itself, without Windows' curl.exe or tar.exe (those are only a backup now).
- If a download still fails, the log says why.

## 1.4.0
- Volume now goes from 0% to 200% and starts at 100%, with the percentage shown next to the slider. Your old volume setting is reset to 100% once.

## 1.3.0
- Tune in, like at a drive-in: the menu lists every screen that's up (who owns it, what's on, how far away). Pick one to watch it and hear it wherever you are. "Nearest screen" plays the closest one, with the sound coming from the screen.
- Screen owners share their film's title so others can see what's on.
- Everyone needs 1.3.0 to see each other's screens.

## 1.2.0
- The Movies button is now a small glass button with a clapperboard, like our other mods. Drag it to move it; its spot is saved.

## 1.1.0
- The video helpers now download by themselves in the background when the game starts. No more download button.
- yt-dlp keeps itself up to date: it checks for a newer version every 3 days, and right away when a video fails to play.

## 1.0.0
- First version: a placeable drive-in screen that plays YouTube videos for everyone with the mod.
