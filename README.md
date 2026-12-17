<div align="center">

<img src="docs/images/logo.png" width="160" alt="Ahead app icon: a white medical cross whose right arm becomes an arrow, on a red rounded square">

# Ahead

**Most apps send the ambulance to the closest hospital. Ahead sends it to the one that will treat the patient soonest.**

An iPad app for Mumbai's emergency crews, emergency departments and families. It ranks hospitals by
expected time to treatment, routes around monsoon flooding, and tells the hospital to get ready
before the ambulance arrives.

![iPadOS 26+](https://img.shields.io/badge/iPadOS-26%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI%20%C2%B7%20Liquid%20Glass-0A84FF)
![Xcode 27](https://img.shields.io/badge/Xcode-27-147EFB?logo=xcode&logoColor=white)
![No API keys](https://img.shields.io/badge/API%20keys-none%20needed-34C759)

</div>

<img src="docs/images/ranking.jpg" alt="Ahead ranking hospitals for a cardiac case: Lilavati is the best match with an 87 readiness score and a 17 to 23 minute drive; Hinduja, Holy Family, Gleneagles and Sion follow; Bhabha Bandra is closer but has no cath lab.">

## Contents

- [The idea](#the-idea)
- [Three roles, one iPad](#three-roles-one-ipad)
- [How a hospital is chosen](#how-a-hospital-is-chosen)
- [Routing in Mumbai](#routing-in-mumbai)
- [The pre-alert](#the-pre-alert)
- [Voice triage](#voice-triage)
- [What is live, real or simulated](#what-is-live-real-or-simulated)
- [Architecture](#architecture)
- [Build and run](#build-and-run)
- [Demo script](#demo-script)
- [Project layout](#project-layout)
- [Privacy and safety](#privacy-and-safety)
- [Limits](#limits)

## The idea

A heart attack patient taken to the nearest hospital can arrive at a door with no cath lab team, no free
ICCU bed or a saturated ER, and lose the minutes that matter most while being moved on. Ahead asks a
different question: **where will this patient be treated soonest?**

Every hospital gets one number, in minutes, made of the drive, the wait for treatment once there, and the
risk of arriving to find it isn't ready. The lowest number wins, and every part of it is explained.
Hospitals that are closer but not ready are never hidden; they are listed with the reason, for example
*"Bhabha Bandra · 1.4 km · No cath lab"*.

Four principles hold across the app:

1. **Ready, not nearest.** Hospitals are ranked by expected time to treatment, not distance.
2. **Every rank is explained.** Each card says what is ready, what is limited and what it costs in minutes.
3. **Old reports count for less.** Readiness data loses weight as it ages, and stale hospitals are marked *Unverified, call ahead*.
4. **The crew decides.** Ahead suggests a better hospital mid-route but never switches on its own.

## Three roles, one iPad

<table>
<tr>
<td width="50%"><img src="docs/images/home.jpg" alt="Home screen: the Mumbai map with hospital pins, three role cards for Ambulance Crew, Emergency Department and Family, and a City Now panel showing peak-hour traffic, rain, tide, flooding and verified hospitals"></td>
<td width="50%"><img src="docs/images/intake.jpg" alt="New case: a Describe the Case voice button, the pickup location, and a grid of emergencies with STEMI selected"></td>
</tr>
<tr>
<td><b>Home.</b> Pick a role. <i>City Now</i> shows peak-hour traffic, live rain and tide, active flooding and how many hospitals Apple Maps has verified.</td>
<td><b>Ambulance Crew · intake.</b> Choose the emergency in one tap, or describe the case out loud and let the fields fill in.</td>
</tr>
<tr>
<td><img src="docs/images/nav.jpg" alt="Turn-by-turn navigation in 3D with the next manoeuvre, arrival time as a range, the pre-alert timeline Sent, Seen, Accepted, Arrived, and editable vitals"></td>
<td><img src="docs/images/board.jpg" alt="ER Board at KEM: an incoming major trauma patient arriving in 3:58 with live vitals, a map of the ambulance, Prepare Now tasks, and a Readiness panel with ICU, ICCU and NICU steppers"></td>
</tr>
<tr>
<td><b>Ambulance Crew · en route.</b> In-app turn-by-turn on the real Apple Maps route, with the pre-alert's progress and live vitals beside it.</td>
<td><b>Emergency Department.</b> Incoming patients with a countdown, trending vitals and <i>Prepare now</i> tasks. The readiness panel is the hospital's live feed: about ten seconds to update.</td>
</tr>
<tr>
<td colspan="2"><img src="docs/images/family.jpg" alt="Family view: arriving in 8:05 at KEM Hospital, the ER has seen the alert, directions, a desk reference number, and a What to Bring checklist"></td>
</tr>
<tr>
<td colspan="2"><b>Family.</b> Where the patient is going, when they'll arrive and whether the ER is ready, with directions, the number to give at the desk and a checklist of what to bring. No clinical data is shown.</td>
</tr>
</table>

Each role can also open in its own window, so with Stage Manager the crew, ER Board and family views run
side by side and a pre-alert can be watched leaving the ambulance and landing in the ER.

## How a hospital is chosen

[`MatchingEngine`](GoldenHour/Services/MatchingEngine.swift) is pure Swift: no UI, no network, the same
answer for the same input. It works in four steps.

### 1. Filter by what the patient needs

| Emergency | Must have |
|---|---|
| Cardiac (STEMI) | Cath lab, interventional cardiologist, ICCU bed |
| Stroke | CT scanner, thrombolysis, neurologist |
| Major trauma | Trauma team, emergency OT, blood bank, CT, ICU (+ neurosurgeon for head injury) |
| Obstetric | Obstetrician, emergency OT, blood bank (+ NICU if preterm) |
| Paediatric | Paediatrician, PICU |
| Burns | Burns unit bed, ICU |
| Respiratory | ICU bed, ventilator |
| Poisoning / snakebite | Anti-snake venom, ICU, ventilator |

A hospital without a requirement moves to **Closer, but not ready** with the reason. So does one that is
on diversion, or one whose latest report confidently says a requirement is unavailable right now.

### 2. Check readiness, and how far to trust it

Each requirement is compared with the hospital's last report. A report's weight decays with age:

```
confidence   = e^(−age / τ)
P(available) = confidence × reported + (1 − confidence) × typical for this hospital at this hour
P(ready)     = product of P(available) over every requirement
```

| Report about | τ (minutes) |
|---|---|
| ICU, ICCU, NICU, PICU, burns beds, ventilators, OT, cath lab | 25 |
| Specialists on duty | 90 |
| CT, MRI, thrombolysis | 180 |
| Blood stock, anti-snake venom | 240 |

When confidence falls below 0.3 the hospital is shown as **Unverified, call ahead**. If a crew reports
being turned away, that capability drops for every other crew at once.

### 3. Score everything in minutes

```
score = drive time (p75)
      + door-to-treatment (typical minutes × ER load factor + wait for a busy cath lab)
      + (1 − P(ready)) × re-transfer penalty      // 40 min for cardiac, stroke, trauma, obstetric; 32 otherwise
      − small bonuses                             // useful extras; government or scheme hospital if preferred
```

**Lowest score wins.** The best match shows this as a three-part bar: drive, time to treatment, and risk.

### 4. Explain, then keep watching

Each card lists plain reasons: *"Cath lab ready · Cardiologist on duty · ICCU 2 free"*, *"ER busy → +13 min
to treatment"*, *"Route avoids Hindmata (flooding)"*. While the ambulance drives, the destination is
re-checked every 4 seconds:

- **The hospital diverts** → the crew gets the next best hospital from where the ambulance is now.
- **A requirement fails** (cath lab goes down, ICU fills) → *Better option: Nanavati, ~9 min sooner. Switch / Keep.*
- **No acknowledgement within 90 seconds** → a prompt to call the ER.

## Routing in Mumbai

1. Hospitals are screened with a quick estimate, then the six most promising are routed with
   **Apple Maps** (`MKDirections`, with alternatives).
2. Apple's travel time is adjusted for Mumbai: an hour-of-day **congestion** table, **live rainfall**,
   and a delay for each flood hotspot the route crosses.
3. ETAs are shown as a **range** (p50 to p90), never as one falsely exact number.
4. **Flood avoidance.** Each of 16 chronic hotspots (Hindmata, Andheri Subway, Milan Subway, Gandhi Market
   and others) is treated as flooded when its live rain is ≥ 15 mm/h, or ≥ 7.5 mm/h at high tide
   (≥ 4.3 m). If the fastest route crosses one, Ahead picks an alternative that doesn't, or detours
   through a safe waypoint.
5. **Look Around** shows the hospital entrance, and one tap hands the route to the Maps app.

## The pre-alert

Tapping **Start** sends the pre-alert:

1. The ER Board shows the patient at once: condition, countdown, live ambulance position, vitals with
   trends, *Prepare now* tasks (*Activate cath lab*, *O-neg × 2 units*…) and the full ATMIST handover.
   A **Live Activity** appears on the Lock Screen.
2. The ER taps **Accept** (the crew's timeline moves to *Accepted*) or **Divert** (the crew is re-routed).
3. Vitals and ETA update throughout the drive.
4. **Offline** (in a tunnel), updates queue and send automatically when signal returns.
5. The family view follows along: *ER has seen it · The emergency team is getting ready.*

## Voice triage

**Describe the Case** lets the crew talk instead of tap. On-device speech recognition (`SpeechAnalyzer`,
Indian English where available) transcribes the description, and Apple's on-device Foundation Model
fills a `@Generable` `SpokenTriage` type: emergency, age group, sex, unresponsive, severe bleeding, head
injury, preterm, a preference for a government hospital, and the pickup area. The crew confirms what was
filled in. Audio is processed on the device and never stored. Without Apple Intelligence, simple
keyword rules are used instead.

## What is live, real or simulated

| Data | Status | Source |
|---|---|---|
| Road routes, alternatives, base travel time | 🟢 Live | Apple Maps · `MKDirections` |
| Hospital street view | 🟢 Live | Apple Maps Look Around |
| Hospital identity, phone, exact pin | 🟢 Live | Apple Maps `MKLocalSearch`, checked at launch |
| Rainfall at 16 flood hotspots | 🟢 Live | [Open-Meteo](https://open-meteo.com) forecast API (free, no key) |
| Tide height, Mumbai harbour | 🟢 Live (modelled) | Open-Meteo Marine API sea level + chart-datum offset |
| 39 hospitals: names and locations | 🔵 Real, static | OpenStreetMap, refined by Apple Maps |
| What each hospital offers | 🔵 Real, static | Public hospital information. **Verify before real use** |
| 16 chronic flood hotspots | 🔵 Real, static | BMC-reported waterlogging spots; coordinates approximate |
| Beds, cath lab, specialists, blood, anti-venom, ER load | 🟡 Simulated | `ReadinessSimulator` with day and night patterns. **Edits on the ER Board are real inputs** |
| Peak-hour congestion | 🟣 Modelled | Hour-of-day table |
| Ambulance movement | 🟡 Simulated | Moves along the real Apple Maps route, ×1 to ×20 |
| Patient vitals | 🟡 Simulated | Typical values for the condition with drift; the crew can edit them |
| Monsoon mode | 🟡 Simulated | Forces the flood hotspots on |

The same table is in the app: tap **ⓘ** on any screen.

**Why readiness is simulated.** Mumbai has no public, real-time source for ICU beds, on-duty specialists or
blood stock. Ahead's answer is that the **ER Board becomes the live feed**: any hospital with an iPad can
update its readiness in about ten seconds, with **Confirm All as Current** at shift handover. The
[`Readiness`](GoldenHour/Models/Hospital.swift) schema carries a timestamp and source on every report, so
hospital IT systems or a future civic bed dashboard can plug into the same slot.

## Architecture

```mermaid
flowchart LR
    subgraph roles["Windows"]
        Crew["CrewView<br/>intake · ranking · navigation"]
        Board["HospitalBoardView<br/>incoming · readiness"]
        Family["FamilyView"]
    end
    Crew & Board & Family --> Model["AppModel<br/>shared state · pre-alerts · floods"]
    Crew --> Session["CrewSession<br/>rank · drive · re-check every 4 s"]
    Session --> Engine["MatchingEngine<br/>filter · trust · score · explain"]
    Session --> Routing["RoutingService<br/>Apple Maps + flood detours"]
    Model --> Live["LiveDataService<br/>Open-Meteo rain + tide"]
    Model --> Sim["ReadinessSimulator"]
    Model --> LA["LiveActivityCenter"]
    LA --> Widget["GoldenHourWidgets<br/>Lock Screen Live Activity"]
    Engine --> City["MumbaiData<br/>City Pack: hospitals, hotspots, congestion"]
    Crew --> Voice["VoiceTriage<br/>SpeechAnalyzer + Foundation Models"]
```

- **One shared model.** `AppModel` is the hub every window reads, so a pre-alert sent from the crew window
  appears on the ER Board immediately.
- **City Packs.** Everything specific to Mumbai (hospitals, flood hotspots, congestion, demo scenarios)
  lives in [`MumbaiData`](GoldenHour/Data/MumbaiData.swift). Another city is a new data file, not new logic.
- **Design.** SwiftUI with Liquid Glass and system colours only, so Light and Dark Mode, Dynamic Type and
  accessibility come from the system. Helpers live in [`Theme.swift`](GoldenHour/Design/Theme.swift).

Built with SwiftUI, MapKit, ActivityKit and WidgetKit, Speech, Foundation Models and Swift Concurrency.
No third-party dependencies and no API keys.

## Build and run

**Requirements:** Xcode 27 and an iPad or iPad simulator on iPadOS 26 or later. Voice triage's model needs
a device with Apple Intelligence turned on; everything else works without it.

1. Open `GoldenHour.xcodeproj` and choose the **GoldenHour** scheme.
2. To run on a device, select both targets (**GoldenHour** and **GoldenHourWidgetsExtension**) and choose
   your team under *Signing & Capabilities*. Bundle IDs are `com.singularity.goldenhour` and
   `com.singularity.goldenhour.widgets`; change them if they clash with your team.
3. Run. Allow location so the crew view can start where you are.

From the command line:

```bash
xcodebuild -project GoldenHour.xcodeproj -scheme GoldenHour -destination 'platform=iOS Simulator,name=iPad Air 11-inch (M4)' build
```

Debug builds accept a launch argument that opens straight on a seeded ER Board:

```bash
xcrun simctl launch booted com.singularity.goldenhour -demoBoard
```

## Demo script

About three minutes. Open the scenario menu (the sliders button) for the clock, monsoon, tunnel and
playback speed.

1. Open the crew view and the ER Board in two windows with Stage Manager.
2. Crew: load **Night STEMI** (Ghatkopar, 23:10) and tap **Find Ready Hospitals**. Point out the closer
   hospitals listed as not ready, and why.
3. Tap **Start**. The ER Board lights up and the Live Activity appears.
4. On the ER Board, tap **Accept**. The crew timeline shows *Accepted*.
5. On the ER Board, set the cath lab to *No team* or turn on **On Diversion**. The crew sees
   *Better option… Switch / Keep*.
6. Turn on **Monsoon Simulation** and load **Monsoon trauma** (Dadar, 19:00). Routes avoid Hindmata.
7. Turn on **Simulate Tunnel (Offline)**. Updates queue, then send when it's turned off.

Other scenarios: **Peak-hour stroke** (Andheri, 18:30) and **Obstetric bleed** (Mankhurd, 02:40).

## Project layout

```
GoldenHour/
  App/            entry point (four window types), AppModel, CrewSession
  Models/         conditions, capabilities, vitals; Hospital + Readiness schema; PreAlert (ATMIST)
  Data/           MumbaiData: the Mumbai City Pack
  Services/       MatchingEngine, RoutingService, LiveDataService, ReadinessSimulator,
                  LiveActivityCenter, VoiceTriage
  Crew/           map, intake, ranking, navigation, en-route views, voice triage UI
  Hospital/       ER Board, readiness editor, debug demo seed
  Family/         family view and its scripted demo journey
  Shell/          role picker, data sources (ⓘ), scenario controls
  Design/         Liquid Glass helpers, map markers
  Assets.xcassets app icon and accent colour
GoldenHourWidgets/  Lock Screen Live Activity
Shared/             types shared with the widget extension
Config/             Info.plists
docs/images/        README images
HOW_IT_WORKS.md     the algorithm in more depth
PLAN.md             the original product plan
```

*Golden Hour* is the project's codename, which is why the Xcode project and targets use it.

## Privacy and safety

- **No identity in the pre-alert.** It carries age band, sex, clinical picture and vitals: never the
  patient's name, phone number or address, in line with India's DPDP Act 2023.
- **Voice stays on the device.** Speech recognition and the triage model run locally; audio is not stored.
- **Network use** is limited to Apple Maps and Open-Meteo's public weather and marine APIs.
- **Decision support only.** The crew chooses the hospital. Ahead never switches destination on its own.

## Limits

- Hospital readiness is **simulated** unless entered on the ER Board. Do not use Ahead for real patients.
- Hospital capabilities come from public information and may be out of date.
- Flood hotspot coordinates are approximate, and only 16 of the city's several hundred flood-prone spots
  are included.
- Congestion is an hour-of-day model, not live traffic, layered on Apple's ETA.
- Crew, ER and family share state on one device; there is no server yet, so a pre-alert does not travel
  between separate iPads.
