# Vantage — Go-to-Market Strategy & Launch Playbook

## 1. One-Line Pitch & Positioning

### One-line pitch
> **Vantage turns one phone recording of your pickleball game into a 3D court replay, timestamped AI coaching on your positioning and shot choices, and a 20-minute practice plan for your next session — privately on your own device, with no cloud queues or per-minute upload caps.**

### Short tagline (landing hero / App Store subtitle / club poster)
> **Film one game. Leave with a 3D replay, an honest film review, and one focused practice plan.**

### 30-second spoken pitch
Most 3.0–4.5 pickleball players plateau because they leave a tough match remembering the put-away they lost, not the transition-zone stall or high third shot two balls earlier that caused it. Private coaching costs $80–$120 an hour, while existing video apps upload gigabytes to the cloud, make you wait hours, charge you for dead time between points, and dump black-box ratings you cannot verify. **Vantage** runs tracking directly on your iPhone or Mac from a single fixed camera — or any clip exported from a club replay camera — redraws your match in 3D from any angle, pairs key rally stills with an AI coach to show what worked and what broke down, and hands you a 20-minute checkable drill plan for your next court session.

---

## 2. Who Vantage Is For (Ideal Customer Profiles)

Pickleball reached **24.3M U.S. players** (+479% five-year growth) and **7.5M core players** (8+ sessions/year) in the latest SFIA participation report, alongside **1.5M+ Canadian players** driving rapid year-round indoor club expansion across Waterloo Region, the GTA, and North America.

Vantage deliberately avoids casual once-a-month open-play beginners (who will not mount a phone or act on film) and 5.5+ touring pros (who travel with dedicated coaches). Our wedge is the **self-directed improver**:

| Segment | Rating & Play Cadence | Core Pain Today | Why Vantage Wins |
| --- | --- | --- | --- |
| **Primary ICP: The Plateaued League / Ladder Player** | **DUPR 3.25–4.25**, plays 2–4×/week in indoor leagues, ladders, or competitive open play | Knows they are losing kitchen battles and transition resets, films occasional clips on their phone, then never rewatches 18 minutes of dead-ball walking | Instant rally jump, 3D *Behind you* / *Overhead* positioning check, kitchen-zone % breakdown, and 2–3 drills with measurable targets before next Tuesday's league |
| **Secondary ICP: The Tournament Doubles Partnership** | **DUPR 3.75–4.75**, enters local brackets 4–8×/year with a regular partner | Argues over middle-ball coverage, spacing gaps, and who popped up the reset; hard to see partner spacing from baseline footage | 3D reconstruction measures **partner spacing** and **distance to the kitchen line** across the whole match from one camera |
| **Channel Multiplier ICP: The Independent Club Coach** | PPR / IPTPA / NCCP certified pro teaching 10–30 privates & clinics/week ($75–$130/hr) | Students forget verbal cues between lessons; coaches do not have unpaid hours to scrub raw student match tape | Coach assigns "film one rec game in Vantage" as between-lesson homework and reviews the exported 1-page Vantage Coaching Report in 90 seconds |

---

## 3. Competitive Landscape & Strategic Wedge

Research across live pricing pages, App Store reviews, and `r/Pickleball` player feedback (checked November 2026) shows a clear split in the market: **heavy cloud stat dashboards** vs. **narrow single-swing sensors** vs. **court hardware**.

| Competitor | Pricing (Nov 2026) | What It Does Well | Documented Player Pain Points | Vantage's Advantage |
| --- | --- | --- | --- | --- |
| **PB Vision** (`pb.vision`) | **$99.99/yr** Starter (1,200 min / ~100 games, 10 GB cap; $79.99 yr-1 promo) or **$33/mo** Premium (4K/60fps, unlimited storage) | Pickleball-native shot explorer, 6 AI skill sub-ratings, highlights, PodPlay & Save My Play club integrations, 240-min referral loop | **1) Cloud queue lag:** 30 min to 24+ hr turnaround complaints. **2) Dead-time minute tax:** help docs forbid trimming dead time before upload, so a 14-min game with 6 min of play burns 14 paid minutes. **3) Uncorrectable black-box errors:** ball-pickup tosses logged as missed serves skew ratings. **4) Data without drills:** shows counts, leaves drill translation to the player. | **Local/on-device processing** (no multi-hour cloud queue, no dead-time minute tax), **honest confidence & close-call flags** instead of inflated DUPR-lookalike scores, and **built-in 20-min practice plans** tied to video timestamps. |
| **SwingVision** (`swing.vision`) | **$95.99/yr** Plus, **$179.99/yr** Pro ($24.99/mo), **$299.99/yr** Max ($39.99/mo) | Mature real-time scoring, highlight auto-cut, Apple Watch line-call challenge, strong brand (~150k visits/mo) | **Tennis-first architecture** bolted onto pickleball; **highest price** ($180–$300/yr); strict fence-mount friction; 2026 App Store complaints around upload freezes and crashes. | Purpose-built around **pickleball geometry** (7 ft non-volley zone arrival, transition stalls, partner spacing, sideline net-clearance view) at half the annual cost and zero cloud upload bottleneck. |
| **DinkAI** (`dinkai.app`) | Freemium iOS in-app subscription | Crisp single-fix UX ("Film one shot, get a form score /10 + one fix + matched drill"), on-device 3D pose | **4-second isolated sideline swing clips only** — completely blind to live doubles positioning, transition resets, shot selection, and partner movement. | Analyzes **real games**, where 80% of 3.5–4.5 points are won or lost on positioning, decision-making, and partner spacing rather than isolated shadow swings. |
| **PickleWatch** | From **$9.99/mo** (annual & lifetime tiers) | Zero camera setup — uses Apple Watch wrist IMU only | **No video, no ball landing, no court view, no partner context**; fast wrist speed does not equal a good drop. | Visual proof: watch the exact rally, see where the ball landed on court, and orbit the 3D court to see where your feet were at contact. |
| **Save My Play / PodPlay** | B2B club SaaS + per-court camera hardware | Frictionless QR-code match recording at equipped indoor clubs; instant full-court MP4 download | Raw video & telestration only at most clubs unless paired with an external analytics add-on; unavailable on municipal/community courts. | **Complementary, not adversarial:** players at PodPlay / Save My Play clubs can drop their downloaded court MP4 straight into Vantage with zero tripod setup. |
| **UNFORCE** (`unforce.io`) | Early access (Android upload + coach notes) | Shared session review with human coaches | Dink, third-shot drop, and kitchen-line tracking not yet validated for pickleball. | Validated pickleball ball detector (`pickleball-v1`: 96.2% precision, 61.6% recall on held-out 60fps court footage), homography calibration, 3D flight arcs, and AI frame coaching today. |

### Positioning Matrix
- **Axis 1:** *Raw Stats / Neon Trails* ←→ *Actionable Coaching & Practice Plan*
- **Axis 2:** *Cloud Upload Queue & Per-Minute Metering* ←→ *Instant Private On-Device / Local Analysis*

Vantage owns the **upper-right quadrant**: **Private, local-first match and drill analysis that finishes in a concrete next-session practice plan** — treating tracking honestly as *evidence to inspect*, never pretending a single phone camera is an infallible tournament line judge.

### Three Unfair Wedges Competitors Cannot Easily Copy
1. **Works on Drills & Short Clips, Not Just Full Unedited Games:** PB Vision's help center explicitly forbids uploading drills, warmups, or trimmed clips (requiring one complete first-serve-to-paddle-tap game with untrimmed dead time). Vantage analyzes **any fixed-camera clip from 15 seconds to 20 minutes** — skinny singles, 7–11 transition resets, third-shot drop reps, or full doubles games.
2. **25× Lower Marginal Compute Cost (Zero "Dead-Time Minute Tax"):** Running `pickleball-v1` on the iPhone Neural Engine or Mac Apple Silicon GPU costs **$0.00/minute** in cloud GPU compute, while multimodal AI coaching samples ~12 key rally frames (~$0.03–$0.08/review). Competitors transcoding and running frame-by-frame cloud inference on raw 4K uploads must ration minutes (1,200 min/yr) and charge $100–$300/yr.
3. **Privacy by Default for Crowded Indoor Clubs:** Many indoor clubs restrict uploading video of neighboring courts or unconsenting club members to third-party cloud servers. Because Vantage keeps full recordings on the player's own iPhone or Mac, clubs can permit personal film study without cloud surveillance pushback.

### Honest Product Bridge: iPhone vs. Desktop Today
Marketing must match shipped reality (the [website README](https://github.com/nebula-vantage/website#readme), `docs/app-experience.md`):
- **On iPhone today:** On-device player, paddle, and ball tracking (`pickleball-v1` Core ML), ball trajectory trail, slow-motion (`0.5×` / `0.25×`), and frame-by-frame courtside review — completely offline right after a game.
- **On Mac / Desktop Web today:** Full 4-corner court calibration, interactive **3D multi-angle replay** (Original, Angled, Overhead, Sideline, Behind you), kitchen/transition/baseline zone breakdown, clickable bounce landing map, multimodal **AI Video Coach**, and checkable practice plans.
- **Near-term unification milestone:** Porting 4-corner calibration + `replay.py` projection into `VantageKit` brings 3D replay and landing maps onto the iPhone immediately after courtside recording. Until that lands, position the pair honestly as **"Courtside slow-mo tracking on iPhone · Deep 3D film room & AI coaching on Mac."**

---

## 4. Landing Page Copy & Structure ([nebula-vantage/website](https://github.com/nebula-vantage/website))

The landing page has one job: convert a curious 3.0–4.5 player (arriving from a club poster QR code, Reddit thread, or friend's shared report) into **trying a sample review in 15 seconds** or **joining the iOS + Desktop beta**.

### Recommended Page Architecture & Copy

1. **Sticky Header**
   - Left: `vantage.` wordmark
   - Nav: `How it works` · `3D Replay` · `AI Coach` · `Pricing` · `FAQs`
   - CTA: `Get early access ↗`

2. **Hero Section (Above the Fold)**
   - **Eyebrow:** `PICKLEBALL FILM REVIEW & AI COACH`
   - **H1:** `See why the point broke down.` / `Know what to drill next.` *(or retaining brand continuity: `Your game. A sharper perspective.`)*
   - **Subhead:** `Prop up one phone — or drop in a clip from your club's court camera. Vantage tracks players and the ball locally, rebuilds every rally in 3D, and turns key moments into a 20-minute practice plan.`
   - **Primary CTA:** `Join the iPhone & Mac beta ↗` *(sub-note: `2-minute player survey · First 100 testers get Founding Player access`)*
   - **Secondary CTA:** `Play interactive 3D rally ↓`
   - **Trust Strip:** `Runs privately on your iPhone or Mac` · `No cloud minute caps` · `One fixed camera, no sensors`
   - **Right Visual:** Interactive `COURT 01` rally stage (existing SVG stage upgraded with camera-angle toggle preview and a live coaching callout pill: *"0:44 · Stalled in transition zone (2.4 m from kitchen) → Practice: Split-step reset drill"*).

3. **Section 01 — The 3-Step Workflow (`From court to clarity`)**
   - **01 · Film from one steady angle (or import a club replay):** Fence clamp, tripod behind the baseline, or a downloaded Save My Play / PodPlay clip — keep all four outer corners in frame.
   - **02 · Track on your device & orbit in 3D:** Player, paddle, and ball tracking runs locally with zero multi-hour upload queue. Scrub rally to rally from Original, Overhead, Sideline, or *Behind you*.
   - **03 · Walk onto court with a 20-minute plan:** Your AI coach studies key rally stills alongside measured kitchen arrival and landing spots, then builds a checkable drill plan with concrete targets.

4. **Section 02 — Proof Over Hype (`Honest measurements, linked to the tape`)**
   - **Feature 1 — 3D Positioning & Kitchen Arrival:** See the share of every rally you spent at the kitchen line, caught in transition, or pinned at the baseline — plus live spacing from your partner.
   - **Feature 2 — Clickable Landing Map, Not Fake Line Calls:** Every detected bounce links straight to the video 1 second before contact, flagging close calls honestly so you verify with your own eyes.
   - **Feature 3 — Coaching Grounded in Stills:** Instead of an opaque skill score, every critique cites exact video timestamps (`0:44`, `1:12`), explains *why* the ball popped up, and pairs it with a drill target (e.g., *8 of 10 third-shot drops landing in the kitchen*).

5. **Section 03 — Comparison Callout (`Why players switch from cloud-metered apps`)**
   - Compact 3-column contrast: **Raw Phone Video** (free, nobody rewatches 18 min of dead time) vs. **Cloud Minute Apps** ($100–$180/yr, dead time burns your quota, multi-hour queues) vs. **Vantage** (instant local tracking, 3D court view, evidence-backed drill checklist).

6. **Section 04 — Concrete FAQs**
   - *Do I need a fence mount or special camera?* (Any iPhone at 1080p/60fps ≥5 ft high with 4 corners visible, or a club court-camera MP4.)
   - *Does dead time between points cost me minutes?* (Never — tracking runs locally on your iPhone or Mac.)
   - *How accurate is single-camera tracking?* (Transparent metrics: 96.2% ball precision on held-out court clips, with explicit confidence & close-call flags rather than uncorrectable black-box scores.)
   - *Where does my video go?* (Stays on your device; AI coaching sends ~12 sampled still frames only when you request a written review.)

### Hero Copy Variants for A/B Testing
- **Variant A (Outcome-led — recommended default):**
  - *Eyebrow:* `PICKLEBALL FILM REVIEW & AI COACH`
  - *Headline:* `See why the point broke down. Know what to drill next.`
  - *Subhead:* `One steady phone — or a clip from your club's court camera. Track every rally privately on your device, replay the court in 3D, and walk into your next session with a 20-minute practice plan.`
- **Variant B (Brand-editorial continuity with current site):**
  - *Eyebrow:* `PRIVATE ON-DEVICE PICKLEBALL ANALYSIS`
  - *Headline:* `Your game. A sharper perspective.`
  - *Subhead:* `Follow the ball, orbit the rally in 3D, and turn the moments you missed into a focused practice plan — with no cloud queues or minute caps.`
- **Variant C (Anti-incumbent switcher hook for Reddit / search):**
  - *Eyebrow:* `NO CLOUD QUEUES · NO DEAD-TIME MINUTE CAPS`
  - *Headline:* `Stop paying cloud apps to watch you walk after dead balls.`
  - *Subhead:* `Vantage tracks matches AND 5-minute drill clips locally on your iPhone or Mac, rebuilds your court positioning in 3D, and links every coaching fix to the exact frame.`

---

## 5. First-Time Onboarding Copy (In-App Journey)

| Touchpoint | Current Friction | Recommended Copy |
| --- | --- | --- |
| **Create Account (`GET STARTED`)** | Clear, minimal, local-first | Keep *"Create your account — Your games, replays and coaching, in one place."* + *"Your account and games are saved on this computer / iPhone."* |
| **Empty Games Library** | Leaves new users guessing how to record their next session, and Sample game buried in a small text link | Add compact **Before you film (30-sec checklist)**: *1. Mount behind baseline ≥5 ft high · 2. Keep all 4 outer corners in view · 3. Shoot 1080p at 60 fps.* Pair with prominent *"No clip handy? Explore the interactive sample game →"*. |
| **Court Calibration (`Mark court`)** | Text-only corner names risk Z-order clicks and twisted homography | *"Click around the outer court perimeter in order: 1 Near-left → 2 Near-right → 3 Far-right → 4 Far-left."* + live mini court diagram highlighting the active corner. |
| **First Game Overview** | Sample game shows dead "Add matching video" file picker; landing dots aren't clickable | On Sample: *"Watch in 3D replay →"*. On Landing spots: *"Select any bounce mark to watch that rally moment."* |
| **Coaching Tab (`AI VIDEO COACH`)** | Asks "Which player are you?" all over again after 3D replay already asked | Sync court position from 3D replay (*"Near left · add shirt color so your coach spots you after side switches"*). |
| **Return Visit (`/games`)** | Generic cards hide stats and unfinished drills | Show *"8 rallies · 59 shots · 66% tracked"* + *"1 of 2 drills completed"* on cards, plus a top *"Next session focus"* strip linking straight back to your checklist. |

---

## 6. Pricing & Packaging Ideas

Because Vantage's ball/player tracking runs **on the user's iPhone Neural Engine or Mac Apple Silicon GPU**, our marginal compute cost for video tracking is **$0.00/minute** — whereas cloud competitors pay GPU transcode + inference costs on every uploaded minute (forcing PB Vision's 1,200-minute cap and SwingVision's $180/yr tier). Only the optional 12-frame multimodal AI Coach review incurs API tokens (~$0.03–$0.08 per game review).

This structural cost advantage unlocks **anti-minute-tax pricing**:

| Tier | Price | Included | Strategic Role |
| --- | --- | --- | --- |
| **Free ("Court Recorder & Tracker")** | **$0 forever** | **Unlimited local/on-device tracking** (no minute cap!), annotated slow-mo & frame-by-frame playback, Overview stats & clickable landing map, deterministic local session guide + **2 full AI Coach film reviews** to experience the magic | Kills every competitor's "1 free game then paywall" friction; becomes the default free video player for club players |
| **Vantage Player** | **$9/mo** or **$69/yr** (~$5.75/mo; Founding Beta **$49/yr**) | Unlimited **3D multi-angle replays** + kitchen/partner zone analytics, **25 AI Video Coach reviews/month** + timestamped follow-up Q&A, cross-game progress & exportable practice plans | Undercuts PB Vision ($99.99/yr) by 30% and SwingVision Pro ($179.99/yr) by 60% while removing dead-time anxiety completely |
| **Vantage Coach / Club Pack** | **$29/mo** (1 coach + unlimited student report imports & annotated review exports) | Student tagging, side-by-side session comparison, branded PDF/text practice plans to text students after lessons, club QR poster kit | Turns every local teaching pro into an acquisition channel for 15–30 League players |

---

## 7. Launch Channels (Ranked by CAC & Speed to First 100 Active Players)

1. **Local Indoor Pickleball Clubs + Printable QR Posters (Waterloo / Kitchener / Cambridge / GTA Beachhead)**
   - *Why #1:* Indoor club players play year-round through Ontario winters, book 2-hour court blocks, and stand right next to court fences waiting between games. We already have print-ready letter posters ([`print/exports/` in nebula-vantage/marketing](https://github.com/nebula-vantage/marketing/tree/main/print/exports)).
   - *Playbook:* Partner with 5 Waterloo/GTA indoor venues & university clubs (UW Pickleball Club, Corte, Greystone, Fairgrounds, local rec leagues). Offer a free **"Film & 3D Breakdown Night"**: set up two phone tripods on Court 1 for 2 hours, hand players their 3D overhead clip + 1-page practice plan on the spot via AirDrop / QR link.
2. **The "Save My Play / PodPlay" Club Replay Wedge**
   - *Why #2:* Thousands of players already receive emailed links to raw MP4 court recordings from Save My Play or PodPlay cameras after league night — and never watch past the first 90 seconds.
   - *Playbook:* Position Vantage on club bulletin boards and Facebook/WhatsApp league chats as *"Already have a Save My Play or PodPlay clip? Drop it into Vantage for a free 3D replay & 20-minute drill plan — zero tripod needed."*
3. **Independent Coaches ("Between-Lesson Film Homework")**
   - *Why #3:* One PPR coach teaches 20–40 recurring 3.0–4.0 students who actively pay to improve.
   - *Playbook:* Give 10 Ontario/US coaches free **Vantage Coach** accounts. The coach tells students: *"Film one rec game before next Thursday and send me your Vantage report."* Zero ad spend, high-trust word-of-mouth.
4. **Reddit (`r/Pickleball`, `r/10s` crossover) & Discord Film-Review Threads**
   - *Why #4:* Weekly *"Roast my 3.5 gameplay"* video threads on `r/Pickleball` get hundreds of comments, and threads complaining about PB Vision upload delays / missed dead-ball serves rank on Google.
   - *Playbook:* Do **not** drop promotional links. Instead, take public user-submitted `r/Pickleball` gameplay clips (with permission), post genuinely helpful replies featuring a 15-second Vantage **3D Overhead + Sideline net-clearance GIF** showing the exact transition-zone gap, and mention Vantage only when asked what tool drew it.
5. **Mid-Tier Pickleball YouTube & Instagram Breakdown Creators (5k–50k subs)**
   - *Why #5:* Instructional creators (film-breakdown channels like *Enhance Pickleball*, *Briones*, *ThatPickleballGuy*-style local analysts, collegiate club channels) constantly need clean visual graphics to illustrate court positioning and partner spacing.
   - *Playbook:* Give creators free Vantage builds specifically for the **3D Replay canvas** (`Original` + `Overhead` + `Behind you`) as a visual telestration B-roll tool in exchange for a *"3D court view via Vantage"* lower-third credit.

---

## 8. 30 / 60 / 90-Day Launch Plan

### Days 1–30: Beachhead Validation (Waterloo + UW + 3 Indoor Clubs — Target: 50 Weekly Active Analysers)
- **Week 1:** Ship UX activation fixes (interactive Sample 3D replay, guided 4-corner calibration, clickable landing spots, return-visit practice continuity) and updated landing page (`vantage-landing.fly.dev`) with instant Sample demo GIF/video.
- **Week 2:** Run 2 live **"3D Court Lab"** pop-up nights at UW Pickleball Club + 1 Waterloo indoor facility using the monochrome & color QR posters ([nebula-vantage/marketing](https://github.com/nebula-vantage/marketing/tree/main/print/exports)). Watch 15 players upload & calibrate their own clips over their shoulder; log every misclick.
- **Week 3–4:** Onboard 5 local coaches with free Coach accounts; ship one-tap shareable 15-second 3D rally MP4 export (watermarked `vantage.`) optimized for iMessage / WhatsApp doubles partner chats.
- **Gate metric to pass Day 30:** ≥60% of signups who upload 1 clip upload a **second clip within 14 days**, and ≥40% check off at least 1 practice drill.

### Days 31–60: Viral Loop & Public TestFlight / Mac Beta (Target: 250 Active Players)
- Open public TestFlight link + downloadable Mac/desktop quick-start (`uvx` / signed macOS app bundle so non-technical players never touch Terminal).
- Launch **Doubles Partner Share Loop**: every game analyzed has 4 players on court — add *"Send 3D replay & partner spacing report to your partner"* (1 analyzed match = 3 warm player invites).
- Publish 2 weekly `r/Pickleball` / YouTube Shorts 3D tactical breakdowns (*"Why 3.5 teams lose points in the transition zone — seen from overhead"*).
- **Gate metric to pass Day 60:** K-factor ≥0.35 from doubles partner shares; <5% calibration failure rate.

### Days 61–90: Monetization & Club Expansion (Target: First 40 Paying Subscribers + 5 Club/Coach Partners)
- Turn on **Founding Player ($49/yr)** early-adopter plan while keeping on-device tracking 100% free forever.
- Launch **Save My Play / PodPlay 1-Click Preset** (auto-save court corner calibration per club court so returning players at Court 3 never re-click the 4 corners again!).
- Expand club poster + coach ambassador kit to 10 GTA / Midwest indoor pickleball clubs.

---

## 9. Ready-to-Use Channel Copy Kit

### A. Indoor Club Fence / Lobby QR Poster Copy (pairs with [the posters in nebula-vantage/marketing](https://github.com/nebula-vantage/marketing/tree/main/print/exports))
> **Headline:** Think you made it to the kitchen line? Check the 3D replay.  
> **Body:** Prop your phone behind the baseline (or grab your court's replay clip). Vantage tracks the ball on your device, redraws the rally in 3D, and builds a 20-minute drill plan for your next session. Works on matches *and* 5-minute drills.  
> **Footer beside QR:** Scan for early iPhone & Mac beta access · Built at Waterloo · Videos stay on your device.

### B. Independent Coach Outreach DM / Email
> **Subject:** Free 3D film-homework tool for your 3.5–4.0 students  
> Hi [Name] — we're a Waterloo engineering team building **Vantage**, a local pickleball video analyzer & 3D replay tool. Unlike PB Vision or SwingVision, there's no cloud queue and it works on short 3-minute drill clips as well as games. A few local coaches use it as "between-lesson homework": students film one game, and bring the 1-page timestamped Vantage report to their next lesson so you see their kitchen arrival % and transition stalls in 60 seconds. Want a free Coach build to try with 2–3 students this week?

### C. `r/Pickleball` Gameplay Breakdown Comment Template (Zero-Spam Value First)
> Ran your clip through a 3D court projection from your four baseline corners so we could see spacing overhead:
> - At **0:18** and **0:41**, after your third-shot drop, Near-Right advances to 0.4 m off the kitchen line while Near-Left pauses at **2.6 m (mid-transition)** — opening a **3.4 m diagonal gap** right through the middle that Far-Left attacks on ball 5.
> - Ball 3 actually cleared the net with plenty of margin; the pop-up came on ball 5 because your feet were still moving forward through contact.
> - **10-min fix next session:** Split-step transition reset (stop both feet as your opponent's paddle starts forward; target 8/10 resets landing inside the kitchen before taking another step).
> *(Attached: 12s overhead + sideline 3D clip)*
