# 💩 Poop Map

An iOS app (SwiftUI) with a Supabase backend.

## Features

- **Email login** and a username friends can add you by.
- **Lock a poop 🔒:** saves your location, the type (🐍 long, 🤏 short, 🪨 hard, 💩 solid, 💦 liquid), and an optional photo and caption.
- **Map 🗺️:** Apple Maps, starting on the Bay Area, with a pin for every poop. Filter by mine, friends', or all.
- **Feed 📸:** your poops and your friends', newest first.
- **Stats 📊:** today's count, average per day, a 7-day chart, and a breakdown by type.
- **Friends 👥:** add by username, accept requests. Only you and your friends can see your poops.
- **Locket-style widget 📱:** your friends' latest poop on your home screen. iOS decides how often it refreshes, roughly every 15–60 minutes.

## Setup

### 1. Supabase

1. Create a project at [supabase.com](https://supabase.com).
2. In **SQL Editor**, run [`supabase/schema.sql`](supabase/schema.sql), then [`supabase/migrations/002_friends_poop_logs.sql`](supabase/migrations/002_friends_poop_logs.sql).
3. (Optional, for faster testing) Go to **Authentication → Sign In / Providers → Email** and turn off **Confirm email**.
4. Under **Project Settings → API**, copy the **Project URL** and the **anon public** key.

### 2. App secrets

```bash
cp Shared/Secrets.swift.example Shared/Secrets.swift
```

Fill in your URL and anon key in `Shared/Secrets.swift`. Git ignores this file, and both the app and the widget use it.

### 3. Build

Requires Xcode 16+ and iOS 17+. The Xcode project is generated from `project.yml` using [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
brew install xcodegen
xcodegen
open PoopMap.xcodeproj
```

To run it on a phone, set `DEVELOPMENT_TEAM` in `project.yml` to your own team ID. Run `xcodegen` again whenever you add or remove files.

## Project layout

```
PoopMap/              the app
  PoopMapApp.swift    login → username → tabs
  AppModel.swift      shared state: profile, poops, friends
  Services.swift      Supabase queries for poops, profiles, friends
  LogPoopView.swift   lock-a-poop screen (location, type, photo)
  MapScreen.swift     map with poop pins
  FeedScreen.swift    feed + poop card
  StatsScreen.swift   per-day chart and type breakdown
  FriendsScreen.swift add and accept friends
PoopWidget/           home screen widget
Shared/               used by app and widget (client, models, secrets)
supabase/             database setup and migrations
```
