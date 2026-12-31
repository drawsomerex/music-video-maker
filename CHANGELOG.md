# Changelog

All notable changes to Music Video Maker. Newest first. **Add every user-visible change under `[Unreleased]` as you make it** —
`./release.sh` turns that section into the GitHub release notes (shown to users in the in-app "Update available" dialog) and stamps it with the version and date.

## [Unreleased]
### What you can do now
- **Have a bird fly from one spot to another** (both kinds of video). Turn on "Fly from one spot to another", click on the bird, click where it should land, and press "Draw the landing picture". Check the picture shows one bird at its new spot, then make the clip. A looping video flies there and back; a music video flies there and stays.
- "Keep existing images" now really keeps them when you use the automatic director, and the price shown matches what is made.
- You are told when the clip you have was made before you changed this setting, so you know to make a new one.

## [2.0.24] - 2026-12-30
- **New: "Allow subject to fly / travel (round-trip)" toggle in Looping Videos:** turn this on in the Loop Clip card when you want a bird, butterfly, or animal to take off, fly cleanly across the scene (e.g. branch → birdbath or flower → flower), and return smoothly to match the closing frame — instead of hitting the old hover-in-place restriction. Keeps the camera locked still with no pan/tilt, skips the travel-risk warning when enabled, and defaults off for calm in-place landscapes (backward-compatible with older `.mvloop` projects).

## [2.0.23] - 2026-12-30
- **Still-frame cinemagraph prompt for Looping Video clips:** removed the old `"cinema camera"` framing that could induce pan/tilt motion, front-loaded the locked-off stationary frame instruction, and explicitly forbade pan, tilt, zoom, and rotation so only gentle in-place elements animate.
- **Updated all remaining "HeyGen" labels to TBC Mischief 2** across Looping Videos, Music Videos, progress banners, confirmation dialogs, tooltips, and the Help guide.
- **Looping Video "First & last frame" label:** updated the preview disclosure in the Loop Clip card (both Original Design and New Design) to **"First & last frame sent to TBC Mischief 2"** explaining that both opening and closing frames are anchored to the picture for a seamless loop.

## [2.0.22] - 2026-12-30
- **Optional pre-run direction sheet for "Direct for me":** clicking **Direct it for me** / **Make it all automatically** / **Direct the rest** in either Music Videos or Looping Videos (both designs) now opens a lightweight optional sheet where you can press Enter immediately to run as before, or first:
  - Add a **direction / nudge** that guides the director with highest priority.
  - Set, replace, search online for, or clear the **subject / reference image** and choose what to keep (**The place**, **The building**, or **The subject**).
  - Click **Remove background (MAI)** to cleanly isolate the subject on a pure solid white background using **`microsoft/mai-image-2.7-flash`** (~$0.013) before generating scenes (with Undo support).
  - Choose whether to **keep existing images** (default) or **redraw existing images** with your new direction, and optionally **pause to approve the plan** before drawing.

## [2.0.21] - 2026-12-30
- **Faster Looping Video exports (3–8× faster on long videos):**
  - **Seamless 5-minute ambient super-loop:** exports longer than 6 minutes now pre-render one seamless crossfaded ambient audio super-loop once instead of running sample-by-sample Swift DSP for up to 12 hours (~99% less DSP work).
  - **Dedicated video & audio queues with 1-second audio buffers:** replaced the single serial `while` + `1 ms` sleep polling loop with parallel `requestMediaDataWhenReady` queues, pre-encoded transition pieces, and 48,000-frame audio buffers (10× fewer allocations).
- **4K UHD Looping Video + Hardware HEVC (`hvc1`):** choose **1080p HD / 4K UHD** and optional **Smaller file (HEVC)** (~40–50% smaller files at crisp quality, resolution-scaled bitrates, accurate disk-space estimates) on the Looping Video export screen in both designs. Fixed `ClipUpscale` capping 4K targets below 3840 wide and added `ClipUpscaler.releaseShared()` memory cleanup after export.

## [2.0.20] - 2026-12-30
- **Upgraded all OpenRouter models (blind-test winners — 33% to 88% cheaper):**
  - **Images:** switched from `openai/gpt-image-2.5-sunburst` (`1536×864`, ~4.2¢) to **`bytedance-seed/seedream-5-5`** (**`2048×1152` 2K**, 2.0¢ base / 2.8¢ with reference — **33–39% cheaper**, +78% pixels, faster).
  - **Video clips & loops:** switched from `heygen/heygen-video-1` (`$0.035/s`, `first_frame` only) to **`tbc/mischief-2`** (**`$0.020/s`**, **43% cheaper**, 5/10/15s at 768p) with **native `first_frame == last_frame` seamless looping** for looping video scenes (42% cleaner loop seams).
  - **AI Director & Vision checks:** fixed the broken **Director Mode** (previous `google/gemini-2.5-flash` was removed from OpenRouter / HTTP 404) and switched Director + all picture/motion/prompt/realism checks to **`meta/muse-ember-1.1`** (`$0.07/$0.35` per 1M tokens — ~25–30% cheaper than `gemini-2.5-flash-lite`, ~88% cheaper than old Director).
- **New: Google Lyria 4 music generation & remixing ($0.10 flat per song):** click **Lyria 4 ($0.10)…** inside Preview, Export, or Looping Video Export to generate a full 48 kHz stereo MP3 instrumental — or remix your current song into a matching alternate arrangement — right inside the app (both designs).
- **New: Dedicated surgical image editing (`microsoft/mai-image-2.7-flash`, ~$0.013):** "Fix it" repairs in both Music Videos and Looping Videos now use Microsoft MAI Image 2.7 Flash instead of redrawing the whole scene with Seedream.
- **New: Native video-clip QA & audio-aware AI Director (`meta/muse-ember-1.1`):** video realism checks now upload the actual MP4 clip (when ≤ 4 MB, with 5-frame fallback) to catch flicker, warping, and loop-seam drift; Director Mode can now listen directly to the song's MP3 audio (tempo, energy swells, and breaks) when planning scenes.
- **New: One-click background removal (`recraft/remove-background`, $0.01):** select any added picture sticker in Thumbnail Studio and click **Remove background ($0.01)** for a clean transparent PNG cutout.
- **New: Scene-to-scene morph transitions (`tbc/mischief-2`, $0.10):** when a Looping Video has 2 or more pictures, click **Create morph transition ($0.10)…** to generate a smooth 5-second `first_frame → last_frame` morph clip between adjacent scenes.

## [2.0.19] - 2026-12-30
- **Export without music or swap in different audio (with live previews):** plan a Music Video or Looping Video from a song so the scenes and pacing match it, then uncheck **Include input song audio** to export a clean, silent (or ambient-only) video — or click **Use different audio…** to drop in a different MP3, WAV, or M4A track right inside the app. Both options work live in **Previews**, **Full Export**, and **Shorts** across both Original Design and New Design while keeping your original song and scene timings untouched.
- **Opening title card defaults to off (make your own):** new Music Videos now start straight into Scene 1 with no auto-drawn title card text baked onto frame 1, and don't count the skipped title card slot as a missing picture. Turn **Opening title card** back on anytime in **Export**, **Preview**, or **More** (older saved projects keep their opening title card unchanged).
- **Live Preview export bar & Export-screen Preview button:** toggle **Opening title card**, **Captions**, **Song audio**, or swap **Different audio…** directly inside the Preview sheet (both designs) and watch/listen to the exact export immediately, plus a new **Preview** button on Stage 4 Export in the New Design.

## [2.0.18] - 2026-12-28
- **Ambient Soundscape Studio** (quick-open right from the home/start screen in both designs, plus inside Music Videos and Looping Videos — free and 100% offline): mix **57 sound layers** from **64 bundled CC0 & Public Domain nature recordings** (waterfalls, babbling creeks, woodland streams, ocean surf, steady/roof/indoor rain, distant thunder, forest & winter wind, crackling fireplace & bonfire, crickets, spring peepers, pond frogs, songbirds, owls, loons, seagulls, wolves, whales, sleeper train, wooden sailboat, coffee shop murmur, abbey bells) and **21 infinite procedural engines** (White, Pink, Brown, Green 500 Hz, Blue, Violet, Grey noise, box fan, AC hum, airplane cabin, starship deck, synthesized waterfall/creek/rain/wind/crickets, warm ambient drone pad, Tibetan singing bowls, pentatonic wind chimes, and binaural beats).
- **Standalone MP3, M4A & WAV export (built-in, offline):** save any soundscape directly as a **256 kbps stereo MP3** (powered by an embedded offline MP3 encoder — zero extra installs needed on your Mac), **M4A (AAC)**, or **lossless WAV**, from **30 seconds up to 3 hours** (30s, 1 min, 5 min, 10 min, 30 min, 60 min, or custom minutes), with **Natural fade-out** or **Seamless loop** and a live progress bar — or click **"Use in Looping Video"** to send the exact same soundscape straight into a looping video with scenes.
- **Smart Anti-Loop audio engine:** continuous recordings never loop end-to-end — they slice randomly across multiple recordings with equal-power crossfades, gentle stereo/pitch variation, and organic breathing, while wildlife, thunder, and bells scatter in 3D stereo so even 12-hour videos never sound like a loop. Includes **36 one-click mood presets**, custom saved presets, **Surprise Mix**, per-layer **Mute / Solo / Pan / Brightness / Activity**, live preview, and song-volume blending.
- **No captions (instrumental / ambient Music Videos):** check "No captions (instrumental / ambient)" on the Song screen to make a Music Video with zero lyrics, zero caption text, and no dark bottom bar, or hide/show captions at any time on an existing song video.
- **No music (0 songs) supported in both workflows:** Looping Videos (10 min to 12 hours, previews, and Shorts) and Music Videos (1 to 10 minutes) can now be created and rendered without adding any song file — powered by your Ambient Soundscape (or silent visuals). You can also layer any Ambient Soundscape gently underneath your own ambient music.
- Help guide updated with full instructions for the Ambient Soundscape Studio, offline MP3/M4A/WAV export, no-captions mode, and no-music videos.

## [2.0.17] - 2026-12-12
- Report a problem is back: it now sends the report to the author's own Google Sheet (one row per report, with the app version and Mac type) and emails an alert. No account or password is needed, and your songs, lyrics, files and keys are never sent.
- Looping videos: **ghosts at the join fixed.** Where a clip repeats, a bird or animal that moves used to show twice, see-through, for seconds. The app now looks for a moving subject near the join (Apple Vision plus a comparison of the pictures either side), keeps it out of the slow "drifting clouds" blend and gives it its own very short blend, so it no longer looks see-through. Clouds and water are blended exactly as before, and a loop with no moving subject is drawn exactly as before. The same blend is used by the loop preview, the long video, the scene changes and the Shorts, so what you preview is what you get.
- Looping videos: the best-loop search now prefers a join where a moving subject is out of the way or still, and no longer lengthens the blend for a bad join when the cause is a moving subject.
- Looping videos: the loop clip card (both designs) says in plain words when something that moves may show twice, with one-click fixes ("Hard cut at the join", "Shorter blend", "Find a better join") and a new "Fix the join" section: a Blend length choice, "Leave out bad seconds" (a slider over the clip with start and stop marks), and "Play the join" (a short video of just the join).
- Looping videos: new clips are asked for one subject only (no duplicates, ghosted or doubled heads, wings or limbs, no trails) and for a flying or travelling subject to stay in place.
- Under the hood: new per-clip numbers (the subject's squares, ghost risk) are kept with the loop's part and are always finite; projects made before open as they were.

## [2.0.16] - 2026-12-12
- Report a problem is hidden for now (menu, Help window and error message buttons) until the report address is set up. Nothing is sent anywhere.
- New: **Design the thumbnail** (the "For YouTube" box, music videos and looping videos, both designs). A big live preview of the real thumbnail where you can click and drag every piece: the title, the badge, the line under it, your logo, extra words, arrows, circles, stars, label boxes and your own pictures, and drag the picture itself to choose which part shows. Pull the corner dot to resize, use the arrow keys to nudge, and yellow snap lines help you line things up. "Reset this" puts one piece back. It opens even before the thumbnail has been made.
- Thumbnail designer: ten ready-made looks shown with your own picture and words (words left, right, middle, bottom, on a coloured band, bold yellow, soft and calm, poster, glowing, or the app's own choice); nine friendly fonts shown in their own letters, size, colour, plain / shadow / outline / glow, alignment and capitals; the picture (any picture of the video, your own file, a frame of a loop clip), zoom, flip and "centre on the main thing"; Brighter, More contrast, Richer colour, Darker edges, Darker behind the words and Soften the background, with Natural / Vivid / Moody / Bright in one click.
- Thumbnail designer: guides that appear on the preview only (YouTube's safe area and the length label in the bottom-right corner), a "How it will look" row (computer, phone, small search result), a readability warning with a "Fix it" button, Undo and Redo, "Start again", and "My saved looks" (save a design, use it on any video, or use it for all your videos).
- Thumbnail designer: to learn it safely there is a practice picture that is never saved, a short demo with a pretend pointer, three first-time tips (shown once, "Show the tips again" in "Help me learn"), and a mouseover tip on every control.
- Under the hood: one drawing function (`ThumbnailRenderer`) now draws both the live preview and the saved JPEG, so they always match. A video you do not touch keeps the app's own thumbnail design, drawn the same as in 2.0.15 (checked by golden-picture tests). The design is saved with each project (`thumbDesign`); older projects open unchanged.
- Looping videos: the camera director is now a director's timeline: a big live monitor, numbered stops at exact seconds you can drag or type, per-stop position, zoom, tilt, 3D turn and how much 3D, ease and "stay here for N seconds", and Add / Copy / Remove / Earlier / Later. Ready-made moves are now starting points that fill in the stops. Older looping projects open with the same look.
- Looping videos: "Make it 3D" is a clear switch with a how-much slider and a "3D on / 3D off" compare switch on the monitor; a move that only zooms now gets a small automatic sway so the 3D is visible.
- Looping videos: the Ken Burns editor is now a camera director (both designs). Move tiles play live on your own picture (slow push in, pull back, drift, rise, look around, float, vertigo zoom), three plain sliders (How far, How slow, How smooth), a live preview with play/pause and a bar to jump to any moment, and a small animated "?" that explains each control. "Make my own" has stops, tilt, rest and ease.
- Looping videos: "How should it repeat?" (Back and forth, One way then a soft blend, Endless drift), "Check the join" with a one-click "Fix it", and "Play the join".
- Looping videos: "Make it 3D": near things move more than far things. Quick 3D needs no download; "Get Better 3D" (about 50 MB, one time, with a progress bar and Try again) adds Depth Anything V2 Small.
- Music videos: under each picture a "Camera moves" menu offers the same ready-made moves (slow push in, pull back, drift, rise, sink). It is opt-in: pictures that do not use it render exactly as before.
- Fixed: dragging a Ken Burns dot to the edge did nothing at some zoom levels; the camera now reaches the edge of the picture at any zoom. Older numbered-dot projects still open and look the same.
- Sharper pictures and clips. "Picture sharpening" (under Picture quality, music video and looping video, both designs) shows whether Apple's free sharpening is on this Mac, with a "Download now" button (about 130 MB, once), a progress bar and percent, "Stop", a plain "Try again" if it fails or the Mac is offline, and "Not available on this Mac (needs macOS 26)" on macOS 14/15. Pictures never trigger a hidden download any more. New setting "Sharpen video clips" (on by default, same name everywhere): HeyGen clips are enlarged and sharpened one picture at a time while the video is made (Apple's 2× on macOS 26, high-quality Lanczos plus a mild sharpen on 14/15); clip files are untouched and the progress line says "Sharpening video clips".

## [2.0.15] - 2026-12-06
- "Report a problem" now emails you instead of filing a GitHub issue. The app posts the report (plain text, the typed words plus the app version and Mac type) to a small workflow on your own n8n (relay/n8n-report-workflow.json, setup in relay/README.md), which checks it, limits it and emails it through your SMTP server to a fixed address. The app holds no password or key. The "My reports" tab and the GitHub status check are gone (email has no public status). If the internet is off, the window now says so.
- Planning (the director, picture ideas and the other quick text steps) now waits out a short loss of the internet connection (Wi-Fi dropping for a moment) and tries again for about a minute, instead of stopping with "the internet connection seems to have dropped". Paid orders (pictures and clips) are never sent twice.

## [2.0.14] - 2026-11-27
- Fixed an OpenRouter request error that stopped HeyGen from making clips in music videos and looping videos.

## [2.0.13] - 2026-11-14
- Looping videos: you control the Ken Burns pan and zoom. A "Movement" choice on each scene's clip card (Moving loop, Ken Burns, Still) shows the picture with numbered dots: two or more, "Add a dot" / "Remove this dot", drag each to where the camera looks, set how close it is, and choose how long one round takes (10 to 90 seconds). The camera visits the dots in order and returns smoothly to the first, so it loops without a seam. Each picture keeps its own dots; both designs.
- Fixed: after making a Ken Burns clip (2.0.11), "Your looping-video changes could not be saved … isn't in the correct format". The loop score for that clip was not a number and could not be written to the project file; it is now set properly, and any measurement that is not a number is left out so a project can always be saved.

## [2.0.12] - 2026-11-14
- No changes in this build (it went out by mistake without the latest work). Update again to get the Ken Burns fix.

## [2.0.11] - 2026-11-14
- Looping videos: a "Slow pan and zoom on the picture (Ken Burns)" button beside "Use the picture as a still". It makes a free, seamless, 20-second slow pan and zoom on this Mac; every scene has its own clip, so one video can mix AI loop scenes, still scenes and Ken Burns scenes. In both designs.
- Looping videos: a one-click "Keep the clouds still" switch (both designs) that tells the clip the clouds and sky stay frozen, and keeps clouds out of the "what moves" description.
- Looping videos: song title cards now appear after the picture has changed to that song's scene, never over the previous scene.
- Looping videos: the clip instructions are stronger against a flying or travelling camera, ask for water, waves and clouds at about a quarter of natural speed, and tie the colours, saturation and landscape (valleys, hills, trees) to the first frame so they stop drifting or vanishing. (Only real clips can show how well the model follows them.)
- Director explained: next to "Plan with the director" and "Make it all automatically" there is now a plain sentence for each, and the director's plan lets you change or take out any scene before anything is drawn. You can always write each scene's own idea in the Scenes list and remove pictures you do not like under Versions.

## [2.0.10] - 2026-11-12
- Looping videos: "Also make a separate video of each song" (two or more songs). Besides the long video it makes one video per song, automatically, in a "<title> – Song videos" folder: each is the song with its own repeats over its own scene, with its own title, YouTube thumbnail and description. Six songs that each repeat for 10 minutes give one hour-long video plus six 10-minute videos. "Make only the song videos" and "Show the song videos" are beside it. Same in both designs.

## [2.0.9] - 2026-11-11
- An obvious way to switch designs: a "Switch to the New Design" button in a strip across the very top of the original design, and an "Original design" button in the New Design's top bar (the Settings switch and the File menu item stay).
- The New Design now has everything the original has: "Pictures & Shorts" lyric controls and "Cut the silence at the start and end" on the Song stage; "More" on the Pictures stage (Setting & description, Copy all picture ideas, Make every picture highest quality, the Pictures folder and your earlier pictures, this song's folder); a folder button in the top bar.
- Help guide, README and changelog brought up to date.
- New Design, looping Scenes: click a blank scene to add a picture from your Mac as that scene's picture, or drop a picture file on the scene (or on its place in the list). "Add a picture from my Mac…" is also under the scene.

## [2.0.8] - 2026-11-11
- Looping videos: use a still picture for the whole video. After the picture is drawn or added, "Use the picture as a still (no video clip)" makes it the video: free, instant, nothing to wait for, and everything else still works (an album of any number of songs, title cards, Shorts, the YouTube files). A real 12-song album made a 10-minute video from a still in about a minute. A square album cover works: when you add a picture that is not widescreen, "Add black bars" (free, in both designs) puts the whole picture in the middle of a black widescreen frame, with nothing cropped or painted.
- Looping videos: new lengths "10 min" and "30 min" beside 1, 3, 8 and 12 hours (titles, file names and the project list say "10 minutes").
- Captions: a double-check against the sound. The app now listens to the song itself, separately from the speech recogniser, and makes sure every caption starts where there is music; a caption that starts in silence (most often among the last lines) is moved onto the nearest start of sound. It runs when the song is first synced, before every video is made, and on demand ("Double-check against the sound" under the preview and on the New Design's Export page), with the result written beneath. When a video is finished the app also checks that its picture and sound end together and are as long as the song.
- Jev, a quick decision model on OpenRouter (a few thousandths of a cent a question; it only answers yes/no or multiple choice and never blocks anything), now helps in both designs. Before a paid video clip, the confirmation box warns when a scene may not animate well (people walking in and out, a crowd, loose petals, something that travels away, hands or faces, fast action, readable words). For a looping video's Shorts it chooses the best of the few loudest stretches of each song (the loudest is used if it is unsure), and the choice is remembered so the preview matches. Under an error message the box adds what kind of problem it looks like and what to do, with "Add the OpenRouter key…" or "Add credit…" when that is the fix. Turn it off in Settings.

## [2.0.7] - 2026-11-03
- New Design (off by default): turn it on in Settings or File ▸ Use the New Design. A calm, book-like look with a Projects home, one bar on top and numbered stages (Song, Pictures, Shorts, Export; for looping videos Music, Scenes, Shorts, Export). Pictures come in three layouts: a list with an inspector, a storyboard and a board. One Look window holds every song-wide picture choice, Activity lists everything that is running, and "Direct it for me" and "Step by step" replace the old start buttons. A looping video's Scenes stage lists the scenes in playing order: one tied to each song at each song change (12 songs, 12 scenes), or as many as you add every few minutes, each with its own idea, picture and clip, blank until you fill it, and an Idea / Clip / Versions inspector. Your projects and settings are the same in both designs, and you can switch back at any time.

## [2.0.6] - 2026-11-02
- Updates are safer: your previous version is kept until the new one has started and kept running for 15 seconds. If it doesn't, the previous version is put back and the app tells you.
- What you type on the first screen is saved as you go and comes back after quitting or a crash.
- A brief network or server problem no longer stops the wait for a paid video clip. When OpenRouter is busy, the app waits and tries again before reporting a plain message.
- The first screen of both video types now says on screen when the OpenRouter key is missing, with a button to add it.
- "Remove picture" asks first, in both music and looping videos.
- Styles keep their art medium: "light linework" is no longer mistaken for lighting, and removing a lighting phrase no longer removes the medium beside it.
- Music videos with a cast sheet also use the previous picture and varied camera views, as looping videos do. Each such picture costs slightly more.
- "Even out the volume" never raises a song so far that its loudest moment distorts.
- Help guide: corrected button names and added "Make the long video".

## [2.0.5] - 2026-10-31
- Looping videos: it is now clear which song goes with which clip. "Change the scene" is One clip, At each song change, or Every few minutes ("Both" is gone; older projects open as At each song change, or Every few minutes with one song).
- At each song change: every song shows its clip as a picture; click to choose another, or leave it on Auto. A clip stays tied to its song through reordering, shuffle and repeats, and each clip lists the songs using it. "Make a new clip for this song" ties the next clip made to that song.
- Every few minutes: a numbered list of clips you can drag or move with arrows; that order is what plays.
- Each song has up and down arrows, and a play button that previews it for 30 seconds with its clip and sound.
- Clicking a clip to look at it no longer changes what plays, unless the video is set to One clip.

## [2.0.4] - 2026-10-27

- Concurrent recovery deduplicates provider job charges against the saved project. Rejoined clip rows keep distinct editing identities, and looping Short previews use the portrait layout.

- Looping Shorts can show the song name, custom words or no top text, with optional custom lower text. Full-screen portrait crop is now the default, with saved per-scene framing, a crop guide and a free five-second preview. Whole-scene fit over a blurred background remains available.

- Review fixes: paid loop orders use an independent recovery ledger that survives Stop, Undo and ordinary saves. Recovery keeps music clips inactive until approval; live saves acknowledge completed jobs. Background media results merge into the latest saved project without overwriting newer edits.
- Joined rows now apply trim, repeat and camera changes to the media actually rendered. Reassignment preserves distinct trims even when split halves share an asset ID. Shorts preserve boundary movie footage and check only media they use.


- Added a free pre-export check for missing referenced media, low-resolution pictures and pending clip jobs. Native builds now use a complete dedicated dependency lockfile.

- Both clip workflows offer 3-, 5-, 8- and 15-second motion with Standard/Sharp quality. Three seconds uses a five-second order with its full price disclosed. Short clips now receive a feasible loop search and show their repeat interval.
- Music clips wait for approval before use; Redo and Discard retain paid originals under Earlier clips. Accepted jobs are saved before polling, attached before recovery records are cleared, and recovered by stable job identity. Failed HTTP responses and unreadable video downloads are rejected.
- Generated loop clips honor the same realism-check preference as music clips. Reusing earlier pictures reuses their motion description without a paid request.
- Clip playback uses the AppKit player. Precise typed trim times and accessible trim markers complement drag and nudge controls.
- Help now explains current cloud data use, duration billing, repeat overlap, recovery, exact export length and both workflows. Shorts stay on request, including after deleting the list. Loop projects supply their own context to the help assistant.
- Reused image-processing contexts and capped in-flight frame memory. Highest quality and successful local enlargement are reported separately.


- Fixed-duration looping videos now end at the selected length, including the final sound and picture fade. A 15-minute track repeat can no longer extend a one-hour video to another whole turn.

- Splits and Shorts continue imported and generated clips at the original source time. Joining keeps each original visible assignment and its timing; unused clips stay unused.
- Reassigning a picture moves its video assignment too. Deleted and redone media remain available to Undo and backups.

- Added checked looping-project saves, visible save failures, looping-video Undo/Redo and complete version backups for both project types, including references, cast sheets and paid media.

- Protected project/task ownership across cancellation, project switches and delayed results; failed highest-quality redraws release their editing lock.
- History and app-version changes now respect active clip and looping jobs. Removing generated clips keeps their files for Undo; recovery and history retain title-card clips too.

## [2.0.3] - 2026-10-26
- A clear warning when the lyrics hardly match the song (under 50% of the words heard; a right song is over 90%): "Is it the right MP3?", right after planning and above every picture.
- "Fix it" and "Make highest quality" now check the new picture too (in both kinds of video).
- A plain message when OpenRouter wants more credit before drawing or making a clip, instead of its raw "Insufficient credits".
- The director tries once more by itself when its answer can't be read.
- Release builds keep only the newest 3 release files on the Mac (all stay on GitHub), and update downloads left behind are cleaned up when the app starts.
- Looping videos: "Repeat" on each song: play it 2–10 times in a row (its end blends seamlessly into its start), or for 5 minutes to 2 hours, or as long as its scene. A set time that ends mid-song fades the song out at a quiet moment and blends the next song in over 6 seconds. Title cards, chapters and scene changes follow songs, not their repeats.
- Looping videos: renaming a song is now a click on its name (a pencil and a small window with Save), instead of a text box that often wouldn't take the click.
- Updates: the faster download stops at once when cancelled or when a part fails, checks that each part is exactly the bytes asked for, tries a failed part again, and otherwise falls back to the ordinary download.
- Updates download about 7 times faster: GitHub's download server sends only about 100 KB/s per connection (a 27 MB update took 4–5 minutes), so the update now comes in 8 parts at once (about 35–40 seconds), with a smoothly moving progress bar. If the server can't send parts, it downloads the old way.

## [2.0.2] - 2026-10-25
- Looping videos now have every picture feature music videos have: pictures are made 4× sharper on your Mac, every new picture is checked (with "Fix it"), "Make highest quality" sits on the picture, and the director's cast and cast sheet keep recurring animals, objects and landmarks the same.

## [2.0.1] - 2026-10-25
- "Make highest quality" above every picture (about 7¢): improves a picture you already have by redrawing it at the picture maker's very highest level (above the High used for new pictures) (finer detail, crisper edges, the same composition), then sharpens it 4× on your Mac; the earlier version stays. More ▸ "Make every picture highest quality" does them all, with the price first.
- The director looks at every photo it finds before using it: a photo is only used when it really shows what was searched for, and what is kept from it (the place, the building or the subject) is what the photo is actually of. A street photo is no longer read as a "subject" (a small statue on the pavement became the star of every picture idea).
- The director only uses one reference photo when one place, building or subject appears in most of the pictures; a song that visits several landmarks gets none.
- Choosing "The subject" or "The building" for a picture that is mainly of a place now says so and changes nothing, instead of rewriting every idea around a small detail.
- The picture check no longer reports recurring people (the cast) as "missing" from pictures whose idea doesn't include them.

## [2.0.0] - 2026-10-25
- Type of shot: Wide landscape, Drone shot, Epic wide, Dramatic low angle, Eye level, Close-up, Telephoto, Leading lines, Framed through the foreground, Centred and symmetrical (next to Weather and Time of day, in both kinds of video and in the director's choices).
- The director shows its progress: every step with a tick, the step it is on, and which picture or scene. Pause stops at the next safe point so you can change ideas, options or the scenes still to come, then Continue; Stop keeps everything made so far.
- A picture is only based on the chosen reference picture when its idea shows that place, building or subject; pictures of something else follow their own words.
- The director now plans as one job (it no longer loses its Cancel button partway through).

## [1.27.0] - 2026-10-25
- YouTube descriptions: your website and tip jar links now come straight after the first sentence, so they show before YouTube's "…more" instead of being hidden.
- No emojis in YouTube titles or descriptions.
- Settings explains why YouTube may show the links as plain text: a channel needs Advanced features (YouTube Studio ▸ Settings ▸ Channel ▸ Feature eligibility) before description links are clickable, and Shorts never have clickable links.

## [1.26.0] - 2026-10-25
- Settings ▸ YouTube links: your website, your tip jar link and your logo. Each is off until you fill it in; then the links go near the top of every YouTube description (music videos, looping videos and Shorts) and the logo goes small and tasteful in the top corner of every thumbnail.
- Release builds no longer ask for 12 GB of free space (that is only needed for a first install with the models).

## [1.25.0] - 2026-10-25
- "Make it all automatically" is now one click (the price is on the button): the director plans, everything is drawn (and, for a looping video, the clips are made), and the preview opens.
- "Plan with the director": see the director's choices in drop-down menus (Brightness, Style, Weather, Time of day, Picture quality, the picture to base it on, the cast, the number of scenes) and approve or change them before anything is drawn. Darker moods are only used when you choose them.
- The cast: people, animals and objects that return through the video are described once and drawn on a cast sheet, and every picture keeps them the same.
- The picture check shows an orange note under a picture with a fault, with a "Fix it" button that changes only that.
- With an OpenRouter key, the director writes the picture ideas of new videos; the picture requests use a clearer labelled layout.
- A looping video's director listens to the words of its songs (Parakeet).

## [1.24.0] - 2026-10-24
- Picture quality: choose High (best detail, the default) or Medium (cheaper), in the music video and looping screens.
- Brightness: Bright (the default), Natural, Moody or Dark. Pictures stay bright unless you choose otherwise.
- The director reads the title, the song description (its main guide) and the lyrics (their story); a song without lyrics is transcribed with Parakeet first. It also suggests the mood, weather, time of day and the recurring cast.
- Every drawn picture is made 4× sharper on your Mac for free (macOS 26) and saved 3840 wide, so slow zooms stay crisp.
- Each new picture is checked automatically for faults (stray text, extra fingers, warped faces).

## [1.23.0] - 2026-10-24

## [1.22.0] - 2026-10-24

## [1.21.0] - 2026-10-24

## [1.20.1] - 2026-10-24

## [1.20.0] - 2026-10-24

## [1.19.0] - 2026-10-22

## [1.18.1] - 2026-10-22

## [1.18.0] - 2026-10-22

## [1.17.1] - 2026-10-22

## [1.17.0] - 2026-10-22

### Added
- **Thumbnail text** (a dropdown in the "For YouTube" box, for music videos and looping videos): choose exactly what is written on the YouTube thumbnail — the title, the badge (e.g. "8 HOURS") and the line under the title — each on or off, in your own words or the app's. The thumbnail is drawn again as you type, and your choice is saved with the project.
- **Looping video: Preview.** Next to "Make the long video": the start (45 s), a song change (40 s) or the end (40 s) of the long video, made in a few seconds and played with sound — the scene, the music, the joins and the title cards exactly as they will be.

## [1.16.0] - 2026-10-22

### Changed
- **Looping video: "Back to back" replaces Automatic and is the default for several songs.** Every song plays in full and untouched — no fades, no overlap, no filtering — and the next one starts the moment the previous one's sound ends, so you hear all of every song. (Projects that used Automatic now play back to back.) **Crossfade** is a plain crossfade again (the length you choose).
- **Seamless loops:** every loop clip is searched for the stretch whose end matches its start most closely (in picture and motion), and that stretch is looped (at least 8 seconds), so the dissolve joins two nearly identical moments instead of the clip's last second and its first. The dissolve is S-shaped and longer (up to 3.2 s) when the moments differ more. A note rates the loop (excellent / good / fair / weak) and "Find the best loop" searches again; clips you already have get it the next time you open the project (unless you moved the markers yourself).

### Changed
- **Looping video: "Back to back" replaces Automatic and is the default for several songs.** Every song plays in full and untouched — no fades, no overlap, no filtering — and the next one starts the moment the previous one's sound ends, so you hear all of every song. (Projects that used Automatic now play back to back.)
- **Crossfade is a plain crossfade again** (the length you choose, equal-power), without the bass swap or S-curves.

## [1.15.1] - 2026-10-22

### Fixed
- **Automatic no longer lets two songs overlap while they are loud.** It measured many songs as "fading out" when they stayed at full volume until their last second, and started the next song 6 seconds early over them. Now each song's quiet ending and quiet opening are measured precisely: a quiet ending may sit under the next song's quiet opening, and between the end of one song's music and the start of the next there is about a second of breath — never two songs loud at once. Songs already listened to are measured again once, automatically.
- **Crossfade sounds like a DJ blend:** smooth S-shaped fades and a bass swap (the leaving song's bass is rolled off as the new one arrives), so the low end never clashes. Seamless uses the same.
- Silence is trimmed relative to each song's own level, so a quiet song keeps its quiet opening.

## [1.15.0] - 2026-10-22

### Added
- **Looping video: "Each song once"** (or "The song once" for one song) as a length: the video is exactly as long as the album, every song played one time in your order, with the joins you chose. The file is named after the video, the thumbnail badge says "FULL ALBUM" (or the song's length), the YouTube title uses the real length, and the chapters list every song.

## [1.14.0] - 2026-10-22

### Added
- **About the song** (first screen, and under "Setting & description"): your own words about the song. The app follows them when it writes what the song is about, in "Suggest 10 ideas for me", in the picture ideas and in the YouTube description. Looping videos get **About the music**, used by "Suggest scenes" and the YouTube description.
- **Shorts are ready for YouTube too:** next to each Short, a title, description (with the Short's lines), tags and #Shorts hashtags, plus a 1080×1920 cover (the Short's own opening frame with its title), with a "For YouTube" box on the Shorts page.
- Music videos: More ▸ **YouTube thumbnail & description** makes them before the video is made (they are still made with the video).

### Changed
- **Tags are checked for truth:** a tag naming a person, place or year that is not in the song's own words is dropped, and so are misleading words (sound effects, animation, official, lofi, loop…).

## [1.13.0] - 2026-10-22

### Added
- **Looping video: one song or a playlist of up to 100.** Step 1 is now "The music": add songs (or drag in many at once), drag to reorder, rename each (it starts as the file name). Songs are always played whole: the video plays them in order (and again from the top) until the length you choose is reached, and the song playing then finishes — so 60 minutes of songs that end at 61 minutes gives a 61-minute video. The exact length is shown before you make it.
- **Between songs:** Seamless (tight 3-second blend; the usual for one song), Automatic (the usual for several: listens to each ending and beginning — overlaps a song that fades out, leaves a 2-second pause after a clean stop, never fades in a song that opens with a hit), Crossfade (2–12 s) or Album gaps (0.5–5 s).
- **Even out the volume between songs** (on for several songs): each song is matched as a whole to YouTube's reference loudness (ITU-R BS.1770), with a safety limiter. **Shuffle each time the playlist repeats** (the first time through stays in your order; never the same song twice in a row).
- **Title cards:** None (the default), Only at the beginning, or Every song (the video's title, then each song's name as it starts, the first after the title has faded; a per-song switch). Drawn on top: the loop underneath never changes.
- **YouTube description:** with several songs, chapters for the first time through the playlist and a song list; with one song, no chapters. It never mentions looping or repeating, and the file is now named "<name> – <hours>.mp4".

### Changed
- The opening title screen of a looping video is now off by default (choose "Only at the beginning" to keep it).
- A looping video now ends when its last song ends (it is never cut off), then fades to black.
- Hundreds of songs need no more memory than one: songs are read a few at a time while the video is made.

## [1.12.0] - 2026-10-21

### Added
- **Projects** (first screen, the File menu, or Command-O): every music video and looping video with its picture, when it was last changed, what it cost and whether a video was made. Search by title, show only one kind, sort by date or name; Open (or double-click), Show in Finder (the finished video selected), Move to Trash (after asking; you can put it back), and "Open a folder…" for projects elsewhere. Looping videos can be opened again like any other project.
- **Looping video: "Choose the part that loops".** Green and red markers, nudges and "Play this part" on the loop clip; only that part repeats, and the loop preview updates.

### Fixed
- **A loop clip that turns into its mirror image (or cuts) partway through no longer flips the long video.** Generated clips sometimes flip halfway; every loop clip is now checked when it arrives (and older ones when the project opens). If it flips or cuts, the loop uses the longest part that faces the same way as your picture, and an orange note says what was found.

## [1.11.0] - 2026-10-21

### Added
- **A YouTube thumbnail and a search-friendly description with every video.** Next to the finished video the app saves "<name> – thumbnail.jpg" (1280×720, under 2 MB: the picture with the title set on its quieter side, away from the people and main objects, plus a small badge such as "8 HOURS" or "Lyric video"; the bottom right stays clear for YouTube's length label) and "<name> – YouTube.txt" (title under 70 characters with the strongest search words first, a description with the keywords in the first two lines, chapters every hour for looping videos or the full lyrics for lyric videos, 15–25 tags that are true for the video, and 3 hashtags). Written on your Mac by the local model, free, with a careful fixed version if it is not available. The looping video screen and the Video screen show the thumbnail with "Copy title", "Copy description", "Copy tags" and "Make them again".

## [1.10.1] - 2026-10-21

### Added
- **Looping video: "What moves".** For every new picture (yours or drawn) the app looks at it once (a fraction of a cent) and writes what should move and how, e.g. "waves rolling onto the shore, clouds drifting very slowly; the rocks, beach and trees stay still". You can edit it; it goes into the loop clip's instructions word for word, so your own pictures animate the right things.

### Changed
- The loop clip's instructions now ask for everything that would really move to move naturally, clouds and sky only very slowly (they drift one way, so slow drift keeps the loop's seam invisible), and people or animals only a little in place (walking would jump back when the clip repeats).

## [1.10.0] - 2026-10-21

### Added
- **Looping long music video** — a separate workflow, chosen at the top of the first screen. One song (any length) and one 15-second scene that loops seamlessly, made into a 1, 3, 8 or 12 hour video (or any length from half an hour) for study or background music:
  - the song repeats without a gap (silence trimmed at both ends, its last 3 seconds blended into its beginning);
  - a title screen with your own title (the song title by default) fades into the loop;
  - the picture is your own, or drawn from a scene you describe ("Suggest scenes" offers 10 calm scenes that loop well);
  - the 15-second HeyGen clip is made with a still camera and gentle, repeating motion, and its end dissolves into its start; Standard 768p (≈ $0.54 list) or Sharp 2K (≈ $1.50 list); you can also loop your own video. The screen shows the loop playing exactly as it repeats;
  - 1080p at about 1.7 GB per hour; the free disk space is checked first. Only about a minute of video is drawn, the rest is the same loop written again and again, so 12 hours takes about a quarter of an hour.
- **Earlier versions as thumbnails** under each picture: click one to use it again, ✕ to throw it away (replaces the "Choose saved artwork" menu).
- **"Draw the missing pictures, then make the video"** when you press "Make my video" with pictures missing.
- Timeline: **More ▾** (Split long sections, Restore automatic divisions) and right-click a lyric line for **Start a new picture here**.

### Changed
- **The Pictures screen stays usable while pictures are drawn or ideas written.** Only the picture being worked on is locked, and the selection no longer jumps. Anything you edit meanwhile is kept (before, a long task could overwrite edits made while it ran).
- **Making the video runs in the strip at the top** (Main video / Short 2 of 5, time, Cancel) while you keep working; a green "Your video is ready — Watch it" line appears when it is done instead of jumping to the Video screen.
- **Small and full-screen windows:** the buttons above the pictures are one row (Make all missing pictures, Make video clips for all pictures, More ▾); the timeline folds into a slim strip of coloured blocks in a smaller window (your choice is remembered) and opens fully in a tall window; the picture scales with the window; a wide window puts the words and the idea beside the picture.
- **"Shorts" are always called Shorts** ("Add a Short", "Make all 5 Shorts", "1080p + Shorts"); "clip" only means a video clip.
- The "Edit timeline" button is gone: the Pictures screen's own timeline has every tool.
- **Making a video with video clips is faster** (a test song went from 65 s to 42 s): each clip is now read from start to finish once instead of picture by picture.

### Fixed
- **Shorts captions no longer run off the sides.** Words stay inside the middle of the picture, clear of YouTube's buttons; a line that is still too wide (a very long word) is made smaller. A Short now has its own caption position and never borrows the main video's.
- In the "Pill" caption style, the word the pink highlight has just left no longer turns dark against the picture.
- A rare crash risk while making a video (the automatic camera's move was worked out by several drawing threads at once).
- Pictures with their own two focal points always travel from the first to the second (half of them went the other way).
- The frame held after a clip is taken from the clip's saved last picture (no video decoding every time the preview rebuilds).
- Files made in the last ten minutes are never cleaned up, so a picture or clip being made while you drag in another can never be deleted.

## [1.9.2] - 2026-10-21

### Changed
- **A smoother, more cinematic automatic Ken Burns.** Researched against how editing tools and documentary editors do it (a single move between a start and an end framing, constant speed with only a short ease at each end, restrained zoom). The automatic camera is now exactly **one steady move per picture in one direction**: it never goes up, then down, then across, and never comes back. The speed is the same in every picture (about 8% of the screen width per second across, about 4.5% per second closer): a short picture travels less far, a long one travels as far as the picture allows, a little slower. Pictures move from the first focal point to the second while closing in a little; a single subject gets a push-in (or pull-out). After a video clip the last frame starts on the full frame, exactly as the clip ended, and moves steadily in toward its main feature, leaning toward the second one. Shorts use a slightly faster speed. Moves you set yourself are unchanged. New tests check that every move is one-directional, constant in speed and stays inside the picture.

### Fixed
- **"All songs together" is a permanent record now.** What you have spent (pictures and video clips) is kept in a record outside the song folders, so it never goes down: not after an update, and not when a song is moved, re-planned or its folder is deleted. Songs already on disk are added to it automatically the first time. (A song whose folder was deleted before this version cannot be recovered.)

## [1.9.1] - 2026-10-21

### Added
- **Framing warning (never an automatic redraw).** When a picture is drawn, a free check on your Mac compares its layout with the picture before it; if the framing is almost the same, an orange warning shows under the picture and in the "Make all" summary. You decide whether to keep it or press *Try another picture*.
- **A named camera view in every drawn picture.** The prompt now asks for a specific view (low angle, aerial, wide, framed through something, over the shoulder, side-on, medium) that differs from the pictures on either side, instead of "a different angle".
- **Video clips are saved to the Pictures folder**, named after their picture ("2026-10-21 Song 007 clip 1.mp4"); videos you drag in are saved too. *Add my earlier pictures and clips to it…* now also copies old clips and includes the song that is open.
- **Shorts are part of the video by default.** "Also make short clips" is ticked by default; a new plan starts with suggested Shorts; if a song has none when you press *Make my video*, they are cut automatically. *Make Shorts automatically* works on older and open projects.

## [1.9.0] - 2026-10-21

### Fixed
- **A video clip no longer loops by default.** It plays once, exactly as made; the last picture then holds and the camera eases from the full frame onto the most prominent feature and travels to the second most prominent (features are found on the clip's last frame; once back in a very long part). Looping is now an explicit switch, with a smooth crossfade into the beginning. This applies to HeyGen clips and to videos you drag in. The camera move added in 1.8.0 *over* the clip itself was removed.
- **Video controls are back, and now cover generated clips too:** start/end trim with "Play this part", the repeat switch, and the camera controls ("Automatic" / "I choose the move", "Aim for me") stay available while a clip is in use. Trimming one clip in a back-to-back set closes the gap.
- **Paid clips could be lost or duplicated.** Splitting a picture no longer plays the same clip in both halves; joining pictures keeps both pictures' clips; Undo brings clips and the video cost back; a Short that starts in the middle of a picture plays the clip from the right moment; clip files are cleaned up when pictures are joined or removed.
- **A HeyGen clip is never lost if the app quits while it is being made:** the order is recorded the moment it is placed and collected on the next start.
- Needless preview rebuilds after every cost update are gone (the preview only rebuilds when something you can see changes).
- `release.sh` refuses to publish while a merge conflict is unresolved.

### Added
- **Progress strip at the very top of the window** for every long task, with a bar, elapsed time and Cancel; parallel tasks get a row each. A clip's bar is an estimate (HeyGen reports no progress). A green "Done — … cost $x" line shows afterwards.
- **Make video clips for all pictures** (one price confirmation first, refused if your OpenRouter credit would not cover it), and a cost confirmation before "Make all missing pictures".
- **Add my earlier pictures to the Pictures folder** (Pictures folder menu): copies pictures of songs made before 1.8.0, dated by when each was made.
- The timeline starts hidden on a small screen.
- `AUDIT.md`: what changed in each release since 1.5.4 and why, with the findings of a code sweep.

## [1.8.1] - 2026-10-21

### Changed
- **Each new picture is a new perspective on the same scene.** When a picture is drawn, the previous picture is sent as a reference: the new one keeps the same world (place, people, objects, season, art style) but shows it from a dramatically different camera angle, distance and framing, and shows what its own idea describes. The style guide is sent too when it is a different picture. Cost: about half a cent per reference (a typical picture with both is about 1.9 cents including the focal-point check).
- **Neighbouring picture ideas must look dramatically different.** The idea writer is told to change the subject, kind of shot (wide, low, aerial, detail, framed, silhouette), scale, colours and time of day from one picture to the next; ideas whose kind of shot repeats or whose words are too close to the previous idea are rewritten, and the story check has a fourth test for "too similar to the idea before". More varied viewpoints were added to the random looks.

## [1.8.0] - 2026-10-21

### Added
- **Two focal points in every picture idea, and a camera that travels between them.** New picture ideas name two clearly different things to look at, placed apart in the frame (shown under the idea as "The camera moves from … to …"); the drawn picture is asked to include both. After a picture is drawn, a tiny cloud check (about 0.006 cent) finds where each focal point is, and the automatic Ken Burns moves from the first to the second. For video clips, the prompt asks for the action and camera to travel from the first focal point toward the second (the first one animating as it goes), and the same camera move now runs over the clip and the frame it ends on.
- **A shared Pictures folder.** Every picture — drawn by the app or added by you — is also saved in `Pictures` inside your main Music Videos folder as "2026-10-21 Song title 007.png" (date, song, an ever-increasing number) so you can scroll through them. Each song keeps its own copy as well (a free clone on a Mac disk). *Pictures folder* button on the Pictures screen; the file name under each picture shows it in Finder.

## [1.7.2] - 2026-10-20

### Changed
- **The automatic camera makes one journey and never goes back and forth repeatedly.** It travels from one subject to the next; in a long section (11 s or more) it comes back once at the end. With three or more subjects it goes A → B → C and stops. (Before, long sections ping-ponged.)
- **Your own Ken Burns move is as big as the picture allows.** The view is now zoomed in as far as is sensible (up to 2.4×): *Moves closer* goes from a fairly close view to the closest, *Moves wider* the other way, and *Stays level* is a close, steady view that travels between your two points. A larger zoom always keeps both points inside the picture. The dashed frames shown while you place the dots match.

## [1.7.1] - 2026-10-20

### Changed
- **A new video clip is used straight away.** The moment a clip arrives it is switched on (with *Use this clip* as the default button, so Return accepts it); *Redo* or *Discard* are still there if you don't like it.
- **The automatic camera always moves, from one subject to the next.** The app finds the main subjects of each picture (people first, then other salient objects) and the camera travels from one to the next at a steady, visible pace — zoomed in on each (about 1.75×) — instead of drifting slowly. A picture with one subject moves from a wide view in on the subject. Long sections keep travelling back and forth between the subjects, so a picture is never left standing still. The frame after a video clip does the same: it starts wide (matching the clip) and moves in on the subjects. Pictures with a camera move you set yourself are unchanged.

## [1.7.0] - 2026-10-20

### Added
- **Picture ideas that move the story forward, checked by the AI on your Mac.** New ideas follow on from the previous picture's idea. After the ideas are first written and after every *Another idea*, a local "story check" fixes ideas that are physically impossible, don't follow on from the one before, or don't fit the song, and says what it changed. Ideas you edit yourself are never touched, and clicking a generate button doesn't run it.
- **Style guide picture.** The title card (or any picture you choose with *Use as the style guide*) is sent as a reference with every other picture, so the whole video shares one look. Measured cost: about half a cent per picture.
- **HeyGen video clips.** Ken Burns stays the default. Under each picture: *Make this a video clip* (5–15 s, the section's length), with the price shown first and the clip played back for you to approve, redo or discard; sections over 15 s hold the last frame and carry on with Ken Burns. *Make the whole section as video* chains clips back to back (each starting on the last frame of the one before), pausing after each so you can watch it. A cheap automatic check warns about physically impossible-looking clips (switch off in Settings). Real costs are shown in the green strip; the only limit is your OpenRouter credit.
- **A true-to-scale timeline at the top of the Song and Pictures pages.** Ruler + waveform, lyric lines at their real times, purple music interludes, pictures with thumbnails and **draggable borders** (snapping to lyric lines; Option = no snap; double-click to add, Delete to join), and **draggable Shorts** (move, resize, add, delete).

## [1.6.2] - 2026-10-19

### Fixed
- **All the lyrics are visible again on the Song page timeline.** Every line of the song shows in order under its picture, with its time and a play button; music-only pictures show a purple "♪ Music" block. Clicking a number on the strip scrolls the list to that picture.
- **"Start new picture here" can no longer wipe your other pictures.** A split may only add the one new cut; if it would change anything else it is refused with a message. The new picture's artwork starts as a copy of the picture it was split from, an **Undo** button appears right after the change, and your picture divisions are saved on disk as you make them (they come back after listening again or restarting the app). The confirmation now uses the exact time you chose.

## [1.6.1] - 2026-10-19

- Bug reports now send only the report text you can review and optional technical details; status checks keep the right report when a new report is added during refresh.

- Rebuilt the first-page picture and Shorts timeline with a shared time ruler, readable labels, zoom, playback cursor, and an expandable editor.
- Fixed stale timeline drafts overwriting newer artwork, camera and prompt edits; Undo now tracks later project edits, retains paid artwork and accounting, and cannot run during background tasks.
- Fixed joins at automatic boundaries. Explicit picture splits and joins now work across music and singing, preserve every other boundary, and never alter Shorts or source audio.
- Added independent first-page Shorts creation, suggestions, naming, start/end sliders, splitting and joining. Joining includes intervening audio and explains the three-minute limit. Picture divisions no longer silently create Shorts.
- Added Undo/Redo for timeline, Shorts and artwork edits, explicit reset wording, whole-word placement and split previews. Boundary drags save once when finished; save failures are visible.
- Drag picture rows using macOS drop targets to move or swap artwork, or use the labeled reassignment menu. Splits reuse artwork; joins and replacement keep previous pictures and videos selectable as alternatives.
- Fixed version changes waiting indefinitely for restart when the Versions sheet was still open.
- Added in-app version selection and rollback, persistent stay-on-version and skip/unskip controls, project and media backups, and automatic holding after rollback. Downloads require a checksum and validate the requested version and macOS compatibility.
- Fixed stale preview builds and incomplete preview cache keys; corrected audio synchronization during silent title-card pre-roll and serialized caption updates with frame rendering.
- Isolated song-listening caches, fixed stale copied audio, kept raw lyric formatting during boundary edits, and sanitized nested/unfinished stage directions and older saved captions.
- Hardened the undeployed bug-report relay with bounded request parsing, required rate-limit configuration, and quoted report text.
- Fixed both Shorts editors moving the opposite end at the three-minute limit, and rebuilt restored previews when undoing style changes.
- Hardened short-video trims, section indexing, and saved-artwork file cleanup. Updated the guide to describe the new controls.

## [1.6.0] - 2026-10-18

### Added
- **The song on a timeline (first screen ▸ Divide into parts).** Press *Listen to the song first* (about a minute; no pictures are made, nothing is spent) and the lyrics appear in song order with the time each line is sung, and every music-only break as a purple **♪ Music** block with its time and length. Cut between lines to add pictures; each picture's bar has **Split in two** and **Join with above**; **Split long verses** splits every verse over 30 s into pictures of 20–30 s. *Plan my video* reuses the listening. Once planned, thin bars on the right show which lines each Short covers.
- **Brackets are never shown.** Everything in [ ], { }, < > or ( ) — Suno tags, stage directions, backing vocals — is removed from the lyrics everywhere (captions, Shorts, picture ideas, the timeline). A tag on its own line still marks a new verse.

### Changed
- **One picture per verse and one per music break** is the new default (instead of "a picture every 15 s"). A music break over 40 s is split into equal pictures of up to 30 s; breaks under 4 s join the neighbouring verse; with no verse marks, each run of singing between two music breaks is a verse. The *A picture every N s* stepper is gone.
- Removed the *Add pictures from a folder* button (drag a picture into a part, or use *Make all missing pictures*).

## [1.5.4] - 2026-10-17

### Fixed
- **The start/end markers on the video-clip strip now follow the mouse.** Before, pressing on a marker made it run away to the end; now it moves exactly with the pointer and stops where you let go.
- **Video clips that repeat now loop smoothly.** The end of the clip dissolves into its beginning (up to 0.8 s) and playback carries on from there — no more hard cut back to the start.

## [1.5.3] - 2026-10-17

### Changed
- **Clearer, resizable video-clip controls.** The start/end panel is rebuilt: a large preview with *Play this part*, a taller picture strip with big grab-handles (START time above, END time below so they never overlap), and two cards — *Start of the clip* and *End of the clip* — each with the time in large type, a **Start here / End here** button (click a picture in the strip to choose the moment) and −0.5 / −0.1 / +0.1 / +0.5 s buttons. It re-arranges itself for small and large windows (side-by-side when wide, stacked when narrow).

## [1.5.2] - 2026-10-17

### Changed
- **The automatic camera move is clearly visible now.** The default sweep across the picture is closer in (about 1.45×) and travels roughly half the width of the frame while slowly zooming in, and the diagonal glides are wider too — obvious motion, still smooth.

## [1.5.1] - 2026-10-17

### Added
- **Choose which part of a video clip plays.** Under a video clip's picture box: a strip of pictures from the clip with a green **START** and a red **END** marker. Drag the start later or the end earlier (everything outside is dimmed); small −0.5/−0.1/+0.1/+0.5 buttons for fine tuning; the picture beside it shows the frame at the marker you moved; *Play this part* shows the chosen stretch; *Use the whole clip* resets. The default is still the whole clip. Used in the video, Shorts and the preview.

## [1.5.0] - 2026-10-17

### Added
- **Report a problem — and see whether it is fixed.** *Help ▸ Report a Problem…* (also a button in the Help window and on error messages). Anyone can send a report without an account; it arrives as an issue in the project's GitHub list. **My reports** shows *Received / Being worked on / Done ✓* plus the author's reply, and the app tells you at start-up when something you reported is fixed. Only the text you type and the app/macOS/Mac type are sent. The tiny relay that files the reports is in `relay/` (setup in `relay/README.md`); until its address is set in `scripts/release.conf`, the sheet offers *Copy my report* / *Open the bug page*.
- **Video clips instead of pictures.** Drag an MP4 or MOV into any part's picture box (or click and choose it). It plays while the part is on screen and repeats if shorter; works in the full video, Shorts and the preview. Clips are copied into the song's folder.

### Changed
- **Picture ideas are always bright.** The AI is told every picture must be bright, colourful and well lit (never dark, gloomy or night-time), the random time-of-day/weather choices no longer include night, fog or gloom, and every picture request ends with a brightness reminder.
- **Faster, more dynamic automatic camera.** The default move is now a quick sweep across the whole picture, edge to edge, ending on the subject, alternating direction from picture to picture (about one in five is a diagonal glide).

## [1.4.2] - 2026-10-17

### Fixed
- **The picture on the Pictures screen is widescreen (16:9) again** instead of a square, and it now grows and shrinks with the window (up to a much larger size).
- **The full-video Preview stays widescreen** after you have visited the Shorts tab.
- **Shorts: all the caption settings are always visible** — Title, Words (Pill, Pop, Big, Sweep, Surprise) and Colour (Hot pink, Sun yellow …) — and choosing one switches the clip to the lively style so the pink pill etc. always shows.
- **Better window resizing**: the picture list can be wider, and the first screen's left column adapts instead of keeping a fixed width.
## [1.4.1] - 2026-10-17

## [1.4.0] - 2026-10-17

### Changed
- **The Shorts page is now one screen with no scrolling** (designed in Claude Design, option A). Clips are **tabs along the top**. On the left: name + length pill, the whole-song map, a **Where it starts / Where it ends** switch with ONE large close-up under it (waveform, words, beats, purple music-only stretches), the nudge buttons and *How it finishes* for the end, and the play buttons (*Play the Short, Repeat, Browse the words, Make it ~30 s*, and *Sticks to*). On the right: the vertical preview, caption timing, the look (Lively/Simple, title, words, colour dots) and **Make this clip**. *Browse the words* opens the word-by-word timeline for finding a part (click to hear from there, then start/end the Short there).

### Changed
- **Shorts page rebuilt around two things: finding the part, and dialling in each end.** *Where it starts* and *Where it ends* each show a close-up of that end — waveform, the words, the beats (blue ticks) and the **music-only stretches tinted purple ("♪ music only")**. **Click or drag anywhere on the close-up and that end goes there**, and you hear it at once. The text says when the last word ends and how many seconds of music-only follow, so you can stop exactly where you want in an instrumental ending. Nudge buttons are plain: *◀ beat, −1 s, −0.25 s, −0.05 s, +0.05 s, +0.25 s, +1 s, beat ▶* (every press plays the result), plus *Hear the ending*.
- **Snapping you can see and choose.** *Markers stick to: Smart / Beats / Words / Off.* Smart sticks to word edges while words are sung and to the **nearest beat in music-only parts** (so an instrumental ending is no longer pulled back to the last word); Shift still turns it off. The coarse whole-song map no longer snaps while you drag (a few pixels there are seconds) and settles on a word or beat when you let go.
- **How it finishes**: *Quick fade, Slow fade (2 s), Stop sharply, Loop back to the start* — new fade options apply to both the picture and the music.
- Clearer buttons: *Play the Short, Play again and again, Start/End the Short here* (a card where you click on the word timeline, which also plays from that spot), *Hear the ending*.

### Changed
- **A new way to choose a Short: one timeline.** The song is shown whole, with its parts (the pictures) as coloured blocks on top and the waveform below. The **bright box is your Short, everything else is dimmed**: drag the box to move it, drag its edges to change the start and end. Edges **snap to the nearest word or line edge** within ~8 pixels (hold **Shift** for free movement), press a part block to select all of it, and a close-up strip below shows each word. Under it, the lyrics are listed **by part**: click a line to choose it, **press and drag across several lines** (the box follows), Shift-click to stretch, *Use this whole part*, *Make it about 30 seconds*.
- **See the words on the timeline.** A new **The words** strip under the waveform shows every word of the song in large type at the moment it is sung (scroll sideways; the words in your Short are highlighted between a green start line and a red end line). **Click a word to start the Short there, Shift-click to end it there.** The close-up waveform also writes the words on it when zoomed to 20 s or less.
- **Length guardrails.** A pill on the box shows the length (*29.9 s / 60 s*) and the box is outlined **orange under 5 s (too short), green 15–60 s (ideal), red over 60 s** with a message (a Short is still limited to 3:00).
- **Loop preview.** *Loop preview* (or **L** / **Space**) plays just the selection on repeat, starting 0.5 s early. The vertical preview shows YouTube's **safe zones** by default.
- Every Short now also gets a `.json` range file beside it: `clip_id`, `title`, `start_time`, `end_time`, `duration` and the exact times of the words in it.

### Added
- **Help on every screen, with an assistant that answers from the guide.** A **Help** button sits on every screen (and Help ▸ *Help & Questions…*). *Ask a question* answers in plain words using the built-in **guide** (21 sections covering every feature, including a list of what the app cannot do) **and what is on your screen right now** (which screen, what is missing, why a button is grey, costs, models, errors…). It is told to use only that information: if the app can't do something it says *"That isn't possible in this app"*, and if the guide doesn't cover it it says *"I don't know"* instead of guessing; button names it quotes are checked against the guide and a warning is added for names it can't find. *Read the guide* shows the whole guide with search. Tested on 28 sample questions (how-to, impossible, unrelated, screen-dependent).
- **More picture styles you can edit and add to.** 42 ready-made styles (28 new: Pencil Sketch, Impressionist, Film Noir, Pixel Art, Linocut, Sumi-e Ink Wash, Renaissance Fresco, …). *Picture styles* (first screen: *Look of the pictures*; Pictures screen: *Art style*) lets you press a style to use it, **edit any style's name or words permanently**, **add new styles with your own names**, delete styles, put one back to its original, and restore deleted ones. Saved in `styles.json` next to the settings.
- **"Suggest 10 ideas for me" for the setting/scene.** On the first screen (next to the setting field) and in *Setting & description*: the local AI reads the lyrics and offers 10 clearly different places/eras/moods; press one to use it, *Suggest 10 more* for more. `mvideo ideas lyrics.txt` does it from the command line.

## [1.3.1] - 2026-10-16

### Added
- **Picture costs always on screen.** A green strip across the top of every screen shows what you have spent on picture generation for this song (and how many pictures), **what drawing all the blank pictures would cost** (about the usual price per picture × the blank ones; it updates as pictures are added or made), what you have spent across **all your songs**, and your OpenRouter credit left (turns orange when it wouldn't cover the blank pictures). Each figure has a tooltip.

### Changed
- **Your verse marks cut the lyrics by default.** If you don't make any cuts yourself, the pictures and Shorts are now cut exactly at the verse breaks you typed (blank lines and tags like *[Chorus]*): one picture per verse. The *Divide into parts* screen shows those cuts, and your first click turns them into cuts you can change. Lyrics with no blank lines at all are still divided by the app, and so are lyrics where the breaks would make absurdly short pictures (shorter than ~6 s each). Going back to the Song screen shows your lyrics with the same blank lines.

## [1.3.0] - 2026-10-16

### Added
- **Setting and theme for every picture.** A new field on the first screen (and in *Setting & description* on the Pictures screen), e.g. *Brightly lit colonial Philadelphia*. The AI is told every picture must take place there (translating anything in the lyrics that doesn't belong into something that does), the description is written with it, and the setting is **stated explicitly at the front of every picture idea** and in the copied/generated prompt. `mvideo plan --setting "…"` does the same from the command line.
- **Randomness in every prompt, never the same twice.** Each section is dealt its own *look*: a time of day, a kind of weather and a camera view, drawn without repeats from shuffled lists, so neighbouring pictures never share them. The similarity check ignores the shared setting words, so prompts that are alike apart from the setting are still caught and rewritten. *Another idea* draws a fresh random look every time. In a test with a fixed setting, 17 prompts had no duplicates (most similar pair 19 % overlap).

### Added
- **Choose the camera move yourself (Ken Burns).** Under each picture: *Camera ▸ Automatic* (as before) or *I choose the move*. Then two numbered dots appear on the picture: drag **① green = where the camera starts** and **② red = where it ends**; dashed frames show exactly what the viewer sees first and last, and the picture glides between them. *Moves closer / Stays level / Moves wider* sets the zoom while it travels, *Swap start and end* reverses the direction. Used for the full video and for Shorts, and shown in the live preview.

### Changed
- **Dividing the lyrics is now a "cut the lyrics" screen**: coloured picture bars (“Picture 2 · 3 lines”), a clear “✂ cut here” line between every two lyric lines, click a bar to join pictures, plus *One picture per verse*, *N equal pictures* and *Start over*.
- **Pictures screen**: the “Song description and art style” drop-down is gone. The top area is a message plus plain buttons (*Make all missing pictures, Add pictures from a folder, Song description, Art style, Picture maker key & credit, Copy all picture ideas*); description and art style open in their own windows, and art styles are buttons you press. The bottom bar is just *Preview*, a small *1080p + clips* options button and **Make my video**, so nothing can cover anything else.

## [1.2.2] - 2026-10-16

### Added
- **Divide your lyrics into parts.** On the first screen, *Lyrics ▸ Divide into parts* shows your lines with a scissors button between them: click to start a new part, click again to join. **Each part becomes exactly one picture**, and Shorts are built from whole parts (grouped to about 30 s; a part much longer than a Short is split at its pauses) so a Short never starts or ends in the middle of a part. *Use my verse breaks* turns your blank-line verses into parts as a starting point; *Clear my parts* returns to automatic. In the text a part break is a line containing `---`. With no `---` lines the app divides the song itself as before. Parts are remembered in the project.
- **Go back to any step.** The **Song · Pictures · Video** steps at the top are buttons: from the finished video you can return to Pictures or to Song (title, lyrics and song are kept), and from Pictures back to Song or forward to Video once one exists. Nothing is lost by going back.
- **A song with a different name starts a new project.** Choose or drop an MP3 whose name differs from the one you are working on and the app starts a fresh video (the earlier one stays saved; *Open earlier project* brings it back). A file with the same name keeps the project; while you are only drafting, the title follows the file name until you type your own. If you change a song's title, lyrics or file, the main button says **Plan as a new video**, otherwise **Back to my pictures**.

### Fixed
- **Small screens (MacBook Air).** The progress bar for background tasks is now a strip above the screen instead of a panel floating over the buttons; the first screen's left column scrolls and its bottom bar shrinks to icons (then two rows) instead of overlapping; the Pictures screen's top area is limited to ~40 % of the window height and scrolls, and its top and bottom bars adapt; Shorts controls wrap; the window keeps itself inside the screen and can be as small as 860 × 560; dialogs scroll instead of running off screen.

## [1.2.1] - 2026-10-16

### Fixed
- **Gemma (language model) failing with “key … not found”** on a second Mac. Downloads never checked the server's reply, so a busy or blocking Hugging Face could hand back an error page that was saved as the model file. Downloads now check the server status, verify big files against Hugging Face's checksums (re-downloading a damaged one once), record what was downloaded, and an install whose files are missing, the wrong size or obviously not model weights is treated as *not installed* so the app offers the download again instead of failing during planning.

### Added
- **On-device models in Settings and on the setup screen.** *Parakeet Ultra* and the language model (e.g. *Gemma 4 E2B*) each show whether they are downloaded and how big they are, a live percentage while downloading, and Download / **Download again** buttons. A size picker (Small / Balanced / Best) chooses which language model is fetched.

### Changed
- **Shorts are saved next to the main video**, not in a `Shorts` subfolder (your chosen output folder, or the folder beside the project). Files are named `<Song title> – <clip name>.mp4` so several songs can share one folder. Shorts you already made stay where they are.

### Added
- **The music before the first words now gets its own picture and prompt.** When the first words start 3 s or more after the title card, the song gets a *Music before the words* section (shown after the title card until the first lyric), with a prompt that sets up the song's world. Music-only breaks and the outro are described in context too (the words before and after them), instead of one generic "establishing scene". Older projects get an **Add picture for the opening music** button on the Pictures screen (CLI: `mvideo add-intro <project>`); existing pictures stay put.
- **Every section's prompt is unique.** After writing, near-duplicate prompts (word overlap ≥ 35 %) are rewritten with the other prompts listed as "must differ from"; as a last resort a different time of day or viewpoint is added. "Another idea" also avoids all existing prompts, and a model echoing the style line at the start of a prompt is cleaned up.

## [1.2.0] - 2026-10-16

### Fixed
- **"Record it as it plays" stopped working after an update** even though *Screen & System Audio Recording* was switched on. macOS remembers that permission by the app's signature, and every build had a different ad-hoc signature, so each update invalidated it while System Settings still showed the old entry as ON. Builds are now signed with a fixed designated requirement (the bundle identifier), so the permission survives future updates. When macOS still refuses, a **Let's fix recording** window repairs it in three clicks (clears the stale entry, asks again, restarts the app); it is also under Settings ▸ *Fix recording permission…*. Updating to this version needs the permission granted once more.

### Added
- **In-app updates, made obvious.** A blue **“Update available — version X”** strip appears across the top of the window with *What's new*, **Update now** and *Later*. *Update now* downloads the new version, checks its SHA-256, installs it and restarts the app by itself, showing a progress bar and the current step. The Help and app menus have **Check for Updates…** (it becomes *Update to Version X…* when one is waiting), and Settings has an **Updates** section with the current version, status, last-checked time and a *Check for updates* button.

## [1.1.0] - 2026-10-16

### Fixed
- **Captions slightly off pace with the singing.** Every caption now follows a per-song timing offset that defaults to 0.06 s early (audiences read late captions as lagging), and the Shorts word pill now starts moving *before* each word so it lands on the onset instead of 0.1 s after it. New **Show sooner / Show later** buttons under the preview shift every caption of a song in 0.05 s steps; the setting is saved with the project (`captionShift`).
- Lyric timing for words the speech model missed now stays inside their own line instead of stretching across pauses; sung words hold for a natural length (from the other AI's alignment work, with its extra −30 ms offset removed so the caption offset is the single timing control).

### Changed
- **Much easier to use.** Every screen was reworded in plain language and every button, field and picker has a tooltip that explains what it does. A **Step bar** (Song → Pictures → Video) shows where you are, a green **next step** card says what to do next, and Help ▸ **Quick Guide** (also the `?` button, and shown on first launch) walks through the whole process.
- Pictures screen simplified: one "Picture maker" card (make all missing pictures, credit left), the song description and art style are tucked into a section that is closed by default, line-timing buttons are larger, and technical wording ("Reroll", model names) is gone from the main screens.
- Shorts editor reworded ("Cut my song into clips for me", "Choose the lines myself", "Try a different look", "Move to the nearest pause") with tooltips on every control.
- Settings reorganised: Where things are saved · Picture maker · Shortcuts & help.

### Added
- `scripts/bench/lag_scan.py` (checks a constant caption offset against acoustic onsets) and a hidden screenshot mode (`MV_SNAPSHOT_DIR`) for layout checks.

## [1.0.5] - 2026-10-16

### Added
- **OpenRouter image generation (`openai/gpt-image-2.5-sunburst` 16:9 Medium):** Enter your OpenRouter API key (in Settings or directly from the Plan screen) to generate individual section pictures, reroll any picture, generate all missing pictures, or reroll all pictures for the entire song (`--generate-images` in the CLI).
- **Live OpenRouter credit balance, cost estimates & persistent per-song total cost:** Displays your remaining OpenRouter credits alongside the estimated cost per image (`~$0.048`) and bulk generation cost, and persistently tracks and saves the cumulative USD spent on each song (`totalGenerationCostUSD` and `imagesGeneratedCount`) inside `project.mvproj`.

### Fixed
- **Silky-smooth, non-jumping Ken Burns camera engine:** Re-engineered `PhotoScene` with aspect-aware valid crop domain clamping, logarithmic (exponential) zoom interpolation (`z0 * (z1 / z0)^u`), perspective-coupled pan interpolation (`alpha = (1/z0 - 1/z(u)) / (1/z0 - 1/z1)`), and duration-scaled cosine S-curve easing so the camera never collides with image borders mid-shot, never stalls or whips across the middle, and never reverses zoom direction or jumps within a picture. Also smoothed beat-pulse envelopes (`0.045s` raised-cosine attack + exponential decay) and added cross-dissolve transitions.
- **Setup screen "Record Song Playing" layout stability:** Fixed the recording zone and live waveform meter so switching to **Record Song Playing** or actively recording a song never expands the left column vertically or horizontally.

## [1.0.4] - 2026-10-16

### Added
- **Live song recording, real-time transcription & automatic silence trimming:** Record any song playing on your Mac (via `ScreenCaptureKit` system audio) or from a microphone/audio input, watch Parakeet transcribe the lyrics in real time as it plays, and automatically trim leading and trailing silence when you stop. Includes one-click **Paste Over Lyrics**, **Auto-Transcribe**, and **Trim Silence** actions.
- **Automated 4–7 ~30-second Shorts when making the main video:** Every planned song now automatically partitions into 4–7 ~30-second Shorts cut at natural stanza breaks and vocal pauses (`Pipeline.autoShorts`). Leave **Also make Shorts (~30s)** checked when clicking **Render Video + Shorts** (or pass `--with-shorts` on the CLI) to render the main widescreen video and all 4–7 Shorts with AI-written opening hooks in a single pass. Also added **Auto-Make 4–7 Shorts (30 s)** and **Render All Shorts** buttons in the Shorts tab.
- **Curated visual style preset dropdowns:** Pick from 14 built-in art styles on the Setup and Plan screens (**Oil Painting**, **Acrylic Painting**, **Vector Image**, **Realistic**, **Watercolor & Ink**, **Studio Anime**, **Vintage Comic Book**, **Neon Cyberpunk**, **Charcoal & Gold Leaf**, **3D Claymation Diorama**, **Ukiyo-e Woodblock Print**, **Stained Glass**, **Retro 1970s Poster**, or **AI Auto**).
- **Clear on-screen progress bars & task cancellation everywhere:** Floating progress bar banner with percentage, elapsed clock, phase description, and **Cancel** button whenever any background task runs (rewriting song description, regenerating prompts, loading a folder of pictures, re-syncing lyrics, writing Short hooks, live preview preparation, and audio transcription/silence trimming), plus **Cancel** buttons on full video and Short renders that cleanly remove partial files.
- **Interactive Focal Point & 9:16 Short crop preview:** Drag the orange focal-point target directly on any loaded picture in the Plan screen to aim the Ken Burns camera pan and preview the dashed 9:16 vertical Short crop box, with an **Auto Focus** reset button.
- **Per-line lyric timing nudges & audition:** Play (`▶`) individual lyric lines in any section and nudge their timing (`−0.5s`, `−0.1s`, `+0.1s`, `+0.5s`) without re-running full alignment.

### Changed
- **Faster rendering & lower CPU overhead:** Replaced the `AVAssetWriter` polling spin-wait with an event-driven pending frame queue, cached the `t = 0` opening frame for looping Shorts, and deduplicated `TextBitmap` rasterization across repeated words in Shorts.
- **Single-pass audio decode & persistent waveform/beat caches:** 16 kHz mono PCM is decoded once in memory and `waveform.json` and `beats.json` are saved inside the `.mvproj` project folder for instant project reopening and Short scrubbing.
- **Beat-synced sub-shot cuts & vertical subject framing:** Dynamic Short sub-shots now snap cut times to detected musical beats and anchor horizontal pans to the detected vertical subject focal point (`focus.y`).

### Fixed
- **Karaoke word highlight drift:** Fixed substring matching on repeated short words within the same lyric line (`LyricLayer.buildRows`) by advancing past whitespace and matching anchored tokens first.
- **Resilient local AI prompt parsing:** Added a regex salvage parser and per-section fallback in `PromptWriter` so truncated or malformed LLM JSON output never aborts a video plan.
- **Project disk cleanup:** Replacing or removing a section's picture now automatically deletes unreferenced `full/section_*` and `thumbs/section_*` files from the project folder.

## [1.0.3] - 2026-10-16

## [1.0.2] - 2026-10-16

## [1.0.1] - 2026-10-16

### Changed
- Balanced tier now uses Gemma 4 E2B (faster, closer to the song's era than Qwen3-4B).
- Clear progress panel: percentage, bar, current task, step checklist, elapsed and time left (planning, rendering, setup, Shorts).
- One "Saving to…" button on the main screen sets the folder for all projects, pictures and videos.

### Changed (privacy)
- Releases are public; installer and in-app updater download anonymously (no GitHub account needed).
- App identifier is now com.drawsomerex.musicvideomaker; commit author is the GitHub handle only.
- Removed song-specific test scoring script and example text.

### Added
- Settings → Dock: add/remove the app from the Dock.

### Added
- Model benchmarks (`docs/model-benchmarks.md`, `scripts/bench/`) and hidden `mvideo align-check`; confirmed default model tiers.

## [1.0.0] - 2026-10-16
First release.

### Added
- **Two-step workflow:** plan (sync lyrics, split the song into sections, write a shared style + one image prompt per section), then load your own pictures and render. Projects are self-contained folders (`project.mvproj`, `audio.mp3`, `transcript.txt`, `lyrics_synced.txt`, `prompts.md`, pictures) that can be reopened and edited.
- **Exact lyric timing** from Parakeet Ultra word timestamps (4-minute song in under 3 s), aligned to your pasted lyrics; the on-screen text is always yours.
- **Rendering:** Ken Burns camera, feathered wipes/iris/blinds/push transitions, karaoke lyrics, title card, hardware H.264 at YouTube-friendly bitrate; memory-lean and thermal-aware for 16 GB fanless Macs.
- **YouTube Shorts (1080×1920):** pick lyric lines (click / shift-click / In / Out), waveform with zoom-to-scrub and audition, live preview with draggable captions and safe zones, hard 3:00 limit, whole-song mode that splits into parts under 3:00, dynamic style kit (title opening, pink word pill, calm motion, loop ending, optional closing text), 3-variant A/B renders, AI-written upload text.
- **Local AI:** works through oMLX (hidden headless engine, never touching your oMLX settings) **or** fully standalone with Swift MLX (`install_native.sh`: Parakeet Ultra 4-bit 0.46 GB + a Qwen model, tiers small / balanced / best).
- **Distribution:** `release.sh` publishes to GitHub Releases; `install.sh` installs on a new Mac; the app updates itself (checksum-verified).
- Folder choices for projects and finished videos; app icon; command-line tool `mvideo`.
