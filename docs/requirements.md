# Vantage requirements

Vantage helps a pickleball player answer “where was I standing, and what should I practise next?” from one fixed-camera recording. A doubles pair or a club coach can review the same play with the player. In the team's 34-player survey, 32 selected correct results as important, 79% wanted tips while reviewing video later, and 59% cared about controlling who sees the recording. These were multiple-choice answers. They led the team to prioritize correctness and post-match review. See the Mid 2 presentation, slides 4–5, and the [go-to-market plan](go-to-market.md).

## What a player can do

| Requirement | Acceptance check | Scope on `main` |
| --- | --- | --- |
| Import one recording after play. A fixed view should include the whole court throughout the game. | Import a supported video locally, see progress, cancel without a completed game, then retry and reopen the saved result. | iPhone imports from Photos. The desktop browser sends the file to Vantage's local server. Each has its own library. |
| Inspect what the phone actually observed. | With networking disabled, open an imported game, scrub the video and check that the ball overlay follows the source timestamp. The overview shows duration and the share of frames with ball evidence. A synthetic sample is labeled. | The phone detects players and tracks the ball on-device. With four marked corners it estimates rallies, landing spots and position coverage by side. Individual player identification remains future work. |
| Review court position and shot placement on desktop. | Mark the four doubles-court corners on a clear frame. Open the completed game, play a rally from its timestamp, inspect a candidate landing and switch to an overhead replay. Check the estimate against the video. | The desktop pipeline estimates court positions, net crossings, rallies and bounce candidates. Tracking gaps or a poor camera angle limit these estimates. |
| Get coaching that a player can check. | Open a saved game and follow a review moment back to footage. Low coverage should be visible. Before requesting a provider review, the player can see what evidence goes to the selected provider. | Local guidance and optional AI review on desktop. The video coach sends selected stills and measurements. Court position is an estimate, and a tracking ID can change as partners cross. |
| Keep control of a saved game. | Reopen a completed game after relaunch. Delete its saved run through the confirmation and check that the game leaves that library. Check the source recording separately. | One local account per iPhone or desktop library. Team accounts and cross-device sync are deferred. |

Details and platform limits are in the [iPhone guide](../ios/README.md), [desktop guide](../pipeline/COACHING.md) and [design](design.md).

## What still needs evidence

| Release question | Acceptance evidence |
| --- | --- |
| Does the detector find the ball on real courts? | Exceed **60% recall** on a frozen, independently labeled real-court pickleball test set. Report detector-only recall, observed tracker recall, precision and the number of visible labels by clip. The v1 Core ML tracker scored 61.6% recall and 96.2% precision on one clip used to select its threshold. Frame coverage, including the Mid 1 demo, cannot establish this result. See the [model card](../ml/models/pickleball-v1.json) and [QA protocol](qa-plan.md). |
| Can a player leave the phone usable after a match? | On a physical iPhone, record sustained analysis FPS and wall time per match-hour. Time media preparation/compression separately at different resolutions and frame rates, including while switching apps and locking the phone. The Mid 2 TA reported 12 minutes to compress a 10-minute recording. Background processing is an open requirement. The current iPhone guide asks the player to keep Vantage open. |
| May the team collect and reuse this footage? | Before a team filming session, confirm venue permission and obtain participant consent under the reviewed agreement. Record the scope of consent for recording, team access, QA retention, training, and any external processing or distribution. Specify who holds copies, for how long, and whom participants can contact about withdrawal or deletion. Keep forms and identifiable footage outside this repository. |

Mid 2 reported a drafted recording agreement awaiting legal review. An approved agreement and signed permissions are prerequisites for new team collection. If approval is pending, use the synthetic sample or footage already cleared for the specific test. A player's decision to review a local recording grants the team no permission to collect it. Choosing the external coach introduces a separate disclosure to a provider.

The Fall milestone is post-match pickleball review. Live overlays, between-game tips, LiDAR depth and shared team libraries are later work. Mid 1 slides 3, 9–10 and 12 record the change in scope and planned court tests. Mid 2 slides 3–5, 7 and 10 give the survey, mobile scope and Dec 4 gates. The Mid 2 feedback sheet, pp. 1–2, requests the consent follow-up and compression benchmarks.
