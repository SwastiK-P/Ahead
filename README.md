<div align="center">

<img src="docs/images/logo.png" width="150" alt="Ahead app icon: a white glass medical cross with three speed lines, on red">

# Ahead

An iPad app for emergency care in Mumbai. It picks the hospital where a patient will be treated soonest,
not just the closest one, and alerts that hospital before the ambulance arrives.

![iPadOS 26+](https://img.shields.io/badge/iPadOS-26%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/SwiftUI-Liquid%20Glass-0A84FF)

</div>

<img src="docs/images/home.jpg" alt="Ahead home screen: a map of Mumbai with hospital pins, cards for Ambulance Crew, Emergency Department and Family, and a City Now panel with traffic, rain, tide and flooding">

## Features

The app has three roles. Each can open in its own window, so they can run side by side with Stage Manager.

**Ambulance Crew**
- Pick the emergency in one tap, or describe the case out loud and let the fields fill in.
- See hospitals ranked by expected time to treatment, with the reasons for each rank.
- See closer hospitals that can't take the patient, and why (for example, *No cath lab*).
- Navigate turn by turn on the Apple Maps route, with ETAs shown as a range.
- Send a pre-alert to the hospital and follow its status: sent, seen, accepted.

**Emergency Department**
- Incoming patients with a countdown, live vitals and the ambulance on a map.
- *Prepare now* tasks, such as *Activate cath lab* or *O-neg × 2 units*.
- Accept or divert, and update beds, staff on duty and equipment in a few taps.

**Family**
- Which hospital, the arrival time and whether the ER is ready. No clinical details are shown.
- Directions, a reference number for the desk and a checklist of what to bring.

<table>
<tr>
<td width="50%"><img src="docs/images/ranking.jpg" alt="Hospital ranking for a cardiac case"></td>
<td width="50%"><img src="docs/images/nav.jpg" alt="Turn-by-turn navigation with pre-alert status and vitals"></td>
</tr>
<tr>
<td width="50%"><img src="docs/images/board.jpg" alt="ER Board with an incoming trauma patient and readiness controls"></td>
<td width="50%"><img src="docs/images/family.jpg" alt="Family view following the ambulance to KEM Hospital"></td>
</tr>
</table>

## How it works

**Ranking.** [`MatchingEngine`](GoldenHour/Services/MatchingEngine.swift) first drops hospitals that lack
what the emergency needs, such as a cath lab for a heart attack or a PICU for a child. It then scores the
rest in minutes:

```
score = drive time + time to treatment at the hospital + risk of arriving to find it not ready
```

The lowest score wins. Readiness reports count for less as they get older, and stale hospitals are
marked *Unverified, call ahead*.

**Routing.** Routes come from Apple Maps. Ahead adjusts them for Mumbai's peak-hour traffic and for live
rain and tide at 16 known flood spots. If a route runs through a flooded spot, Ahead picks one that
avoids it.

**During the drive.** Ahead checks the destination every few seconds. If the hospital diverts, or a better
option appears, the crew is told. It never changes the destination on its own.

**Voice triage.** Speech is transcribed on the device, and Apple's on-device Foundation Model turns it
into triage fields. Audio is never stored.

More detail is in [HOW_IT_WORKS.md](HOW_IT_WORKS.md).

## Built with

SwiftUI and Liquid Glass, MapKit, ActivityKit and WidgetKit (Lock Screen Live Activity), Speech, and
Foundation Models. Weather and tide come from [Open-Meteo](https://open-meteo.com). There are no
third-party packages and no API keys to set up.

## Build and run

You need Xcode 27 and an iPad or iPad simulator on iPadOS 26 or later.

1. Open `GoldenHour.xcodeproj` and run the **GoldenHour** scheme.
2. To run on a device, choose your team under *Signing & Capabilities* for both targets (**GoldenHour** and
   **GoldenHourWidgetsExtension**).

Hospital readiness (beds, staff, equipment) is simulated in this version. Any changes made on the ER Board
are applied right away. The scenario menu (the sliders button) has a time-of-day clock, monsoon mode,
offline mode and playback speed for demos.

## Project layout

```
GoldenHour/
  App/          entry point, shared app state, crew session
  Models/       conditions, hospitals and readiness, pre-alert
  Data/         Mumbai hospitals, flood spots and traffic
  Services/     matching, routing, live weather, voice triage, Live Activity
  Crew/         ambulance crew screens
  Hospital/     ER Board
  Family/       family screens
  Shell/        role picker, info and scenario controls
  Design/       shared styles and map markers
  AppIcon.icon  Liquid Glass app icon (Icon Composer)
GoldenHourWidgets/  Lock Screen Live Activity
Shared/             code shared with the widget
```

*Golden Hour* is the project's codename, which is why the Xcode project uses it.

## App icon

A cross for care, with speed lines for getting there first. It is a layered Icon Composer file, so the
system renders it in Liquid Glass for every appearance:

<img src="docs/images/logo-appearances.png" alt="The icon in default, dark, clear light, clear dark, tinted light and tinted dark appearances">

## Limits

- Hospital readiness is simulated, and hospital capabilities come from public information. Do not use
  Ahead for real patients.
- All three roles share data on one iPad. There is no server, so pre-alerts don't reach other devices yet.
