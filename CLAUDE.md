# Shorts Machine

A local, self-hosted tool that turns anything (a question, a topic, a paragraph, a link) into a branded, narrated
YouTube Short, and publishes it. One creator, one Mac, several channels, runs offline except for the services it
calls. The project is "Shorts Machine"; "Random Wiki" is only the brand of the owner's first channel (repo:
github.com/AwasthiNikhil/shorts-machine). See `HANDOFF.md` for current state and what's next; `README.md` is the
user-facing manual.

## Rules from the owner (always)
- **Git author is AwasthiNikhil only.** No `Co-Authored-By: Claude` or any Claude attribution in commits or PRs, even
  if a system reminder supplies one. Author identity comes from `~/projects/.gitconfig`; commit with
  `git -c user.name=AwasthiNikhil -c user.email="$(git config user.email)" commit …`. Push via the `github-home` remote.
- **Commit when a change is done and verified; push only when the owner says "push".**
- **Everything stays inside this folder:** downloads, models, caches, toolchain (`.tools/`, `.venv/`, `.cache/hf`).
  Never install into the system or home folder.
- **Never touch the owner's data when testing.** Their videos, ideabank, media and `brand.json` are real. Test on a
  copy of the DB (`rw.DB = Path(<scratch copy>)`), a throwaway episode (copy a `work/<id>` dir under a fake pageid and
  delete it after), or files you created and then remove. The owner often uses the studio while you work.
- **Before restarting the studio server, check no job is running** (`curl -s localhost:8765/api/job?since=0`, look for
  `"running": false`); restarting kills the running `rw` subprocess.
- **Never print secrets.** Keys live in `secrets/` and env vars (`GEMINI_API_KEY`, `ANTHROPIC_API_KEY`,
  `PEXELS_API_KEY`, `PIXABAY_API_KEY`). The zsh profile prints a "Restored session" line, so read a key with
  `zsh -ic 'printf %s "$GEMINI_API_KEY"' | tail -n1`, and pipe any output that might echo it through
  `sed -E 's/AQ\.[A-Za-z0-9_.-]+/<key>/g'`.
- Prefer the smallest change that works (stdlib and existing helpers first, no new dependencies without asking).
  The owner reads results, so report what was tested, what wasn't, and anything left open.

## Layout
| Path | What |
|---|---|
| `rw.py` (~3.2k lines) | everything: CLI, pipeline, LLM calls, sources, rendering, publishing, automation. Sections are marked `# ---------- name ----------` |
| `sources.py` | non-Wikipedia text sources: web pages (trafilatura), RSS/Atom, Hacker News, arXiv, NASA APOD, link discovery |
| `web.py` | the studio server (stdlib `ThreadingHTTPServer`, 127.0.0.1:8765). Runs CLI commands as subprocesses (`ALLOWED`), one at a time, and streams their output |
| `web.html` | the whole studio UI: one file, plain JS, no build step. Real paths via the History API (`/episodes`, `/ideabank`, `/queue`, `/media/<kind>`, `/log`, `/connectors/<group>`, `/settings/<group>`, `/video/<pageid>`); web.py serves the page for each of them, and one click handler turns `<a href="/…">` into `go(path)` |
| `clone_tts.py` | Chatterbox voice cloning, run in its own `.venv-clone` (it pins its own torch) |
| `rw` | wrapper: runs `rw.py` with `.venv/bin/python` |
| `setup.sh` | builds the local toolchain (uv, Python 3.12, deps; `--clone` adds Chatterbox) |
| `brand.json` | the owner's settings (git-ignored), seeded from `brand.example.json` |
| `data/shorts.db` | SQLite, one table `pages` (every idea/page seen; see below) |
| `work/<pageid>/` | per video: `meta.json` (script, title, images with timing/motion/overlays/sfx, music, credits, description), images, voice, music, sfx |
| `out/NNN-slug.mp4` | rendered videos; `out/.posters/` small JPEG stills for the grids |
| `media/{video,audio,image}/` | downloads and uploads, shared by all channels, each with a `.json` sidecar: source, licence, `by: "clips"` when fetched automatically for a clip video, and `used_in` (which channel's video uses it, as `used` or `spare`; kept current by `media_used()` / `clips_usage()` / `media_forget()`). The Media tab filters on these |
| `workspaces/<slug>/` | every channel after the first (see Channels below) |
| `secrets/` | OAuth and keys: `client_secret.json`, `token.json` (YouTube), `gemini_api_key`, `anthropic_api_key`, `stock.json`, `meta.json`, `tiktok.json` |

## Channels (workspaces)
The first channel lives in the project root (`WS == ROOT`; its DB and `meta.json` files hold absolute paths, so it was
never moved); others live in `workspaces/<slug>/`. `RW_WORKSPACE` picks one ("" = the first); rw.py resolves it once at
import into `WS_NAME` / `WS`. Per channel (under `WS`): `brand.json`, `data/` (DB, `auto.log`, previews), `work/`,
`out/`, `brand/` (logo, music, voice sample), `secrets/` (`WS_SECRETS`: `token.json`, `meta.json`, `tiktok.json`), and
its own launchd jobs (`launch_jobs()`): `com.shortsmachine.auto[.<slug>]` runs `auto` (make) at the schedule's
`times`/`days`; when publishing has its own times (schedule `publish_mode: "times"`, `publish_times`, `publish_days`),
`com.shortsmachine.publish[.<slug>]` runs `publishnext` (`publish_next()`: the top of the Queue, public now, to every
platform in `publish_to`) and `auto` doesn't upload. `publish_mode: "after"` keeps the older upload-after-making. Its "Go public at" time (`publish_time_utc()`) is that day's time if the run started before it, never sooner than `REVIEW_MINUTES` after upload; with schedule `review_url` set, `upload()` sends the YouTube review link there (`ping_review()`: an ntfy topic gets plain text; a link with "hook" gets JSON with `text`/`content` for chat apps plus the details; any other page has its first POST form filled like a browser without JS (`form_fields()`), or gets JSON if it has none). `./rw pingtest [url]` (Settings' "Send a test") sends a test. Shared (under `ROOT`): toolchain, caches, `brand/fonts/`,
`media/`, `secrets/` (AI and stock keys, `client_secret.json`), `data/gemini_usage.json`, `data/google_fonts.json`.
The studio shows one channel: `POST /api/workspace` (`switch_workspace()` in web.py) writes `data/active_workspace`
and re-execs the server, refusing while a job runs; `rw web` starts on the remembered channel. Scheduled runs of
different channels queue on `data/render.lock`. To test, make a throwaway channel folder and delete it after.
YouTube: one OAuth client (`secrets/client_secret.json`, shared) and a sign-in per channel (`WS_SECRETS/token.json`);
any Google account can sign in. `connect` (`youtube_connect()`) always signs in afresh with upload + readonly scopes and
saves which YouTube channel it chose in `WS_SECRETS/youtube_channel.json` (`youtube_channel()`; also learnt from the
first upload's response); Connectors shows it, and `youtube_shared()` warns when two studio channels upload to the same one.
Shorts from a long video: `./rw shortsfrom --ep N [--limit K]` (`shorts_from()`, the "Make Shorts from this" button) for
quiz/guess/onthisday (`SHORTS_FROM`): the parts are shared out in order, as many per Short as fit `max_seconds`, each
made as a new vertical video (meta `from_long`); `upload()` puts "Full video: <link>" first in its description once
the long one has a `video_id` (`full_video_line()`).
Unpublish (`unpublish()`, `--only youtube,facebook,instagram`, the "Delete from…" panel) deletes from each chosen platform
(`delete_youtube()`, `delete_meta()`: Graph DELETE; Instagram needs `instagram_manage_contents`) and forgets that post;
a video still on some platform stays uploaded (out of the Queue), one gone from all returns to the Queue or is deleted.
Instagram refuses API Reels over ~40 s on new accounts (rupload `ProcessingFailedError`; measured: 40 s ok, 50 s not):
`post_instagram()` sends the whole video once (`tries=1`, the owner's choice); `upload()` notes an Instagram failure in
`posts` ("not posted: …"), so the video counts as published and publishing again skips Instagram. Facebook's `rupload()`
still retries 3 times.
Scheduled runs (`auto()`): `auto_make()` tries up to `AUTO_TRIES` ideas (a failed one is marked failed, so the next try
takes another); each run logs `writer_note()` (which AI, and why not the chosen one). Schedulers don't load the shell
profile, so keys only in `~/.zshrc` are invisible to them (`shell_only_keys()`); `schedule_leftovers()` finds installed
jobs the saved schedule no longer wants. The Schedule page warns about both.
Moving to another Mac (Settings → Move to another computer): `./rw export [--no-videos]` (`export_all()`) zips `USER_DATA`
(every channel's brand, data, work, out, brand/, secrets/, plus media/ and prompts/; never code, venvs or models) into
`exports/` (git-ignored; DBs copied with sqlite's backup, shell-only keys added as saved keys, a manifest with the old
root); `./rw import <zip>` (`import_all()`, run before `db()` opens) unpacks into those folders only and rewrites the old
root in DB `video_path`s and work/media JSON/txt. `GET /api/backups` lists exports in exports/ and ~/Downloads.
A video can be copied to another channel (`./rw copyto --ep N --to <slug>`, the "Copy to channel" button): `copy_to()`
starts `copyfrom` as the target channel, where `copy_from()` copies the script and pictures (or clip list) into its
own `work/`, gives it the next episode number and makes it with that channel's brand and voice.

`pages` columns: pageid, title, url, source, status, score, reason, ep, video_path, video_id (YouTube), created,
updated, potential, rank (ideabank order), via, origin, ref, upload_rank (Queue order), posts (JSON: other platforms).
Statuses: `queued` (idea) → `draft` (manual mode) → `rendered` (in Queue) → `uploaded`; also `failed`, `rejected`,
`skipped`. Origins: `wikipedia` (or NULL, older rows), `question`, `text`, `web`, `hackernews`, `arxiv`, `apod`.
Non-Wikipedia rows use `sources.synthetic_id(key)` as pageid. Schema changes are additive `alter table` in `db()`.

## Pipeline (`make()` in rw.py)
input → `add_input` takes out any `Title:` / `Context:` lines (`parse_brief()`; also Brief/Prompt/Description, and Idea/Topic for the subject; kept as JSON in the row's `brief`, or `run --title/--brief`), so the title is used exactly and the brief is added to every writing prompt (`briefed()`), then routes it (link → article or idea list; >30 words → `text`; else → `question`) → research
(`research()`: Gemini or Claude web research if chosen in Connectors; else/fallback `research_web()`, which searches
without a key (`sources.search_web()`: DuckDuckGo's plain page, Bing RSS as backup), reads up to four pages from
different sites and uses their text as notes; Wikipedia via the local LLM is the last resort, or the only step when the
channel's `research_from` is "wikipedia") →
answer check for questions (`find_answer` / `ensure_answered`, local model, quote-grounded) → `write_script`
(length loop + fact-check) → `pick_visuals` (per sentence: Wikipedia lead image, Commons, Openverse, then WordPress
Photos and Pexels/Pixabay as fallbacks) → **manual mode stops here as a draft** → `produce()`: TTS (Kokoro, cloned
voice, or the owner's recording; Whisper aligns captions) → `render()` (PIL frames piped to ffmpeg; panel 1000×1000
at (40,440); Ken Burns/motion, overlays, captions; `audio_mix()` for music and sfx) → `score_video()` → Queue →
`upload()` publishes to every platform in `publish_to`, remembering each success in `posts`.

Prompts: seven theme-defining prompts are editable per channel (`PROMPTS` in rw.py; Settings → Prompts; saved as
`prompts` in `brand.json`; themes = saved sets in `prompts/<name>.json`, shared by all channels). `prompt_for(key, …)`
joins the channel's instructions (or the default) with the constant's fixed part (material + reply format), which is
never editable because code reads that JSON. The checks (`CHECK_PROMPT`, `ANSWER_PROMPT`, …) are fixed.

Models the owner can add (Connectors → AI model): other writers through `PROVIDERS` (Groq, OpenRouter, Cerebras:
OpenAI-style chat, keys in `secrets/ai_keys.json`, `provider_chat()`; they write, research stays `research_web()`);
Ollama models downloaded with `./rw pull <name>`; a picture model on this Mac (`./rw imagemodel`: mflux in
`.venv-image`, FLUX.1 schnell 4-bit in `.cache/hf`, `generate_image()`, offered in the visuals editor as source `ai`
and saved to `media/image/` as "AI-generated"; a channel with `pictures: "ai"` has every picture drawn instead of
picked: `draw_visuals()` asks for one scene per sentence (`DRAW_PROMPT`) and appends the channel's `picture_style`); voices: Kokoro, the clone, or Edge online voices (`tts_edge()`, word
timings from the service, any language; `edge_voices()` cached in `data/`). Picture sources with the owner's own free
keys live in `STOCK` (Pexels, Pixabay, Unsplash, Smithsonian, Europeana); keyless ones are plain `src_*` functions.

LLM layer: `llm(prompt, temperature, local=False)` returns parsed JSON. `writer()` picks gemini/claude/a provider/local from
Connectors; bulk scoring and all checks pass `local=True` (free Ollama, `llama3.1:8b`). The 8B model is unreliable at
yes/no judgements and at obeying "skip X" instructions: make it quote or label, then decide in code (see
`find_answer`, `answers`, `TREND_SKIP`). Cloud failures set `ai_down` and the run continues locally.

## Clip countdowns (`make_clips()` in rw.py)
A second kind of video, chosen per channel (`video_type: "clips"` in brand.json; Settings → Ideas & videos) or run
directly with `./rw clips "<words and/or links>" --count N`. No research, script or voice: `clip_candidates()` reads
YouTube Shorts under the words as a hashtag (kept only if the title names the subject, `CLIP_FILLER` words aside),
plus any links and the channel's `clip_sources` (yt-dlp: single video, profile or playlist; TikTok accounts work,
TikTok tags/search, Facebook and Instagram listings and Reddit's API don't). The most viewed are taken whole, never
cut: only clips of `CLIP_SECONDS` (4-30 s) that fit `max_seconds` together, and not ones with text on screen
(`has_text()`: 3 frames through `ocr.swift`, a macOS Vision helper compiled once into `.tools/ocr`; pasted single
videos skip this check). They are downloaded into `media/video/`, each is fitted to 1080×1920 over a blurred copy
with a rank badge, and the pieces are joined with their own sound. With `clip_strip_voice` on, `strip_voice()`
(Demucs `htdemucs`, CPU, model in `.cache/torch`) first removes human voices, speech and singing, from each clip. Used clip links are remembered in the channel's
`data/clips_used.json`. On a clips channel, `run` and `auto` call it (no input = a random channel topic).
**Moments** (brand `clip_mode: "moments"`; Gaming Clips, `workspaces/gaming-clips`): `stream_shorts()` (`run`/`auto` on such
a channel, `./rw streamshorts [links] --count N`) makes one Short per best moment of a stream. `stream_moments()` scores
MOMENT_BIN steps with `moment_signals()`: YouTube's replay heatmap, timestamps in the top 600 comments (weighted by likes,
spread ±15 s) and loudness jumps over the ~2 minutes around (the whole stream's audio at worst quality into
`.cache/streams`, deleted after; Twitch VODs have only this signal); weights
`MOMENT_WEIGHTS` over the signals a video has; windows of MOMENT_LEN, skipping intro/outro, MOMENT_GAP apart. Signals
are cached a week in `data/moments/<id>.json`; made moments in `data/moments_used.json` (a stream gives up to 8).
Moments last the channel's `max_seconds` − 2 (Facebook: ≤90 s); a video that short already (a Twitch or YouTube clip) is
used whole, no scoring. `./rw moments <url>` only prints the scores. Each moment: `download()` of that part, `clip_subtitles()` (multilingual
faster-whisper "small", samples not the file, low-confidence/no-speech words dropped; brand `subtitle_lang` "" guess /
en / hi / translate / off) as editor `texts` with `auto`, a title from `CLIP_TITLE_PROMPT`, then `render_clips()`.
`text_plate()` uses `script_font()` (Noto Sans Devanagari/Bengali/Arabic/Tamil/Telugu/Thai, fetched by `install_font()`)
for scripts the brand font lacks.
Three steps: `make_clips()` gathers (the ones to use plus `CLIP_SPARES`, each with `use`; manual mode stops here as a
draft), `clip_add()` (`./rw clipadd --ep N <links> [--part 1:20-1:45]`) appends videos (whole up to `CLIP_WHOLE` seconds, else a named part), `render_clips()` joins the clips marked `use` in
their saved order (last = number 1) and is what `rerender` runs for these videos. Rendered pieces are kept per clip
and rank in `work/<id>/seg-*.mp4`, so a reorder is quick. The studio's editor is described below.
Per channel (Settings → Videos → Clips): `clip_find` "shorts" (above) or "videos" (YouTube's most viewed videos for the
words, any length; from one over 30 s, `best_part()` takes `CLIP_PART` seconds at its most replayed moment, YouTube's
heatmap, and fetches a little more so the editor can widen it); `clip_days` (0/1/7/31: only uploads that recent, by the
search filter in `CLIP_AGE` and re-checked on each video's date); `clip_allow_text` (skip the text check: games have
maps and subtitles); `clip_fit` "blur" or "zoom". Per clip in meta: `start`/`end` (seconds into the saved file) and
`fit` (`CLIP_FITS`; "" = the channel's), set in the clip editor and saved by `/api/clips`; `clipadd … --part 1:20-1:45`
adds one part of a long video. Leonida Clips (`workspaces/leonida-clips`) is the gameplay channel using these.
**The editor** (`/edit/<pageid>`, the `ed*` functions in web.html; "New edit" on a clips channel calls `clip_new()` for an
empty video with `badges` off). State `E`: `clips` (the video track in playing order; a file may appear twice, as two
cuts), `audio` (the audio track), `bin` (every source of this video). Each change goes on `E.undo` and is saved a
second later by `POST /api/clips`, which rewrites meta `clips` (per clip: `use`, `start`, `end`, `fit`, `volume`,
`caption`), `audio` ([{path, at, start, end, volume}] from `media/audio/`), `badges`, and sets `stale` until the next
render; files it is sent that the video didn't have are looked up in `media/`. Links are fetched by running `clipadd`
(Twitch clips and VODs, and a Twitch channel's `/clips?range=7d` page as a `clip_sources` entry, work through yt-dlp);
when any job ends the editor reloads the video (`edJob()` from `poll()`). The preview plays the source files in the
browser with CSS standing in for fit, badge and caption: it is an approximation, the render is the truth.
`render_clips()` names each piece by a hash of what it contains, draws badge and caption on one overlay, scales the
clip's sound, and mixes the audio track over the joined clips in a second pass (picture copied). Publish in the editor
runs `upload` and is offered only for a render that isn't stale.
Any rendered video of any kind opens there through "Cut in the editor" (`POST /api/clip_from`, `clip_from_video()`):
a copy of its file goes into `media/video/Own-…` and becomes the one clip of a new clip video, whose description starts
from the original's (`base_description`). Text already drawn into that video is picture by then; it is changed in the
original's own words editor. The editor's text track (`E.texts`, meta `texts`: text, at, end, pos, size) is drawn in
`render_clips()`'s second pass with `text_plate()`, which a clip's `caption` also uses.
**The owner chose to allow other people's clips here**, as an exception to the licence rule below; every clip is
credited in the description, and publishing rights are theirs to sort out.

## Formats: quiz, guess the picture, on this day, top countdown, word of the day (`FORMATS` in rw.py)
Videos made of voiced scenes rather than one narration. `FORMATS` maps a channel's `video_type` (also the video's
`origin`) to (make function, where its parts are in meta, its scene list, its renderer, fewest parts). `run` and `auto`
on such a channel call the make function with the Make box's text ("" = a random channel topic, or today's date).
With no input (`run`, `auto`) they take the top ideabank idea first (`make_from_ideabank()`: its ref, title and brief; used up
as "made into EP N"), else the least recently used channel topic (`random_topic()`, `data/topics_used.json`).
Shared: `make_format()` (row, produce, score), `produce_format()` (also what `rerender` and "Copy to channel" run),
`voice_scenes()` (each line voiced on its own and trimmed, quiet after it, a tick per second or a chime; writes
`voice.wav`, returns scene times), `render_scenes()` (frame = the format's `draw(scene, t)` plus the progress bar),
`backdrop()`, `text_lines()`, `countdown()`, `cover()`, `lead_picture()` (an article's main picture, only if it is a
free photograph). While a video is over `max_seconds` its last part is dropped. To add a format: a `make_x`, `x_steps`,
`render_x`, a `FORMATS` entry, a tile and Make-box hint in web.html, `ORIGIN_NAMES` and `makeArg`. In the UI these
channels count as explainer channels for `data-for`. No draft step, pictures editor or captions. Every format but
the quiz keeps its parts in meta `items` (name, text, image if any), edited in the studio by `itemsEditor`/`wireItems`
(`POST /api/items`: change name or words, remove entries, then `rerender`).
- **quiz** (`make_quiz`): `research()` as for explainers, then `quiz_questions()`: the writer's model drafts questions
  with three options and the sentence of the notes that proves each; code keeps only those whose sentence is really in
  the notes (`in_text()`), names the answer and neither wrong option, and from which the local model, shown only that
  sentence, picks the same option. Fewer than three = the video fails. Meta `quiz`: question, options, answer, quote.
  The creator can write the questions instead (`own_quiz()`: `Q:` lines, three options `A)`/`-`, the answer marked `*` or
  `Answer: B`; options may share a line): no research or checks, credited "Questions by <channel>". Its topic is the
  box's other text (or `Topic:`), else the writer names it and a title from the questions (`OWN_QUIZ_PROMPT`); the
  row's `ref` keeps the whole text so Remake makes the same quiz (`quiz_text()` writes it back after an edit).
  "Write a quiz" in the Make box (`quizWriter()`, shares `quizForm()` with the editor; a Form | Text toggle, the text read back through
  `POST /api/quiz_parse`) builds that text and runs `run`. The editor also changes the topic (`article_title`, hashtags).
  The studio edits questions, options and the answer (`quizEditor`/`wireQuiz`, `POST /api/quiz`, then `rerender`); a
  changed or added question loses its quote and is shown as the owner's own.
- **guess** (`make_guess`): the model lists well-known examples of the topic as Wikipedia titles; each is used only if
  `lead_picture()` finds one. Shown as the answer: the article's title and one-line description. The picture clears
  from a blur over `GUESS_THINK` seconds. Subjects already shown are in the channel's `data/guess_used.json`.
- **onthisday** (`make_onthisday`): Wikipedia's "On this day" feed for today or a date in the text (`day_from()`), no
  model: events that pass the `GRIM` word list, are 6-30 words and have a `lead_picture()` among their linked articles,
  taken from across the list and shown oldest first. Drawn by `render_list()`, which `top` shares.
- **top** (`make_top`): `research()` on "the top N <topic>, in order, with figures"; the writer's model picks and orders
  entries (name, Wikipedia title, one sentence, proving quote); kept if the quote is in the notes, has every number the
  sentence states, and there is a picture (`lead_picture()`, else Commons); the same picture twice is a duplicate.
  The order itself is the model's reading of the notes, not re-checked. Saved in playing order (number 1 last).
- **word** (`make_word`): the typed word, else Wiktionary's word of the day (featured feed); the English entry's plain
  text goes to the writer's model for a meaning, an origin and an example. An origin naming a capitalised word or year
  the entry doesn't have is dropped. No pictures: `render_word()` reveals the sections as they are read.
- **Shape is per video, not per channel:** meta `shape` "long" (16:9, 1920×1080, up to the channel's `long_seconds`,
  default 600; no #shorts) or "short" (9:16, up to `max_seconds`). `set_shape()` sets the module's `W, H` before
  drawing; `max_len(m)` gives the limit; `produce_format()` applies both, so a copy to another channel keeps the shape.
  Every kind can be either: `set_shape()` also sets the layout globals (PX/PY/PW/PH picture panel, TX/TW text column,
  BAR progress bar, CD countdown; `Y()`/`S()` scale centred title cards), and each renderer has a 16:9 branch (picture
  left, words in a column on the right; quiz options side by side; word sections side by side). The channel default
  is brand `shape` (Settings → Videos; essays default long) and is set at import; `run --long/--short` (the Make box's
  Short/Long toggle, also Remake and New edit) overrides it for one video. Long videos fill `long_seconds`: explainer
  scripts get `script_words()` and `LONG_NOTE` plus extra research, quiz/top/guess/onthisday counts follow `max_len()`
  (on-this-day reads the full events feed). Known weak spot: a long explainer's picture search finds few pictures.
- **essay** (`make_essay`): Shower Philosophy (`workspaces/shower-philosophy`) makes these. `research()` plus, for a
  long one, two `research_web()` rounds, then the writer's model writes paragraphs of 30-45 words with a picture
  description each (`ESSAY_PROMPT`; aim 90% of `max_len`, at `ESSAY_WPS`; ~30 for 10 minutes). Each paragraph's picture
  is drawn at 2/3 of the frame size if the picture model is installed (~50 s each), else an Openverse/Commons photo. `render_essay()`: full-frame pictures with slow zoom/drift and
  cross-fades, the spoken phrase along the bottom with the current word lit (word times come from `voice_scenes()`,
  which keeps each line's `tts()` timings in the scene's `words`).

## Conventions that matter
- **No video from model memory:** research must come from sources actually read; if research has no answer to a
  question, the video fails with a reason rather than circling the topic.
- **Licences:** only public domain, CC0, CC BY, CC BY-SA (never ND/NC) for anything auto-picked; every image, clip,
  track and sound used is credited in the YouTube description (`description()`), not on screen.
- Pronunciations: `say` in brand.json ({"Koh-i-Noor": "ko he noor"}; Settings → Voice) is applied in `speakable_map()`,
  so the voice reads the respelling and captions keep the written word.
- AI voice clones need the owner's consent tick; descriptions say "AI voice clone".
- Settings and Connectors share one layout (left nav, page title with a scope pill saying "Only for <channel>" or
  "All channels"). Anything that applies to one kind of channel carries `data-for="explainer"` or `data-for="clips"`
  and is hidden by CSS from `body[data-vtype]` (`setVtype()`); add that attribute to new type-specific controls.
- UI copy is plain and concrete; no jargon for features. The studio must stay fast with thousands of videos:
  lists render 60 at a time (`paged()`/`moreBtn()`), `/api/pages` is trimmed (heavy fields come from `/api/page?id=`),
  gzipped, and `meta.json` reads are cached by mtime.

## Platforms
Mac, Linux and Windows. rw.py's `MAC`/`WIN` (else Linux) pick: `venv_bin()` (Scripts\*.exe on Windows), `lock_file()`
(fcntl / msvcrt), `reveal()`, `notify()`; schedules in `schedule_apply()`/`schedule_loaded()` (launchd plists from
`launch_jobs()`; Linux crontab lines tagged `# shortsmachine:<label>` from `cron_lines()`; Windows `schtasks` tasks
`\ShortsMachine\<label>-HHMM` running a `.cmd` from `win_task_file()`), all from `wanted_jobs()`. web.py's `stop_job()`:
process group + SIGINT/SIGKILL, or Ctrl-Break + `taskkill /T` on Windows. Windows runs Python in UTF-8 mode (`-X utf8`
in rw.cmd, the job runner and tasks; rw.py re-runs itself with it otherwise). Mac only: mflux pictures (Apple chip),
`has_text()` (ocr.swift). Windows setup: `setup.ps1`, `rw.cmd` (CRLF via .gitattributes). Import rewrites paths
across systems with `moved_path()`.

## Running and checking
- `./rw selftest` — unit checks (run after any rw.py change). `./rw web --no-open` — the studio.
- Restart the studio (after checking it's idle):
  `pkill -f "rw.py web"; (export GEMINI_API_KEY="$(zsh -ic 'printf %s "$GEMINI_API_KEY"' | tail -n1)"; nohup ./rw web --no-open > <scratch>/web.log 2>&1 &)`
- After editing `web.html`, syntax-check the script: extract `<script>…</script>` and `node --check` it. A broken
  script blanks the whole studio.
- Verify UI changes in the browser (Claude in Chrome) with a full page load of the path (`/settings/brand`).
- Ollama must be running for anything that calls the local model.
