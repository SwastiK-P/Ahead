# Golden Hour: how it works

*iPad app · Crew + Hospital ER · PS-01 Mumbai*

## 1. The idea in one sentence
Most systems ask **"which hospital is closest?"** Golden Hour asks **"where will this patient get treated soonest?"** It then tells that hospital to get ready before the ambulance arrives.

---

## 2. The algorithm in five steps
The code is in `GoldenHour/Services/MatchingEngine.swift`. It is pure Swift with no UI or network code, so it is easy to test and reuse for other cities.

### Step 1: Filter by what the patient needs
Each emergency type needs specific things:

| Emergency | Must have |
|---|---|
| Heart attack (STEMI) | Cath lab, interventional cardiologist, ICCU bed |
| Stroke | CT scanner, thrombolysis, neurologist |
| Major trauma | Trauma team, emergency OT, blood bank, CT, ICU (+ neurosurgeon if head injury) |
| Obstetric | Obstetrician, OT, blood bank (+ NICU if preterm) |
| Paediatric | Paediatrician, PICU |
| Burns | Burns unit bed, ICU |
| Respiratory | ICU bed, ventilator |
| Snakebite / poisoning | Anti-snake venom, ICU, ventilator |

A hospital that doesn't offer something on the list is set aside. **It is not hidden**: it appears under "Closer, but not ready" with the reason, for example *"Rajawadi · 0.9 km · No cath lab"*.

### Step 2: Check readiness, and how much to trust it
For each requirement we look at the hospital's last report, such as "ICU: 2 free" or "cardiologist on duty". **A report becomes less trustworthy as it ages:**

```
trust = e^(−age / τ)        τ = 25 min for beds, 90 min for specialist rosters, 4 h for blood stock
P(available) = trust × (what the report said) + (1 − trust) × (what's typical at this hour)
```

- A report from 2 minutes ago counts almost fully.
- A report from 5 hours ago barely counts. We fall back on the typical value for that kind of hospital at that hour, and the card shows **Unverified, call ahead**.
- If a requirement is confidently unavailable right now, such as *"No cath lab team tonight"* or *"No ICU bed free"*, the hospital moves to "not ready".
- If a crew reports being **turned away**, that hospital drops for every other crew immediately.

The probability that the **whole** hospital is ready is the product of the probabilities for each requirement.

### Step 3: Route like a Mumbaikar
1. **Apple Maps** (MapKit) gives the real road route and alternatives for the 6 most promising hospitals.
2. We add the **Mumbai layer** on top:
   - **Peak-hour congestion** by hour of day.
   - **Live rainfall** at 16 known flood hotspots, and **live tide height**.
   - The **ETA is shown as a range** (for example *14–19 min*), never one falsely exact number.
3. **Flood avoidance:** a hotspot (Hindmata, Andheri Subway, Milan Subway, Gandhi Market and others) counts as flooded when live rain is heavy (≥15 mm/h), or moderate rain coincides with high tide (≥4.3 m). Monsoon simulation mode also floods them.
   - If the fastest route passes through one, we choose an Apple alternative that doesn't.
   - If every alternative floods, we **detour through a safe waypoint** beside the flood.

### Step 4: Score everything in minutes
```
Score = drive time (pessimistic, p75)
      + door-to-treatment time   (typical time × ER load factor + wait for a busy cath lab)
      + (1 − P(ready)) × re-transfer penalty (≈40 min: arriving to "no bed" and moving on)
      − small bonuses            (useful extras; government/scheme hospital if family prefers free care)
```
**The lowest score wins.** Everything is in minutes, so every number can be explained. The selected card shows this as a 3-colour bar: **blue** = drive, **gold** = time to treatment, **red** = risk.

### Step 5: Explain, then keep watching
- Every hospital card lists plain-language reasons: *"Cath lab ready · cardiologist on duty · ICCU 2 free"*, *"ER busy → +13 min"*, *"Route avoids Hindmata (flooding)"*.
- A headline sums it up: *"Nearest is Rajawadi (0.9 km), no cath lab. Kokilaben is ready."*
- **While the ambulance is driving**, the app re-checks the destination every 4 seconds:
  - **Hospital diverts** → the crew immediately gets the next best hospital from its *current* position.
  - **Cath lab goes down or the ICU fills** → *"Better option: Nanavati (~9 min sooner). Switch / Keep"*.
  - **No acknowledgement in 90 s** → prompt to call the ER directly.
- **The app never switches automatically.** It is decision support; the crew decides.

---

## 3. The pre-alert
When the crew taps **Go · send pre-alert**:

1. The hospital's ER Board shows a new card instantly: condition, countdown to arrival, live ambulance position on a map, vitals with trend lines, **"Prepare now"** asks (*Activate cath lab*, *O-neg × 2 units*…), and the full **ATMIST** handover. A **Live Activity** also appears on the iPad Lock Screen.
2. The ER taps **Accept**. The crew's timeline updates to *Accepted · Resus 2*. Or the ER taps **Divert**, and the crew is re-routed.
3. Vitals and ETA update live during the drive.
4. **In a tunnel** (offline), updates are queued and sent automatically when signal returns. The crew sees *Offline · 3 queued*.
5. **Privacy (DPDP Act 2023):** the pre-alert never contains the patient's name, phone or address. It carries only the age band, sex, clinical picture and vitals.

---

## 4. What is live, what is real, what is simulated

| Data | Status | Source |
|---|---|---|
| Road routes, alternatives, base travel time | 🟢 **LIVE** | Apple Maps · MapKit `MKDirections` |
| Street-level view of each hospital | 🟢 **LIVE** | Apple Maps Look Around (launched across India, Nov 2026) |
| Hospital identity, phone, exact pin | 🟢 **LIVE** | Apple Maps `MKLocalSearch`, checked at app launch |
| Rainfall at 16 flood hotspots | 🟢 **LIVE** | Open-Meteo forecast API (free, no key), refreshed every 10 min |
| Tide height, Mumbai harbour | 🟢 **LIVE (modelled)** | Open-Meteo Marine API sea level + 2.51 m chart-datum offset |
| Turn-by-turn in Apple Maps app | 🟢 **LIVE** | `MKMapItem.openMaps`, one tap |
| 39 hospitals: names & locations | 🔵 **REAL, static** | OpenStreetMap (Nominatim lookup, Dec 2026). 4 approximate, refined by Apple Maps |
| What each hospital offers | 🔵 **REAL, static** | Public hospital information. **Verify before real use** |
| 16 chronic flood hotspots | 🔵 **REAL, static** | BMC-reported waterlogging spots via press reports. Coordinates approximate |
| ICU/ICCU/NICU/PICU beds, cath lab, specialists on duty, blood, anti-venom, ER load | 🟡 **SIMULATED** | `ReadinessSimulator`: realistic day/night patterns. **Edits made on the ER Board are real inputs** |
| Peak-hour congestion factor | 🟣 **MODELLED** | Hour-of-day table, to be calibrated with real trip data |
| Ambulance movement | 🟡 **SIMULATED** | Moves along the *real* Apple route, sped up (×1 to ×20) |
| Patient vitals | 🟡 **SIMULATED** | Typical values for the condition, with drift; crew can edit |
| Monsoon mode | 🟡 **SIMULATED** | Forces flood hotspots on, because December is dry |
| BMC live bed dashboard | ⚪ **NOT AVAILABLE** | Announced 2026; no public API found. Adapter slot ready |
| IMD warnings / Traffic Police closures | ⚪ **NOT AVAILABLE** | No open feed; live rainfall thresholds are used instead |

The same table is inside the app: tap **ⓘ** in any screen.

### Why readiness is simulated
No public, real-time source of ICU beds, on-duty specialists or blood stock exists for Mumbai. That gap is exactly what the problem statement describes. Our answer has two parts:
1. **The ER Board itself becomes the live feed.** Any hospital with an iPad can update in about 10 seconds, with a "Confirm all" button at shift handover.
2. A **documented schema** (`Readiness` in `Hospital.swift`), so hospital IT systems or a future BMC dashboard can plug in. Every report carries a timestamp and source, so the engine knows how far to trust it.

---

## 5. Running it
1. Open `GoldenHour.xcodeproj` in Xcode 27.
2. For a **real iPad**: select both targets (GoldenHour and GoldenHourWidgetsExtension). Under *Signing & Capabilities*, choose your team; bundle IDs are `com.singularity.goldenhour` and `com.singularity.goldenhour.widgets`.
3. Run on an iPad (iPadOS 26+) or the iPad Pro 13" simulator.

**Demo script (3 minutes)**
1. Tap **Side-by-side demo**. The ER Board opens in a second window; arrange both with Stage Manager.
2. Crew: pick **Night STEMI** (Ghatkopar, 23:10), then tap **Find the ready hospital**. Point out the greyed-out nearest hospitals and the reasons they were skipped.
3. Tap **Go · send pre-alert**. The ER Board lights up, and the Lock Screen shows the Live Activity.
4. On the ER Board, tap **Accept**. The crew timeline shows *Accepted · bay*.
5. On the ER Board, set the cath lab to *No team* or switch **On diversion**. The crew gets *"Better option… Switch / Keep"*.
6. Open the **slider menu** (⚙︎) → **Monsoon simulation**, then run **Monsoon trauma** (Dadar 19:00). Routes avoid Hindmata.
7. Open the slider menu → **Simulate tunnel**. Updates queue, then flush when you turn it off.

## 6. Project map
```
GoldenHour/
  App/         GoldenHourApp (3 window types), AppModel (shared hub), CrewSession (crew logic)
  Models/      Clinical (conditions, capabilities, vitals), Hospital + Readiness schema, PreAlert (ATMIST)
  Data/        MumbaiData: City Pack (hospitals, flood hotspots, presets, scenarios, congestion)
  Services/    MatchingEngine · RoutingService · LiveDataService · ReadinessSimulator · LiveActivityCenter
  Design/      Theme: Liquid Glass helpers, Golden Hour ring, markers, chips, score bar
  Crew/        CrewView (map), IntakePanel, RankingPanel, EnRouteViews (HUD, timeline, banners, arrival)
  Hospital/    HospitalBoardView (incoming cards), ReadinessEditor (10-second updates)
  Shell/       RoleSelectView, DataSourcesView (+ in-app "How matching works"), status controls
Shared/        PreAlertAttributes (Live Activity model)
GoldenHourWidgets/  Live Activity UI (Lock Screen)
```
