# 💩 Poop Map

An iOS app (SwiftUI) with a Supabase backend.

**MVP so far:** sign up and log in with email and password, and a home feed where you post a photo with an optional caption.

## Setup

### 1. Supabase

1. Create a project at [supabase.com](https://supabase.com).
2. Open **SQL Editor**, paste in [`supabase/schema.sql`](supabase/schema.sql), and run it. This creates the `posts` table, a public `photos` storage bucket, and the security policies.
3. (Optional, for faster testing) Go to **Authentication → Sign In / Providers → Email** and turn off **Confirm email**. That way new accounts can log in right away.
4. Under **Project Settings → API**, copy the **Project URL** and the **anon public** key.

### 2. App secrets

```bash
cp PoopMap/Secrets.swift.example PoopMap/Secrets.swift
```

Fill in your URL and anon key in `PoopMap/Secrets.swift` (git ignores this file).

### 3. Build

Requires Xcode 16+ and iOS 17+.

The Xcode project is generated from `project.yml` using [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
brew install xcodegen
xcodegen
open PoopMap.xcodeproj
```

Pick an iPhone simulator and press Run. Run `xcodegen` again whenever you add or remove files.

## Project layout

```
PoopMap/
  PoopMapApp.swift   app entry; switches between login and home
  AuthView.swift     email/password login + sign up
  HomeView.swift     feed, photo picker, new post sheet
  Post.swift         Post model + Supabase queries/uploads
  Supabase.swift     shared Supabase client
supabase/
  schema.sql         database + storage setup
```
