# Oracle

The proposed standalone personal intelligence engine is documented in
[its architecture and implementation plan](Backend/intelligence/README.md).
That document preserves the full supplied brief and explains ingestion, typed
memory, temporal context and isolation. It is planning documentation only;
no engine has been implemented, tested or connected to the active app.

A native iPhone reflection and contact prototype, evolved from Tribe. The bottom navigation is **Oracle, Discover/Friends, Messages, Profile**. Oracle opens by default.

Tap the centered orb to start an audio recording; tap again to save it to the profile. Recording expands the orb, increases its microphone response and adds a continuous edge vignette across the status area, content and tab bar. The phone control sits at the top left and the camera at the top right; both move upward as the orb expands. Every saved recording earns a local points boost and animates into the profile tab with a saved acknowledgement. The date, home settings, visible transcripts and separate recording tab are removed. Sound effects are preloaded, louder media-audio tones. The input route is configured while idle without running a microphone. Discovery records a local audio file before requesting speech recognition; transcription starts after capture stops. The camera opens facing the caller, reuses a prepared inactive graph when permissions were already granted, and adds the second camera only when dual mode is requested.

Questions open as a plain list with no categories or Done button; swipe the drawer down to close it. Selecting one places it beneath the orb and waits for audio, video or a live call. The list control has a live available-question count. Swipe a queued question left to remove it from the question box, or right to return it to the box. Listed questions can be removed by a left swipe. A single directional action cue appears after deliberate movement, with a restrained tilt and haptics. The private Questions button on the profile card keeps offered, removed and answered questions, with original text answers and source recordings. Removing a question never deletes an answer. Rejections persist per account without earning points, counting as answers or unlocking follow-ups. Older progress sidecars remain compatible. Saving a question answer presents the animated points and tier drawer after the save animation. Seven local demo tiers run from Seed to Evergreen. Authored follow-ups unlock as their parent questions are answered. Points use a local heuristic, not AI evaluation. Text answers and progress persist in per-account sidecars; media keeps its original question association and private audience.

Discover keeps **Found You** and **Waiting On**, their animal piles, counts and mutual-approval wrapping. A vertical page snap below the piles opens a smaller blue-violet search orb. Tap that orb to record and tap again to transcribe and send the spoken prompt; its single top-right chat button opens a text composer. Sending closes the composer and opens an animated loading drawer, followed by a vertically scrolling list of anonymized sample candidates. Swipe left to pass or right to approve; explicit buttons and accessibility actions remain available. The header search control jumps directly to the orb page. Discovery matching remains local demo behavior. New inbound offers and approvals have a bottom notification drawer and a tab badge; these are local demo notices, not push notifications. Tap or swipe right to the Friends Rolodex. Ready discoveries lead Found You; revealed entries leave that queue immediately and remain saved in Friends. Tapping a candidate or offer opens a two-sided shared-context card with approval lines to both avatars. A mutual yes enables a flip into the wrapped side; unwrapping reveals the profile with confetti, followed by three Toronto plans. Maps resolve actual places with MapKit, Details opens official venue pages, and Plan in chat opens an unsent venue-specific message draft. The plans also remain available on saved Friends profiles after the discovery is dismissed. These personas and matches remain local demo data.

Profiles retain the Editorial Today identity card, editable contacts, Share Profile, Settings and the three statistics on the reverse. Daily journal bullets appear above the raw Recordings section, newest date first, and link to the source at its cited time. Three clearly marked demo days use fictional speech recordings with exact, generated source cues. A real entry replaces the demo for its date. The authored knowledge paragraph and Integrations placeholder remain; broader context ingestion, AI scoring, remote matching and integration connectors are deferred. Video thumbnails, audio waveforms and mint AI-call tiles remain. Existing media and stored transcripts are retained. Messages gain twelve additive sample messages across four conversations for each active account, once.

Settings retain the existing profile editor, appearance, haptics and privacy controls. Contacts are editable in Edit Profile. **Dev** opens all bundled accounts; selecting one changes the app's active perspective, opens that profile and persists across launches. Oracle and Discover share the active account's Discovery state; other accounts use separate local sidecars.

Messages, Discovery and recordings do not synchronize between phones. Live calls stream microphone audio through the Mac service to OpenAI. Recordings and transcripts save on the iPhone; the Mac relay does not store them. Personal media, local configuration, backups and test artifacts stay local and ignored. Preserve the existing app identity, signing team and owner data during device upgrades; development defaults remain in `AGENTS.md`. Apple Developer Program administration and distribution remain deferred, and cloud CI is manual-only.

The detailed foundation and feature notes below document earlier Tribe iterations. This overview describes Oracle's current UI.

## Local live voice setup

Use Node 22 or newer and an OpenAI API project with API billing enabled. Create a secret key in the [API dashboard](https://platform.openai.com/api-keys). ChatGPT subscriptions do not provide API credit.

```sh
cd /Users/matthewlones/git/oracle/Backend
npm ci
/usr/bin/python3 bootstrap.py
open configure-key.command
npm start
```

The key helper accepts a hidden paste and saves it to ignored `Backend/.env.local` with owner-only permissions. Do not paste a key into chat or put it in the iPhone app. Bootstrap generates a separate local device token and ignored `Config/Oracle.local.xcconfig`. Rebuild the app after first bootstrap or a Mac hostname/token change. API key changes are read on the next call without rebuilding.

Keep the Mac service running and connect both devices to the same trusted Wi-Fi. Allow Oracle's Local Network and Microphone permissions on the iPhone. The USB cable is used for installation; calls also require the local network connection. Simulator connects to the service on `127.0.0.1`. The device uses the Mac's `.local` hostname and port 8787. This authenticated HTTP/WebSocket relay is for local development; internet deployment needs HTTPS and a user authentication service.

Calls use [GPT-Live](https://developers.openai.com/api/docs/guides/live) (`gpt-live-1.1`) with the official OpenAI SDK and PCM audio over [WebSockets](https://developers.openai.com/api/docs/guides/voice-websockets). Settings offer the model's supported voices plus accent and speaking-style preferences. The default is Ripple, Australian, Confident. Changes apply to the next call. `ORACLE_ROLE_INSTRUCTIONS` is an optional server-side instruction for the future role; currently callers choose the conversation topic. No profile history or contact data is sent. `store: false` disables stored Live sessions; OpenAI's normal API data policies still apply.

Calls play a local connecting tone, open with the active caller’s first name and current reflection question, and explicitly use the built-in microphone and speaker for the demo, including after voice-processing initialization. The startup greeting follows the official [GPT-Live greeting procedure](https://developers.openai.com/api/docs/guides/live-conversations#greet-before-the-caller-speaks). Only the active account’s bounded recent answers and journal notes are included; the authored demo portrait is separately labelled fictional. The same context and question reach both the live voice and delegated reasoning model.

The app icon renders the actual orb shader on opaque white. Regenerate it with `swift Scripts/generate_orb_icon.swift`; project generation preserves the artwork.

The orb ports the supplied [beUI voice-orb](https://beui.dev/components/agents/voice-orb) renderer to native Metal. It uses actual microphone and rendered speaker levels. Interrupted saves retain local audio tracks for recovery before removing them. Backend authorization/configuration checks run with `npm test`; audio mixing, transcript grouping, recovery and profile behavior have focused Xcode coverage.

## Daily journal processing

New audio and video recordings queue automatically after the original file is saved. The iPhone extracts compressed audio in bounded chunks, sends it through the authenticated Mac relay for timed transcription, and requests a factual summary with validated segment citations. AI calls reuse only the caller's timestamped transcript; assistant replies are excluded. No database is added to the Mac. Audio and transcript payloads are processed in memory there and are not logged or stored.

The iPhone keeps the original media, per-recording timed transcript, summary bullets, owner, date and processing status separately. `Documents/DailyJournal/` contains the private derived index. The baseline records the existing post IDs so old demo and personal recordings are not uploaded automatically. Failed jobs keep their source and any completed transcript; the journal's retry control resumes processing. Removing a source also hides its derived journal bullets. Existing journal records are not rewritten by indexing.

The current OpenAI transcription configuration uses `gpt-4o-transcribe-diarize` for segment timestamps and `gpt-6.2-sol` for cited summaries (`store: false`). The timestamp-compatible transcription model is in OpenAI's [compatibility period ending February 26, 2027](https://developers.openai.com/api/docs/guides/transcription); replace it before that date. The [OpenRouter transcription adapter](https://openrouter.ai/docs/guides/overview/multimodal/stt) is included, defaulting to `deepgram/nova-3`. To activate it, run `open Backend/configure-openrouter-key.command` and enter the key locally. This switches transcription to OpenRouter; live calls and summary generation continue using OpenAI. `ORACLE_TRANSCRIPTION_MODEL` and `ORACLE_JOURNAL_MODEL` can override the models. OpenRouter activation requires a key and is separate from the verified OpenAI path.

The bundled `Media/JournalDemo/` clips are original, fictional text rendered with macOS speech synthesis. They contain no personal recordings. Regenerate them and their exact cue manifest with `/usr/bin/python3 Scripts/generate_journal_demo.py` (requires macOS `say` and `ffmpeg`). Only these synthetic clips are exempted from the recording ignore rule.

## Current local profile and discovery demo

Matt Lones (`mattlones`) is the default account. A one-time owner migration selects the existing Matt account and updates its name and username, retaining every other account, original avatar, recording, message and preference. Subsequent Dev account choices persist normally. No recordings are reassigned between accounts.

The profile opens full portrait chapters, notes and source histories from its ellipsis controls; the landing page previews two days. Portraits and mutual-friend links are authored fictional demo content. The full Matt portrait explicitly identifies itself as a demo. Discovery reuses Waiting On's scroll arrival and horizontal-pan mechanics; incoming approval opens comparison/wrapping directly, and new discoveries are grouped in a scrollable notification drawer. Toronto activities attach a durable, structured card to a message only when Send is pressed. Their map uses Mapbox vector streets and real building heights in a cached, pitched snapshot; directions and venue details remain explicit external links.

The continuous native focus vignette reaches 22% black at the outer edge, decays over 62 points to a clear centre, and fades in/out over 250 ms. It covers the entire root, including toolbar and safe areas, without taking touches. Capture zoom keeps the latest gesture through startup and camera reconfiguration. The speaker audio pipeline remains unchanged.

## Reflection rewards and streaks

New question answers use 40 base points and ordinary reflections use 25. A duration-based demo multiplier ranges from 1.2× to 2×; the scorer can later accept a bounded quality assessment and explanation. Historical awards retain their original totals. The info button explains the planned quality, richness, depth and thoughtfulness criteria and identifies recording length as the current demo rule.

A streak counts distinct local calendar days with an eligible saved reflection or answer. Yesterday’s streak stays active until the end of today; missing a full day resets the count. Points and tiers are retained. Streaks appear on opened profile cards as an orange flame and count directly below the avatar. Every card reads that person’s saved reflection history, including when viewed by another account; the reverse-side statistic uses the same count. Home, reward drawers and friends-list rows do not display streaks. Calls with no caller speech do not complete a question or advance the streak.

Spoken discovery opens its drawer before awaiting local transcription. The drawer owns the pending memo and cancellation, and matching keeps its requested three-second minimum presentation inside that drawer. Incoming discoveries remain dismissible until unwrapped, including mutually approved outgoing requests.

Activity cards use native SceneKit snapshots of bundled [OpenStreetMap](https://www.openstreetmap.org/copyright) road and building geometry, centred on curated venue coordinates. Matte paper colours, softened building heights, an angled orthographic camera and soft shadows make these venue miniatures, rather than navigation maps. Source credit links sit below the artwork; no map-provider logo is embedded in the image. The extracted geometry and notices live in `MyApp/Resources/Maps` under [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). `Scripts/generate_toronto_maps.py` refreshes the ten public-data extracts intentionally; the app never queries a public Overpass server. Heights fall back to floor counts or an estimate where OSM has no height. Images are rendered once on a serial background queue and cached, so scrolling retains no live 3D map. The separate friends map keeps its existing Mapbox SDK and required attribution.

## Toronto demo plans

Each bundled profile receives three varied plans from ten venues: [AGO](https://ago.ca/visit/hours-location-admission), [Balzac’s Distillery](https://balzacs.com/pages/distillery-district), [Evergreen Brick Works](https://www.evergreen.ca/evergreen-brick-works/), [PAI](https://www.paitoronto.com/), [Snakes & Lattes Annex](https://www.snakesandlattes.com/annex), [ROM](https://www.rom.on.ca/visit), [TIFF Lightbox](https://shop.tiff.net/pages/contact), [Allan Gardens](https://www.toronto.ca/explore-enjoy/parks-recreation/places-spaces/beaches-gardens-attractions/gardens-and-horticulture/conservatories/allan-gardens-conservatory/), [Riverdale Park East](https://www.toronto.ca/wp-content/uploads/2021/09/8e97-EastYorkFINAL-web-AODA.pdf), and [Drom Taberna](https://www.dromtaberna.com/). Venue identities and locations were checked against these official sources on December 6, 2026. Cards link to current details rather than promising a time, price or reservation. Other profiles show compact shared plans and past activity rows. A check marks a plan done and persists it for that pair; private notes, source recordings and the full Oracle portrait remain owner-only. Contact fallbacks use invented @handles and [fictional Canadian 555-01xx numbers](https://www.cnac.ca/other_codes/555/555_line_numbers.htm), preserving saved contacts.

## Local iPhone checks

Use the shared **LocalDeviceChecks** scheme for focused on-phone checks. It runs
inside the existing signed app and does not require a separate UI automation
runner profile. Back up the app's Documents, Application Support and preferences
first, then compare them after testing and the final upgrade install. Keep the
current bundle identifier and signing team; do not uninstall or reset the app.

```sh
xcodebuild test -project MyApp.xcodeproj -scheme LocalDeviceChecks \
  -destination "platform=iOS,id=$TRIBE_DEVICE_UDID" \
  -parallel-testing-enabled NO DEVELOPMENT_TEAM=NC7493JR2A \
  -only-testing:MyAppTests/DiscoveryTests \
  -only-testing:MyAppTests/OracleDiscoveryTests \
  -only-testing:MyAppTests/TribeUIHardwareTests
```

Set `TRIBE_DEVICE_UDID` to the connected development iPhone's Xcode identifier.
These screen checks use isolated stores, native view geometry/scrolling and
screenshots for visual inspection. They do not claim automated finger gestures.
The separate UI automation runner currently lacks a provisioning profile on this
Mac; ordinary local builds, hosted checks and installs use the available app
profile. No Apple Developer Program enrollment change is needed for this route.
The legacy v1 book package remains available to its unit tests. The app ships
the supplied v2 articulated model and its native personalized renderer.

## Local media

GitHub tracks the code, app icons, fonts, nonpersonal Discovery artwork and
book resources. Personal photos, recordings, reference screenshots and
original ZIP archives are excluded by `.gitignore` and stay local. No Git LFS
download is required.

The existing local checkout retains those files unchanged. A fresh clone
does not include the personal demo dataset. To reproduce the full local
demo or run media-dependent checks, copy the account media into
`MyApp/Resources/Media/Accounts/` and the reference screenshots into
`MyApp/Resources/ref-images/` from your local backup. Keep originals at the
checkout root if desired; those files remain ignored. On-device journal
files are separate and are not changed by this repository setup.

## Run on a Mac

1. Open **`MyApp.xcodeproj`** in **Xcode 26 or newer**.
2. Choose **MyApp** and an iPhone simulator, then Run. The deployment target is iOS 18.
3. For the existing connected iPhone, preserve team `NC7493JR2A` and bundle identifier `com.evanjohnstone.myapp` and upgrade-install. Do not uninstall, reset or run fixture arguments on that device. A separate fresh app may use a different bundle identifier.

The friends map requires a public Mapbox token in the ignored local configuration described below. Live Oracle calls use the Mac service described above; other local prototype features do not require it. The audio capture screen uses the original MIT-licensed [VoiceRingKit from Libraries.dev](https://libraries.dev/voice-ring), vendored under `Packages/VoiceRingKit` at the revision recorded in its manifest. Xcode must have the Metal Toolchain component installed to compile the library’s lens shader. Its license is bundled under `Resources/Licenses`. The status bar belongs to iOS; the `retro.app` pill in the supplied captures is not drawn into the app.

The original foundation was authored on Windows. Mac validation for Friends and Discovery is recorded below. The supplied files contain five light tab screenshots, sheet/conversation captures, and two dark viewer captures; other dark screens use adaptive colors derived from those references. Physical-device haptics still require a device check.

## Put your media here

Use **`MyApp/Resources/Media/Accounts/`**. The folders already exist:

```text
MyApp/Resources/Media/
  accounts.json
  ReferenceMedia.json
  Accounts/
    evan/       # Current account, existing photos, supplied Matt reflection
    tristan/    # Avatar and reflection
    jiv/        # Avatar and both reflections
    juan/       # Avatar and reflection
  Discovery/
    Avatars/    # 48 supplied animal PNGs and stable shuffled manifest
```

The supplied reflection MOVs are preserved at the local checkout root. Compatible playback copies stay local under these account folders. For the original sample photos, `ReferenceMedia.json` uses cropped regions from your local, unchanged screenshots at runtime. These personal files are not included in GitHub clones. Some photos only exist as small or partially visible screenshot regions; supplying originals improves their quality.

Edit **`accounts.json`** to change names, handles, homebases, friendships, media, dates, and initial messages. IDs must be unique. Dates use ISO 8601, such as `2026-11-27T14:00:00Z`. Set `kind` to `video` for `.mov` or `.mp4` entries, or `audio` for `.m4a` voice recordings. Media folders are copied as folder resources, so adding files does not require new Xcode references.

Home scrolls vertically through individual posts, including every post on an author's selected day. Horizontal swipes change the day for that person. Daily reflections lead, with deterministic author/chronological ordering; this is a local feed rather than a recommendation algorithm. The pinned date menu changes only the focused author's day. Quick horizontal flicks preview the new date immediately; slow drags commit at settle. Each gesture snaps one post or one day. The majority-visible video autoplays during paging; offscreen/background/capture-covered players pause. A bounded pool retains the previous, current and two upcoming players, prerolls and decoded first frames. Reels fill the media area and have no play/pause or like buttons. Hold the center to pause or either broad side region for 2× speed; release resumes. The bottom scrubber retains its acquired touch above the track. The main player freezes at the acquisition frame while the thumb and coalesced miniature preview move; release commits one seek and resumes only after completion. Cancellation restores the original position, and rapid reacquisition preserves playback intent. A larger paperplane button opens a post-reference message above the scrubber; own-post deletion remains in its options menu. Horizontal intent is admitted before recognizing and commits a day only on release, without nested date scroll views. Capture remains the center toolbar action.

The catalog includes Tristan, Jiv, and Juan, with four supplied reflection videos, plus the supplied Matt reflection on the current account. Readable H.264/AAC playback copies live under their Accounts folders; the root MOV originals are preserved. Versioned, idempotent catalog migration removes the retired demo accounts, adds the new friends and reflections, and preserves current profile edits, own journal entries, comments, and note drafts. Deleted bundled posts stay deleted after migration. Messaging remains local on this device.

The 48 animal avatars from the supplied ZIP live in `Media/Discovery/Avatars`. Their manifest is shuffled once, so anonymous suggestions get a random-looking, stable assignment across cards, piles, and relaunches. The ZIP's separate moose reference is not included in those 48 types.

The manifest seeds a new installation. **Simulator only:** to reload an edited manifest, add **`--reset-demo`** under Scheme → Run → Arguments, launch once, then remove it. Never use this on the existing phone. This resets local journal state; imported files remain in the sandbox. **`--snapshot`** fixes the visible date to December 3, 2026, for reference screenshots. **`--light`** and **`--dark`** select appearance.

## Interactions and scope

- The center Record icon opens Library, Photo, Record, Audio, and Note. Swipe horizontally across the capture area to change modes. Photo/video previews stay dark while the surrounding drawer follows the app’s appearance. Photo taps capture a still; Photo holds start QuickTake video, and a right drag locks it until an explicit shutter tap stops it. A continuous single-touch recognizer retains shutter ownership outside its bounds. Native two-finger pinch zoom is available before and during video in Photo and Record.
- Video and audio use the same generously sized control position: tap to start/stop, or hold to record until release. A 140 ms hold starts recording; dragging upward off the video shutter zooms in, moving down zooms back out, and release stops. Video supports repeated double-tap front/back switching without ending the movie or microphone track. Optional front/back split recording uses MultiCam on supported hardware; the app explains when simultaneous capture is unavailable. Microphone levels drive a classic waveform with elapsed time below.
- Notes keep a fixed title/body hierarchy and retain unfinished drafts when switching modes or closing the drawer. Done publishes the note once and clears its draft. New notes keep text in an optional sidecar next to the image, allowing saved cards and shared images to follow light/dark appearance. Existing image notes remain readable. Background-photo and font-size controls have been removed.
- Only the newly selected toolbar icon bounces. The main toolbar stays out of the keyboard area while text composers follow the native keyboard safe area. Friends shows spacious profile grids grouped into editable circles. Create or rename a circle, drag profiles between groups, or use the accessible Move to action. Membership persists in a separate circles-v1.json sidecar; the three initial circles include 36 stable animal samples alongside existing friends, without changing real friendships. Tapping opens the profile; QR sharing remains available. Keys, invite counters, and Getting Started cards have been removed.
- Discover starts with three vertically stacked piles: **It's a match!** for ready connections, then **Found you** and **Waiting on** for requests still awaiting approval. Approved-by-both offers appear only in the top queue. The centered circular piles grow with their contents, without visible numeric counters. Stable scattered avatars have progressive depth blur; tapping fans the pile into a staggered drawer entrance. A separator places “Who'd you like to meet?”, Filters, and the inline Let’s Go button further down the scroll content. A single Filters drawer separates friends-of-friends, age, gender, and location. Let’s Go opens the same drawer style as the piles, with a brief search transition followed by anonymous local demo candidates.
- Browse vertically with native one-card snapping; cards follow and rotate with horizontal drags, accept short flicks, and spring back below the threshold. In search, swipe right to reach out and left to pass. In Found you, swipe right to approve and left to decline. Waiting on has only a left-swipe revoke action, plus a visible top-right revoke button and a lower button in its detail view. Passed candidates, requests, dismissals, preferences, and ready-match acknowledgements persist in a separate local discovery file. Revealed entries leave the piles after two viewings; unresolved entries remain until acted on.
- The top ready queue shows one snapped card at a time, with the existing tap-to-unwrap flow and native back route. No ready popup is shown. Mutual consent leads to the existing perspective turn and tear-to-reveal wrapping. The revealed profile and activity form a snapping vertical deck with peeks that can also be tapped, with Message actions that open the native conversation. Call is visibly unavailable; internet calling and calendar/event creation are future work. The golf image retains its pixel mosaic reveal. Reduce Motion substitutes restrained feedback for decorative movement.

Profiles place the avatar left and handle/name right, show location and optional editable age, retain Settings and Share Profile, and replace week rows/Recaps with the supplied 3D LeatherBook. Profile photos open with a native zoom transition into a fullscreen viewer that dismisses with a tap or drag. Your pencil action offers Photos, journal images, or Camera, all using the same pan/pinch crop editor with rotation and reset. Cropped avatars are orientation-normalized, bounded to 1024 pixels, and stored separately without deleting previous files or creating posts. Settings uses the same editor, and saving text fields preserves the newest avatar. Tap the engraved cover to open the rigged RealityKit animation into its textured paper reader. Long example transcripts are view-only placeholders, with recording headings that open actual media; right swipes return through the reader and profile. The lower reader content fades at the viewport edge. The local LeatherBook package includes all four original variants, material maps, Cinzel font/license, paper texture and animation. Geometry/materials are retained across opening, engraving runs off the main actor, idle spring work is skipped, and Reduce Motion opens directly to the paper.

Discovery and messaging remain local demo features. There is no remote recommendation service, real invitation delivery, or internet calling. Search filters operate on seeded anonymous candidates. The existing journal’s persistence schema is preserved, and discovery decisions do not modify its Friends list.

For continued prototype testing, an additive, one-time discovery migration tops up inbound and outbound history to four active offers each, including ready and pending examples. The ready queue draws approved offers from both directions. Existing requests and decisions remain intact. Each Let's Go search starts a fresh batch with rotating animal characters and independent offer IDs, so prior passes and requests cannot exhaust future searches. Filters continue to apply; result rendering stays capped at 12 visible candidates as more are consumed.

The chat composer has a native Camera, Photo Library, Files and From journal menu on the left, with a microphone and GIF action on the right. Hold the microphone and release to send, slide left to cancel, or tap for hands-free recording. Voice bubbles play with duration, progress and waveform; optional on-device transcription can be requested after sending. Starting another recording pauses voice playback. GIFs come from Photos, Files or paste, retain their original animated bytes, and must contain multiple frames; there is no online GIF catalog or sticker pack. Attachments persist separately under Media/Chat and never create journal posts. Older messages remain decodable when an attachment is absent or unsupported.

Discovery piles retain their lifted launch pose while the native drawer is open. Dismissing the drawer springs the remaining profiles back into place in reverse; cancelling an interactive dismissal keeps the drawer and pile state coherent. Removed entries stay removed.

The app vendors the original MIT-licensed [BorderBeamKit](https://libraries.dev/beam) under `Packages/BorderBeamKit`, adapts [img-fx](https://libraries.dev/image)'s pixel dropout renderer to SwiftUI Canvas, and adapts the MIT [SwiftUI Motion Library](https://github.com/BigTsung/SwiftUI-Motion-Library)'s card tilt, flip, and subtractive masking patterns. The perspective turn also uses a small native Metal paper-bend shader. Source revisions, the user-supplied Spud image, golf photo attribution, and the demo course contact source are documented in `Resources/Licenses/DiscoveryAssets.txt`.

Focused checks:

Capture crash follow-up: the iPhone crash reports and a hosted SwiftUI camera regression reproduced a duplicate MultiCam observer removal. Switching Record/Photo also exposed reattachment of a layer whose old FigCaptureSession was still detaching. Preview layers now remain owned until their disconnect commits, use one removal path, and are recreated for each replacement capture session; stale view attachments are rejected. All three physical iPhone 11 regressions pass: repeated SwiftUI preview removal, visible Record/Photo transitions, and a real one-second video followed by review/removal and retake. The test movie is discarded and the journal is never reset. `CaptureHardwareTests` skip on Simulator or when camera/microphone permissions have not already been granted. Use the `CaptureDeviceRegression` scheme for physical camera unit tests without provisioning a separate UI-test runner.


The earlier capture fix passed three physical iPhone 11 regressions. The approved feed/Discovery redesign passes 27 software unit tests, including migration/resource checks and generated audio/video continuity, plus all 20 standard-size Simulator UI flows across the broad run and focused reveal fix verification. The physical suite also exercises zoom, a camera flip, and split recording within one movie. No reset or fixture arguments are used on the phone. Six focused iPhone SE (3rd generation) UI flows also pass, covering Discovery piles/Filters, reveal peeks and chat routing, all-post feed snapping, new-account messaging, note draft recovery, and the date picker. The final signed Release was installed and launched on the connected iPhone 11. A before/after journal comparison confirms all 26 original own posts and current profile edits are unchanged. The temporary compact Simulator was removed after verification.

```sh
xcodebuild test -project MyApp.xcodeproj -scheme MyApp \
  -destination 'platform=iOS Simulator,name=iPhone 16e' \
  -parallel-testing-enabled NO \
  -only-testing:MyAppTests/DiscoveryTests \
  -only-testing:MyAppUITests/DiscoveryUITests CODE_SIGNING_ALLOWED=NO
```

### Existing app checks

```sh
python Scripts/validate_project.py
```

Optional development dependencies `tree-sitter`, `tree-sitter-swift`, and `openstep-parser` enable Swift syntax and project parsing. They are not app dependencies. After adding/removing Swift files, run `python Scripts/generate_project.py` to update the checked-in project.

On macOS with an installed iPhone simulator:

```sh
bash Scripts/test-ios.sh
```

The shared scheme includes journal persistence, resources, typography, adaptive note images, discovery decisions, and generated movie/audio continuity checks. UI tests cover light/dark tabs, capture and draft recovery, shared discovery drawers, native navigation, and messaging. Screenshots are attached to timestamped **`build/Journal-*.xcresult`** bundles. Open a result in Xcode and compare against **`MyApp/Resources/ref-images/`**. GitHub Actions runs the simulator checks on a macOS runner when pushed; that workflow has not been run in this session.

Check the reference size of **390 × 844 points**, a smaller iPhone, and larger text sizes. Verify keyboard dismissal, snapping interactions, sheet drag physics, VoiceOver, refresh, and haptics on an actual iPhone. Syntax parsing cannot validate these behaviors.

## Structure and references

`App/` is the entry point; `Models/` owns demo data and local persistence; `Design/` holds shared typography/components; `Navigation/` holds the tab shell and independent navigation stacks; `Media/` handles loading/import; `Features/` separates screens for future replacement.

Apple documentation used: [custom fonts](https://developer.apple.com/documentation/swiftui/applying-custom-fonts-to-text), [scrolling and paging](https://developer.apple.com/documentation/swiftui/scrolltargetbehavior), [sheet detents](https://developer.apple.com/documentation/swiftui/view/presentationdetents(_:)), [content-wide back navigation](https://developer.apple.com/documentation/uikit/uinavigationcontroller/interactivecontentpopgesturerecognizer), [PhotosPicker](https://developer.apple.com/documentation/photosui/photospicker), [sensory feedback](https://developer.apple.com/documentation/swiftui/sensoryfeedback), [MultiCam formats and budgets](https://developer.apple.com/videos/play/wwdc2019/249/), and [AVAssetWriter](https://developer.apple.com/documentation/avfoundation/avassetwriter).

The supplied fonts and reference images are unchanged. Only the requested SemiBold TTF is bundled as an app font.


## December 4 profile, circles and gesture update verification

The integrated update uses the supplied LeatherBook rig/resources, personalized Leather material binding, paper transcript reader and persistent editable Friends circles. Example transcript prose stays view-only. The compact touch regression exposed a zero first translation sample despite valid horizontal velocity; horizontal admission now handles that sample and uses the accepted touch hierarchy for native vertical scroll precedence.

Focused verification passed 42 software unit cases, five physical API cases, and 17 distinct UI scenarios across standard and compact Simulator runs. The final five compact feed cases and final two standard feed cases passed. The physical book loaded its rig in 3.01s and assigned its personalized material in 7.38s in Debug; no Release frame-rate claim is made. Physical hold/pinch feel and haptics still require a hands-on check.

The final signed Release was upgrade-installed and launched on the iPhone 11 without reset arguments. All 23 pre-upgrade Documents files remained byte-identical, with all 32 posts (28 own), existing Discovery state and saved preference values preserved. The complete pre-edit checkout and phone app-data backups are retained in the implementation chat's work directory.

## December 4 reel, chat and discovery feedback verification

Reels now use a bounded pool of actual prepared players, retained first frames and preroll; the majority-visible reel starts during paging. Center holds pause and broad side holds play at 2×. Video fills the media area, play/pause and like controls are removed, the larger paperplane clears the scrubber, and cached scrub previews follow the thumb with coalesced frame work. Chat adds voice recording/playback/waveforms, optional on-device transcription, native attachment sources and actual animated GIF imports. Discovery drawers reverse the pile launch on dismissal and preserve coherent state when dismissal is cancelled. The praised camera and deferred book presentation were not redesigned in this feedback round.

Across focused runs, 55 software unit cases, five physical iPhone API cases and 13 distinct UI scenarios passed, including five compact-screen scenarios. The physical warm-player host produced its first displayed frame in 0.121s and advancing playback in 0.322s in Debug; these are host measurements rather than a human gesture or Release frame-rate claim. Voice hold/send/playback/slide-cancel passed on the compact Simulator, and the actual chat recorder produced a playable attachment on the phone without publishing a post. The final test queries use stable recording identifiers and fully visible revoke controls. Earlier diagnostic failures remain in their result bundles; no tested case remains unresolved. Project validation, compilation, signed Release build and signature verification passed.

The final signed feedback Release was upgrade-installed and launched on the iPhone 11 after storage was freed, without reset or fixture arguments. A fresh backup included the user's latest post. All 28 pre-upgrade Documents files remained byte-identical, both Application Support files and both saved preference values matched, and the full journal state remained unchanged: 37 posts (33 own) and two messages. The earlier storage-rejected attempt also preserved all checked data. The complete pre-feedback checkout and fresh phone backups are retained. The original Simulator was restored and the temporary compact Simulator removed.

## Map, Crystal Drop and book v2 (December 5)

The friends map now uses the native Mapbox Maps SDK (pinned to 11.36.1) and a bundled, code-defined **Soft Atlas** style: warm land, blue water, quiet roads, selective green land use, and a dark palette. `FriendsMapSession` retains camera and filtering across Tribe/Discover/section navigation. Portraits select a friend card before opening a profile. Nearby portraits group by their projected screen distance and split as you zoom. The selected portrait stays separate. Manual positioning uses the same cartography; existing `map-v1.json` preferences and location authorization behavior remain intact. Friend positions are still explicit fictional samples, not live sharing.

Copy `Config/Mapbox.local.xcconfig.example` to `Config/Mapbox.local.xcconfig` and provide your own public Mapbox token. The local file is ignored; `Mapbox.xcconfig` supplies `MBXAccessToken` at build time. No navigation, place search or geocoding service is added. Keep the SDK's attribution and information/telemetry controls available. As checked on December 5, 2026, the Maps SDKs for Mobile tier includes up to 25,000 monthly active users free, then $4 per 1,000 in the next tier. Normal vector/raster tile use within the SDK is covered by its MAU pricing. This covers current development use; it is not an unlimited free service. See [current pricing](https://www.mapbox.com/pricing), the [iOS billing definition](https://docs.mapbox.com/ios/maps/guides/pricing/), and [account setup](https://docs.mapbox.com/accounts/guides/signup/).

### Discovery orb research and tuning

The source is [LerSent001/orb](https://github.com/LerSent001/orb), inspected at commit `8d1736e1fc5b41a5037b524403f35b7952b038f0`. The project identifies **Crystal Drop** as `blueDrop`, with flow index **20**. It is a procedural liquid-glass shader, not a physical fluid simulation. Its useful controls for this preset are speed, radius, contour deformation, zoom/warp, ridge/sharpness, shading, sheen/gloss, glass opacity, shell opacity, exposure, edge softness/glow and palette. Metal/chromatic-metal and particle-ribbon controls belong to other flows; increasing all controls indiscriminately would not improve this preset. The upstream audio mapping does not support Crystal Drop, so this integration does not invent an audio response or request microphone access for the effect.

The upstream MIT notice ships in `Resources/Licenses/LiquidOrb.txt`. The app uses a precompiled native Metal shader with the upstream 136-float uniform layout, not WebGPU, a web view, or runtime shader compilation. The native fork namespaces `metal::discard_fragment` for the current SDK and increases only the Crystal Drop contour gain from 0.11 to 0.30. The same gain feeds silhouette and refraction-normal calculations, keeping the glass edge consistent with the blobby outline.

| Parameter | Idle | Thinking | Entering |
| --- | ---: | ---: | ---: |
| Speed | 0.30 | 0.88 | 1.65 |
| Radius | 0.69 | 0.71 | 0.78 |
| Contour deformation | 0.18 | 0.38 | 0.65 |
| Warp | 2.65 | 3.70 | 5.40 |
| Ridge amount | 0.38 | 0.52 | 0.70 |
| Edge softness | 0.026 | 0.038 | 0.065 |
| Edge glow | 0.30 | 0.65 | 1.10 |
| Exposure | 1.10 | 1.20 | 1.32 |

The shared palette retains Crystal Drop's navy, cobalt, cyan and ice-blue colors. Sheen, gloss and glass/shell opacity retain the source preset's balances rather than all being maximized. A glow halo extends beyond the silhouette; the preview surface leaves room around the core so the halo is not clipped into a hard circle.

Discovery's two landing sections snap to viewport pages. The orb appears idle, activates once its page is mostly visible, and settles toward idle while scrolling away. Activation takes 420 ms, settling 850 ms, with quadratic easing. Interrupted changes interpolate from the displayed parameters. Shader time integrates speed changes to avoid a time/phase jump. Tapping increases energy and expands the orb to 4.8× with blur/fade before opening the existing native Oracle drawer. Dismissal restores the source orb and allows another entry. Query compose/review/results use idle, and actual query processing uses thinking.

The Metal surface bounds its drawable to 512 pixels on its longest axis, uses one render pass, and requests 60 frames per second. It pauses while offscreen, covered by the Oracle drawer, inactive/backgrounded, or under Reduce Motion. Reduce Motion keeps the source image still and uses a short entry fade. These choices bound work; they do not constitute a measured whole-app frame-rate guarantee. `VisualSystemsHardwareTests` records actual GPU duration separately from interaction timing.

### Personalized book integration

`TribeBookKitV2/README.md` is the source asset brief. The app imports the supplied articulated USDZ without flattening its hinge, and preserves the compiled `TribeStudio` environment. A lightweight native key/fill/rim studio rig is used by default. The starter ARView bridge is adapted to a native SwiftUI `RealityView`, with virtual camera and optional post effects disabled. The portrait well is physical recessed geometry. The name is a dynamically generated tangent-space normal map over matte leather; arbitrary names do not generate a new mesh. Real profile photos are downsampled before personalization, and the first model waits for that portrait rather than caching an early initials-only material.

A single reversible progress value aligns the orbited book during its first 30%, then opens its cover, approaches the viewer and brings in the native profile/book reader from the side. Opening takes 900 ms and closing 720 ms. Edge dragging scrubs the same timeline, including cancelled dismissals. Orbit yaw wraps to the shortest front-facing alignment; vertical tilt is bounded. Reduce Motion opens/closes directly. Stone, sage, dusk blue and terracotta are local per-person leather choices.

The model and personalized materials preload before mounting the live scene. The resource cache retains one mesh template and at most three personalized GPU materials. Normal-map math runs off the main actor, once per name/portrait/color/material-version key, not during animation. Personalized textures are 576×768. The fully opened reader removes its live renderer, remounting from cache for the reverse transition. The lazy friends library caches small personalized cover thumbnails and promotes only the selected book through the native matched zoom transition. It does not create a live 3D scene in every cell.

The new focused checks live in `VisualSystemsTests`, `VisualSystemsUITests`, and `VisualSystemsHardwareTests`. Software coverage checks clustering, selected-pin separation, exact reversible pose timing, dynamic normal-map personalization, real asset/material import, and finite Crystal Drop uniforms. Simulator UI coverage exercises map loading/camera return/selection, orb paging/entry/return, and book orbit/open/close. Physical checks use the owner's existing app identity and development signature, without reset or preference-changing launch arguments. A separately signed physical UI runner requires its own provisioning profile; do not treat host-renderer tests as automated human touch coverage.


### Verification of this update

The final focused coverage passes 20 software cases and all four Simulator UI flows across the broad run and the corrected library-settling check. The latter now waits for the cancelled close to finish before asserting that the book target is gone. Nine distinct physical iPhone 11 cases pass across focused runs: six model/asset checks, real Metal frames, a custom Mapbox load/snapshot, and a live personalized RealityView readiness check. The final book readiness check completed in 3.46 s with three scene-update callbacks. Actual phone display of the 3D book was also confirmed by the owner.

The Debug Crystal Drop physical GPU sample measured 9.707 ms median and 10.427 ms p95 at its bounded drawable. The map loaded in 0.461 s in that focused run. These are renderer measurements, not a guarantee of whole-app frame rate. The animated hosted book probe remains unreliable on iOS 26.5: its main-thread waits stall in CoreRE frame pacing, so the committed hardware check covers live readiness and the Simulator tests cover orbit/open/close/cancel. Standalone phone gesture confirmation is requested separately. Do not claim automated physical animation coverage.

The signed Release build and strict signature verification pass. It was upgrade-installed and launched on the owner's iPhone without reset, fixture or preference-changing arguments, retaining bundle `com.evanjohnstone.myapp` and team `NC7493JR2A`. All 59 pre-upgrade Documents/Application Support files remained byte-identical, and all existing saved preference values matched. Compared with the initial backup, the journal, profile edits, media and sidecars are preserved. Discovery's normal replenishment added six offers without changing or removing any existing offer or decision. Mapbox added its own SDK preference identifiers. Backups, test reports, device captures and the provided visual references remain local and ignored.

## Current demo refinements

New recordings earn a duration-based multiplier: 1.2× below 15 seconds, 1.4× from 15 seconds, 1.6× from 30 seconds, 1.8× from one minute, and 2× from two minutes. The info button describes the eventual quality, richness, depth and thoughtfulness assessment and identifies recording length as the current demo rule. Historical awards and totals are retained.

Presentation-only streak histories put most demo accounts in the twenties. These dates are separate from actual awards and expire under the same missed-day rule; subsequent real reflections can extend them. No points or private recording history are fabricated.

The call audio graph prepares alongside the GPT Live handshake, without an extra health round trip. Ringback ends on the first audible assistant output rather than on transport readiness. The preview identity includes its camera instance, so adopting a prewarmed camera also replaces the coordinator and zoom callbacks. Tap-started video supports subsequent held-shutter zoom as well as preview pinch.

Discovery uses animal names, taller readable comparisons, visible scroll indicators, a three-second minimum matching presentation, a brief Poke sent acknowledgement and the original confetti pop. The matching delay is intentional demo presentation and does not affect GPT Live calls.

First reveals show full-size activity cards, with the same paired suggestions available as compact expandable rows on a friend’s profile. Profile Notes, What Oracle knows and Source files headings use a larger hierarchy than journal dates. Social contact links use Instagram and Snapchat vector glyphs. Generated placeholder handles omit demo/dotted suffixes; existing actual contacts take precedence and can be replaced with verified handles when supplied.

Each fresh app launch starts an eleven-question demo session. Answers and dismissals reduce that session’s count; answered questions, source recordings, points and dismissal history remain durable. Unanswered follow-ups take priority, with earlier prompts available again when needed to refill a new session. Profile notes preview one bullet with at most two lines per day; “… Read more” opens the complete notes at that day.


The Integrations hub lists the nineteen services in the supplied reference plus journals/files. File imports work for ChatGPT and Claude conversation JSON/ZIP exports, Instagram/Meta JSON exports, and supported text, Markdown, HTML, PDF, CSV, ICS and ENEX files or folders. Apple Calendar and Reminders offer permission-based list selection and a local import; other providers use exports rather than an OAuth connection. Existing demo records are hidden and excluded from live-call context.

Imports live in Documents/OracleIntegrations, isolated by owner and provider. Original selected exports are retained with file protection, separate from normalized readable text. An atomic index points to complete import versions; failed imports preserve the prior version. Repeated record IDs are deduplicated. Import selection is capped at 100 MB, expanded text at 100 MB, 1,000 text files, 3,000 indexed records per import and 6,000 current records per provider; the UI indicates when more text remains in the saved export. Calendar imports cover the past year and next 90 days. Users can inspect/search imported text, remove a provider’s local data, or toggle its use in Oracle.

Enabled real imports contribute at most six bounded, source-labeled samples to the current owner’s GPT Live and delegated context. ChatGPT and Claude JSON indexing includes human messages only; assistant output remains in the original archive. This is a local ingestion and context proof, with authenticated background sync, full retrieval and backend storage left for the backend stage. No personal export or account token belongs in Git.

Integration actions use the shared outlined style, with export settings before import. Demo-preview controls, demo source cards and device-storage captions are hidden. Existing import data is retained. Reveal confetti resolves its origin from the actual revealed card’s bounds rather than a screen-height estimate.
