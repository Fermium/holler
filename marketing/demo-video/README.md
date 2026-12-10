# Holler demo video

Source of the 45 second Holler demo (1920x1080, 30 fps). It is a [HyperFrames](https://hyperframes.heygen.com) project: `index.html` holds the whole composition (the drawn office, the captions, the end card and the GSAP timeline), and `assets/` holds the two screen recordings, the two sound clips and the icon.

## What you need

- A Mac. The text uses the system fonts (SF Pro and Menlo), so other systems render it differently.
- Node.js 22 or newer.
- FFmpeg (`brew install ffmpeg`).
- A network connection: GSAP loads from jsDelivr, and `npx` downloads HyperFrames the first time.

## Install and render

There is nothing to install in this folder. The npm scripts run `hyperframes@0.10.23` through `npx`, and HyperFrames fetches the browser it needs if the Mac does not have one.

```sh
cd marketing/demo-video
npm run dev      # preview in the browser
npm run check    # lint and layout checks

# 1080p, then add the music
npm run render -- --output renders/holler-demo.mp4
./mix-music.sh renders/holler-demo.mp4 "renders/holler-demo (music).mp4"

# 4K, then add the music
npm run render -- --resolution 4k --output renders/holler-demo-4k.mp4
./mix-music.sh renders/holler-demo-4k.mp4 "renders/holler-demo-4k (music).mp4"
```

`renders/` is ignored by git.

`npm run check` passes with three warnings: some terminal text is small, and two lines in the "stuck" scene are on screen briefly.

## Music

`music/holler.mp3` was generated with ElevenLabs Music from the composition plan in `music/holler.json`. Its seven sections follow the scenes of the video. Generating from the plan again gives a different take, so keep the MP3.

The render itself has only the chime, the spoken message and the clock ticks. `mix-music.sh` adds the music afterwards at half volume and mutes it while the app is speaking and showing its voices. The original mix command was not saved. The script was reconstructed by comparing the approved renders with and without music, and its output matches the approved audio closely.

The music was copied from `~/Movies/Video music 2026-12/`, and the project from `~/Movies/Holler hyperframes/`.

## Approved renders

The approved files are not in git. They are in `~/Downloads/Approved videos/Holler/` on Davide's Mac.

| File | Size in bytes |
| --- | ---: |
| `Holler demo.mp4` | 4,514,527 |
| `Holler demo (music).mp4` | 5,343,309 |
| `Holler demo 4K.mp4` | 12,434,855 |
| `Holler demo 4K (music).mp4` | 13,263,637 |
| `Holler thumbnail 1280x720.jpg` | 125,376 |
| `Holler thumbnail 2560x1440.png` | 847,767 |
| `web/demo.mp4` | 5,343,309 |
| `web/demo.jpg` | 214,661 |
| `web/demo.vtt` | 1,222 |
| `web/description.txt` | 563 |

A 1080p render from this folder decodes to the same picture and sound as the approved `Holler demo.mp4`. A 4K render looks the same as the approved 4K file but is not bit for bit identical.

## Not copied

- Clips the composition does not use: `a.mp3`, `a.mp4`, `b.mp3`, `b.mp4`, `c.mp3`, `c.mp4`, `d.mp4`.
- The thumbnail source (`thumb/`), earlier versions (`backup/`), snapshots (`snaps/`) and HyperFrames' local cache (`.hyperframes/`).
