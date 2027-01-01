# Grain launch site

A single static page (Vite + React + Tailwind CSS 4) for Grain v1.0, ready for Vercel.

```bash
cd site
npm install
npm run dev      # http://localhost:5173
npm run build    # outputs dist/
```

The build also writes the rendered page and its CSS into `dist/index.html` (`prerender.mjs`), so it shows before any script loads. The first render therefore can't depend on the browser: read `window` and the like in effects, or give `useSyncExternalStore` a server value.

## What to swap in

| What | Where |
| --- | --- |
| Screenshots | `public/screenshots/` (sizes, crops and alt text in `src/config.ts`) |
| Screen recordings | `public/demo/` (names in `public/demo/README.md`, titles in `src/config.ts`) |
| Download link | `VITE_DOWNLOAD_URL` env var, or drop the zip at `public/Grain.zip` |
| Version, size, requirements | `src/config.ts` |

Each frame shows its screenshot until its clip exists in `public/demo/`; the build looks at that folder, so nothing else needs changing and a missing clip is never requested.

To check the layout with awkward data, run the dev server and add `?data=worst`, `?data=one` or `?data=empty` (`src/stress.tsx`, left out of builds).

## Updates

`public/appcast.xml` is the list installed copies of Grain check for new versions, so its address must never change. `scripts/make_release.py` writes it, along with the version, size and checksum in `src/config.ts`. Deploy it only after the GitHub release it points at is up.

## Screenshots

Taken from a Debug build with a made-up sample profile, window at 1100 × 760, captured at 2x. The hero keeps the whole window; the other two are cropped to its content. Each PNG has WebP versions beside it (`-1100` for ordinary screens, `-narrow` for the closer phone crop); regenerate those when a PNG changes, because browsers load the WebP.

## Hosting Grain.zip

- **Vercel-hosted (`/Grain.zip`)**: copy `build/v1.0/Grain.zip` to `site/public/Grain.zip` and commit it. At 28 MB it is well within Vercel's limits (100 MB source upload on Hobby, about 100 GB a month of transfer, so roughly 3,500 downloads). The catch is git: every release adds another 28 MB to the repo history forever.
- **External link (recommended once the repo is public)**: set `VITE_DOWNLOAD_URL=https://github.com/rongzeliu/Grain/releases/latest/download/Grain.zip` in Vercel. It always points at the newest release, costs nothing, and keeps binaries out of git. While the repo is private this link returns 404 for visitors.

## Deploying to Vercel

1. Push this repo to GitHub (done).
2. At vercel.com, choose **Add New > Project** and import `rongzeliu/Grain`.
3. Set **Root Directory** to `site`. Vercel detects Vite; `vercel.json` sets the build command (`npm run build`) and output (`dist`).
4. Under **Environment Variables**, add `VITE_DOWNLOAD_URL` if you use an external link.
5. Deploy. Each push to `main` that touches `site/` redeploys.

To keep app-only commits from triggering site builds, add `git diff --quiet HEAD^ HEAD -- .` as the **Ignored Build Step** in the project settings.

## Recording the clips

Record the app window at 1100 × 760 (the page frames clips at that ratio). With QuickTime use **File > New Screen Recording**, select the window, then trim to 6 to 12 seconds that loop cleanly. Compress before committing (aim for under 3 MB each):

```bash
ffmpeg -i in.mov -vf "scale=1100:-2,fps=30" -c:v libx264 -crf 26 -preset slow -pix_fmt yuv420p -movflags +faststart -an hero.mp4
```

For a clip that stays over about 500 kB (now only `seal`), add smaller versions beside the H.264 one, which stays as the fallback. Safari on Macs without AV1 takes the HEVC. Name them in `src/config.ts` (`webm`, `hevc`); the codec strings in `App.tsx` have to match the files.

```bash
ffmpeg -i seal.mp4 -an -c:v libsvtav1 -preset 7 -crf 50 -g 300 -pix_fmt yuv420p10le seal.webm
ffmpeg -i seal.mp4 -an -c:v libx265 -preset medium -crf 27 -tag:v hvc1 -pix_fmt yuv420p -movflags +faststart seal-hevc.mp4
```

When a clip changes, remake its poster (the first frame) and, for `hero` and `seal`, the `-800` and `-1100` sizes.

Recommended clips:

1. `hero.mp4`: tick a daily goal in the sidebar, the charm falls and settles in the jar, the counter ticks up.
2. `seal.mp4`: the seal ritual (corking the jar and it flying to the shelf), then back to the desk and its fresh jar.
3. `review.mp4`: the monthly review on its own (480 × 484), taking a smaller target for a goal that kept slipping.
4. `small.mp4`: the small window on its own (360 × 400), ticking two goals off.

Use the Debug build (its own profile) so your real jars never appear in a recording. The ⌘⇧S seal shortcut there lets you record the ritual mid-month.
