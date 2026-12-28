# Grain launch site

A single static page (Vite + React + Tailwind CSS 4) for Grain v1.0, ready for Vercel.

```bash
cd site
npm install
npm run dev      # http://localhost:5173
npm run build    # outputs dist/
```

## What to swap in

| What | Where |
| --- | --- |
| Screen recordings | `public/demo/` (names in `public/demo/README.md`, titles in `src/config.ts`) |
| Download link | `VITE_DOWNLOAD_URL` env var, or drop the zip at `public/Grain.zip` |
| Version, size, requirements | `src/config.ts` |

Until a clip exists, its frame shows a placeholder; the hero falls back to `public/demo/poster.jpg`, a render of the desk.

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
ffmpeg -i in.mov -vf "scale=1100:-2,fps=30" -c:v libvpx-vp9 -crf 38 -b:v 0 -an hero.webm   # optional
```

Recommended clips:

1. `hero.mp4`: tick a daily goal in the sidebar, the charm falls and settles in the jar, the counter ticks up.
2. `finishes.mp4`: open the shop and switch Warm Oak, Dark Walnut, Matte Cedar and the felt mat, then a window view or two.
3. `seal.mp4`: the seal ritual (corking the jar and it flying to the shelf), then click the shelf jar to open the inspector with its category bar and grouped tasks.
4. `onboarding.mp4`: the calendar slide, with the days crossed off and the resolutions fading to "Grain helps you set goals you can keep".

Use the Debug build (its own profile) so your real jars never appear in a recording. The ⌘⇧S seal shortcut there lets you record the ritual mid-month.
