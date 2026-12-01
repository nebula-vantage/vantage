# 30-second explainer

[`vantage-explainer-16x9.mp4`](vantage-explainer-16x9.mp4) is 1920 × 1080, 24 fps, about
31 seconds long, with voiceover and a music bed normalized to −14 LUFS for YouTube, LinkedIn
and the landing page. [`poster.jpg`](poster.jpg) is a thumbnail taken from the 3D replay
scene.

## Script

| # | Picture | Voiceover | On-screen title |
| --- | --- | --- | --- |
| 1 | A player misses a volley at the kitchen line and looks back, puzzled | "You played a great game. So why did you lose those points?" | Why did you lose that point? |
| 2 | Hands clip a phone to the fence behind the baseline | "Clip one phone behind the baseline, and hit record." | 01 · FILM: One phone. Behind the baseline. |
| 3 | The phone screen shows the rally with player boxes and an orange ball trail | "Vantage tracks every player and the ball, right on your device." | 02 · TRACK: Players and ball, tracked on your device. |
| 4 | A clay-style 3D court orbits from angled to overhead to behind the player | "Replay any rally in 3D. Overhead, sideline, or behind you." | 03 · REPLAY: Any rally, from any angle. |
| 5 | A player checks her phone on the bench, then heads back on court | "Then walk back on court with a practice plan built from your own game." | 04 · PRACTICE: A plan built from your own game. |
| End | Paper end card: wordmark, "Pickleball film review for iPhone and Mac.", Get early access | "Vantage. Your game, from a new angle." | 3D replay and AI coaching on Mac today · tracking on iPhone and Mac |

## How it was made

- **Scene frames:** Higgsfield GPT Image 2.6, one 16:9 still per scene.
- **Motion:** Higgsfield Seedance 2.5. Each still is animated as the first frame of a
  5-second, 720p clip with no audio.
- **Voice:** Higgsfield Text to Speech V2 (ElevenLabs engine), one take per scene, all in
  the same preset voice.
- **Music:** ElevenLabs Music v2.5 via Higgsfield, a 32-second instrumental bed.
- **Edit:** done locally with ffmpeg. [`tools/overlays.py`](tools/overlays.py) draws the
  titles and end card in Bricolage Grotesque and IBM Plex, the brand fonts from
  `pipeline/vantage/web/fonts/`. [`tools/assemble.py`](tools/assemble.py) times each scene
  to its voice line (clips are slowed slightly when a line runs long, and audio is never
  sped up), mixes the bed under the voice and normalizes loudness. Both scripts expect a
  working folder with `fonts/`, `vo/l1–l6.mp3`, `explainer/c1–c5.mp4` and
  `explainer/music.mp3`. The generated sources are not in git.

The footage is AI-generated and the players are not real people. The phone-screen tracking
in scene 3 is an illustration of the overlay, not a screen recording of the app.
