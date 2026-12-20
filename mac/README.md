# AbViz Flow 1.11.0

A line-based music player for Apple silicon Macs running macOS 15 or newer. This is a locally signed beta. It has no Apple notarization. The Source folder contains everything needed to build your own copy.

## First play

Open **AbViz Flow.app** and press Space to play *Side A*. **Wash** opens with a ribbon across the full width of the player. In Lines, turn off **Wide wash** to return to its one-sided trail. Click **Score** under **Wet ink** and turn on **Lines only** to see the center line pull ink across the page. Choose the vertical frame from the aspect menu for a 9:16 version. For the cleanest pen drawing, try **Freehand → Flourish** with **Linen** and set **Bleed** to zero.

**Scroll left** is the default. The center hairline marks the current instant. Each measured hit leaves a bend that travels left as playback advances. The right side of Wide wash is smooth incoming ink. Only the left side represents past audio. Quiet passages keep moving and pausing holds the image. At default speed a second travels one quarter of a landscape canvas. Change **Motion** to adjust the scale. The beat ruler uses the same speed.

Drag the ink left to advance or right to rewind. Click near the cursor for a small jump, or use the transport bar to move across the whole recording. A local track rebuilds the ink from the selected time. After a seek or a track change, live audio starts with a fresh history. The linked browser is read-only, so use the Mac app or Spotify to scrub.

**Centered** keeps the playhead stationary as the strokes unspool. Switch on the ruler to see beats passing under it. **Moving** lets the cursor travel across the track. **Glide** shows one pass over a scrolling ruler. **Whole track** maps the whole song across the frame. A bar count starts a fresh pass after that many bars.

The arrows beside the collection name cycle through five sets of six line styles. **Width** changes the pen weight. **Trail** changes how far the line extends. **Motion** changes the speed of the drawing while keeping the playhead on time. **Bleed** controls how much ink spreads into the paper. The eye button hides the labels and guides in both playback and export. Double-click the picture for full screen.

## Smooth playback

For the fastest playback, choose **Scroll left** or **Centered** and enable **Lines only** with a song. The Mac app renders all 30 pens in Metal at the display resolution. Select **Lines → Preview FPS → ∞ Max** to request the highest refresh rate of the current display, including displays above 120 Hz. The setting follows the window between screens. Choose 120, 60 or 30 fps to reduce power use. The app remembers your choice. Moving cursors, guides and video overlays still use the original renderer. The six small pen previews pause during playback.

The number beside **Preview FPS** measures presented frames for Metal or completed draws in the other renderer. Hover over it to check the target and display limit. With live audio, Beat lock and zero visual offset, the tooltip also shows the median delay between receiving a detected hit in the Mac audio callback and presenting the first frame that includes it. This uses the last eight seconds of displayed hits. It excludes speaker and headphone delay. Frame rate and latency depend on display settings and workload.

## How the pen follows the music

**Beat lock** is on by default for all 30 styles. A detected attack starts a stroke at the playhead. The center opens immediately on harder hits. Sharp attacks as close as 50 ms apart can start separate strokes. Scroll left uses up to 2.8 seconds of measured history. Centered and Moving use a shorter 0.8 second ripple. The stronger the hit, the farther the stroke bends. Turn off **Beat lock** for the earlier continuous flow.

The detector follows changes in the sound. It can catch syncopation and tempo changes. A strong vocal or high note may trigger a stroke. Soft, overlapping sounds may blend together. The detector groups very close hits. Only strong attacks can trigger a new stroke within 80 ms. A silent beat on the grid will not create a pulse. The clock still tracks playback.

Use **Timing → Visual offset** to adjust the ink for playback delay. File exports include the file offset. Live listening can delay an observed hit, but cannot anticipate audio it has not received yet. For the shortest path, watch in the Mac app.

**React** controls how much the sound bends the strokes. Start at 1.00×. Set it to zero for a steady drawing speed. **Motion** changes the drawing speed while keeping the song at its original playback speed.

The player measures low, middle and high frequencies every 5 milliseconds. Repeated accents guide the drawing speed. Kicks push a wave away from the cursor. Fast phrases add momentum and high notes curl individual strands. The pen eases to rest in silence. A syncopated recording may suggest more than one pulse. **Timing** adjusts the ruler and beat stepping separately from the motion driven by the audio.

The Mac app maps local files in advance. Seeking to the same position or exporting a trim uses the same drawing at that point. In the browser, the demo and ordinary uploads use a similar map. Very long or large files and some video containers use live analysis there. Those effects rebuild as you play after a seek. Use the Mac app for repeatable exports.

## All Mac audio

Choose **Link music → All Mac audio**. Play sound from a browser, music app, game or video editor on this Mac. Allow System Audio Recording if macOS asks. The app measures the combined output of all apps, including notifications and calls. It does not open the microphone, store the audio or change your output device. Launching AbViz alone never starts this mode. If you only want to follow one player, use its own button instead.

AbViz shows the title and artist published by the active Now Playing session. If several apps play at once, the lines respond to the mix while the title follows the system’s primary player. AbViz does not identify tracks from the sound itself. If a title is unavailable, the label returns to **Mac audio**. The timer counts time since connection. The center line marks the present and the ink keeps scrolling left during silence. **Audio live** means sound reached the analyzer. **No signal** means it is waiting for sound. Playback and seeking stay in the source apps. For track progress and playback controls, use the dedicated Spotify or Apple Music mode. Protected audio and music playing on another device may be unavailable.

For a browser display, choose **Link music → All Mac audio** on the AbViz site. Match the six characters in the Mac app and confirm the connection. The tab receives the title, artist, timing and numeric measurements. Closing or disconnecting the tab leaves the Mac visualizer running. Choose **Stop listening** in the Mac app to end the session and return to the paused local file.

Automatic titles across apps use a compatible local metadata adapter or [media-control](https://github.com/ungive/media-control) in a standard Homebrew location. Sound analysis works independently. The dedicated Spotify and Apple Music modes get titles directly from their players.

Local files use embedded titles and artists when available, with the filename as a fallback. While AbViz plays a file, it publishes that track to macOS and accepts play, pause and seek commands. Linking an external source releases these controls.

## Listen from Spotify or Apple Music

### Mac player

Open **AbViz Flow.app** from this release. Use **Link music** (Command-Shift-K) and select the signed-in Spotify or Music app on this Mac. A track that is already playing keeps going from its current time. Allow macOS Automation if asked. A green **Live** dot means the cursor is advancing. **Paused** holds the exact reported time. **Waiting** means AbViz needs a fresh clock reading. The music app continues playing independently if you close AbViz.

**React to audio when connected** is checked by default. Selecting **Follow with audio** waits for the player to start, then measures only that app. Opening AbViz Flow by itself does not start listening. Uncheck the box for **Clock only**. Stopping the meter also selects clock-only linking until you turn it back on or quit AbViz. You can start it at any time under **Lines → React to audio**. If prompted, allow System Audio Recording for AbViz Flow. **Audio live** means the meter has detected sound. The signal bar under Lines follows measured sound. **Clock only** means that the playhead is connected without audio. **React off** means the React slider is at zero. Choose **Stop listening** to turn off the meter without stopping the music.

In these two modes AbViz measures only the selected app and its audio helpers. It never uses a microphone or saves the stream. A Bluetooth device may add delay. Try a negative **Visual offset** under Timing. For **No signal**, check the music is playing on this Mac and that macOS granted audio access to the current build. After changing output devices, use **Retry audio** if the meter reports **No signal**. Some streams do not expose sound. You can still follow the clock, or turn off listening and use **Tap tempo** for a hand-timed beat pulse. Live sound history starts fresh on a seek or a new song.

### Browser on the same Mac

Open the private [AbViz Flow site](https://abviz-flow.genialcow15.chatgpt.site) and choose **Link music**. Select Spotify or Apple Music, or paste a link and choose **Open and follow**. When the browser asks, open AbViz Flow. Check that both windows show the same six characters. For live sound, check **React to audio when connected**. Choose **Connect this tab** in the Mac app. If the browser asks for local access, that permission lets the tab receive updates from this Mac. If you see the old link sheet, quit earlier builds and launch version 1.11.0 before trying again.

Control the song in Spotify, Music or the Mac player. The browser is a read-only display. **Disconnect** in the browser returns to your paused local file. Click **Browser linked** in the Mac app to immediately stop serving that tab. Disconnecting the Mac player stops both connections. The listener on 127.0.0.1 shares playback details with the paired tab using the allowed site origin and a temporary session identifier. With **React to audio** enabled in the Mac app, the tab also receives numeric sound levels and pen movement. The music stays on the Mac. It stops after 90 seconds without contact. Some browsers block connections to a local app. In that case, the native player works independently.

The app accepts open.spotify.com links, Spotify track, album and playlist URIs, and music.apple.com song, album and playlist links. Use the full public link if you have a shortened URL.

A Spotify track link requests playback. For Apple Music, albums and playlists, press Play in the desktop app if the selection opens without playing. The music service handles the full track and your account determines availability. Play, pause, previous, next and seek controls depend on what the desktop player permits. If a link opens while the previous song is still playing, the cursor follows the song actually playing.

AbViz reads playback time and track information. It never asks for your music password or records the stream. The cursor tracks elapsed time independently of any beat grid. If Music omits the duration, the center line keeps moving with elapsed time and the full-length progress bar is hidden. **Disconnect** restores the paused local track and leaves the external player alone. In case of a denied Automation request, check System Settings → Privacy & Security → Automation and reconnect.

### Sync and beat timing

The Mac samples the active playback clock at a target of 16 Hz, then interpolates at display refresh. Each fresh timestamp corrects drift. Seeks, pauses and track changes reset the prediction. A stale signal stops advancing after a short timeout. A player can report a different position from what you hear through wireless speakers or headphones. In **Timing**, move **Visual offset** left to delay the line or right to lead it. Changing this value leaves the player time and audio untouched.

When Apple Music supplies a tempo, AbViz uses it as a starting point. Otherwise, tap along in **Timing** starting on the first beat of a bar. Use **Set beat 1 here** to refine it. Manually adjusted grids in the native app stay in memory for that song during this session. The web view follows the Mac's timing until you adjust it in the tab. A fixed BPM cannot follow every tempo change. Linked tracks cannot be exported.

Tests cover both players with simulated clocks, track switches, permission errors and tab pairing. They also check separate tap scopes and a 24-hour session. Version 1.9.0 was tested with audio playing in a separate browser and again with that audio paused. The Spotify meter and playback clock were verified on a Mac in 1.8.0. Apple Music account playback and live browser pairing still need a live check.

## Bring your own audio or video

Drag in local media or use Command-O. Common formats include MP3, M4A, WAV and AIFF. On a playable MOV or MP4 with audio, the recording stays visible and the line appears at the bottom or top. Use the placement control to change edges. Audio-only files use the full frame. The title for local audio can be edited under Timing.

Use the transport bar to jump anywhere or drag on the drawing to seek within its visible time range. Left and right arrows step one beat, or five seconds without a grid. Space plays and pauses. Command-R restarts the clip and Command-L toggles looping on a local file.

Timing estimates a single tempo and offset on import. An orange readout flags uncertainty. To correct it, tap along for several beats or type the BPM. Pause and scrub to a downbeat, then press Command-B. Fine-tune in 10 ms steps. A fixed grid can drift with live recordings or tempo changes.

## Export a local file

Use the scissors menu or Command-I and Command-U to mark the clip. Command-K clears the trim. Command-E opens export. A trim preserves the original playback position. Quick Share creates a temporary copy. Save Video writes to the chosen folder and adds a numbered suffix if necessary. Export is limited to local files with unprotected audio.

- MP4 supports H.264 or HEVC with stereo AAC. MOV provides four ProRes 422 profiles with stereo PCM. The output is SDR with aspect-fit video.
- The Mac export starts at 120 fps and renders every frame from the file timeline. Type a frame rate from 1 to 240 fps. Standard fractional rates such as 59.94 and exact ratios like 60000/1001 are accepted. Use even dimensions from 16 to 8192 pixels per side. Actual limits depend on the encoder and hardware.
- Optional FFmpeg can decode more formats to audio and enables VP9 WebM, AV1 MP4 and FFV1 MKV if installed with those encoders. It is not bundled. The app checks /opt/homebrew/bin, /usr/local/bin and /opt/local/bin or the absolute executable path in ABVIZ_FFMPEG. External encoding can hold the last frame for a fraction of a frame past the audio end.

## Build and verify

Use the Source directory with current Xcode Command Line Tools and Python 3.

    bash build.sh
    bash Tests/run.sh
    bash Tests/benchmark.sh

The build produces a locally signed app under build. The benchmark measures CPU preparation of the Metal meshes. Use the in-app frame rate to check actual presentation. For an eight-second 1080p test at 120 fps, run `build/preview precision build/precision.mp4` after the tests. Tests exercise link parsing and simulated transport, tempo detection, cursor motion, page boundaries and seek repeatability. They also check the motion during a tempo change and compare sound-driven and quiet frames for every pen. For the clean vertical example, run the following after the tests.

    build/preview print build/vertical.mp4

The following command renders the eight-style landscape demo using FFmpeg with libx264. Use new output filenames for reruns.

    bash Tools/preview.sh build/reel.mp4
