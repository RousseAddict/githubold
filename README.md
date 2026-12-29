<p align="center">
  <img src="assets/githubold_icon_1024.png" width="120" alt="githubold">
</p>

<h1 align="center">githubold</h1>

<p align="center">
  A GitHub client for <b>iOS 12</b> — the <code>ios12</code> branch.<br>
  Written in Swift against the GitHub REST API.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/license-GPL--3.0-blue.svg" alt="GPL-3.0">
  <img src="https://img.shields.io/badge/iOS-12.2%2B-lightgrey.svg" alt="iOS 12.2+">
  <img src="https://img.shields.io/badge/arm64-iPhone%205s%2B-lightgrey.svg" alt="arm64">
  <img src="https://img.shields.io/badge/Swift-5-orange.svg" alt="Swift 5">
</p>

---

This branch is the iOS 6/7 app on `main`, moved to iOS 12 (built for an iPhone 5s on
iOS 12.5.8). The mechanics are the same — the same API layer, ETag cache,
keychain token, paging, reading themes and write actions — with an interface rebuilt for
iOS 12 and the iOS 6 workarounds taken out.

Sign in with a Personal Access Token, kept in the keychain. No analytics, no crash
reporter, no phone-home — `api.github.com` is the only host the app talks to, plus
`avatars.githubusercontent.com` and the images a README or a thread embeds.

> An independent project, not affiliated with or endorsed by GitHub, Inc.

---

## Features

- **Repos** — yours, starred, and repo search. Rendered README under a native header
  (owner, description, stars and forks, Star button, Code / Issues / Pull Requests /
  Commits / Actions), file tree with a branch and tag switcher, and a code viewer with
  syntax highlighting and line numbers.
- **Commits** — the history of a ref; a commit opens its whole message (rewrapped for
  the screen, selectable, links tappable), author, committer and co-authors, SHA (tap
  to copy), parents, signature, line totals and the changed files, with a link to
  GitHub for the diff.
- **Issues & PRs** — open/closed lists with label chips, the full thread with avatars,
  comment, close/reopen, merge (merge commit, squash or rebase).
- **Actions** — run history with status, the latest run on the repo screen ("passing",
  "failing"), and manual `workflow_dispatch`.
- **Notifications** — unread/all, swipe to mark read, mark everything read, and the
  unread count on the Inbox tab.
- **Also** — profile with counts, rate-limit readout, ETag-conditional response cache,
  Light / Sepia / Night themes and a reading text size.

Read plus light write: nothing here creates or deletes a repo, a branch or an issue.

### What changed from `main`

| | iOS 6/7 (`main`) | iOS 12 (`ios12`) |
|---|---|---|
| Transport | static libcurl 8.20 + OpenSSL 3.4 + a bundled CA file, one transfer at a time | `URLSession` (system TLS 1.2, HTTP/2, gzip), requests in parallel |
| Documents | `UIWebView`, images fetched by hand and saved as files, SVG badges stripped | `WKWebView` with JavaScript off, images load themselves, SVG works |
| Layout | hand-placed frames, fixed row heights | Auto Layout, self-sizing rows, Dynamic Type in lists |
| Chrome | dark bars, `UIAlertView`, custom two-way toggles | large titles, search bar, `UIAlertController`, segmented controls, swipe actions, in-app Safari for links |
| Night theme | documents only | the whole app (iOS 12 has no system dark mode) |
| Icons | Phosphor PNGs | drawn in code (`Icons.swift`), template-tinted |
| Size | 16 MB IPA (Swift 5.1.5 runtime + libcurl + OpenSSL) | ~0.4 MB IPA, ~0.9 MB app (the Swift runtime ships with iOS 12.2+) |

---

## Install

**Ad-hoc signed**, so it installs on a jailbroken device with AppSync (Filza → Install)
but not on a stock one — re-sign it with your own certificate for that.

On first launch, paste a classic token with the `repo`, `read:user` and `notifications`
scopes.

---

## Building

Xcode 13 (built with 13.2.1, iOS SDK 15.2). Deployment target **12.2**: from 12.2 the
Swift runtime is part of iOS; below it Xcode would embed 144 MB of `libswift*.dylib`.

```bash
cd githubold
xcodebuild -project githubold.xcodeproj -target githubold -configuration Release \
  -sdk iphoneos ARCHS=arm64 IPHONEOS_DEPLOYMENT_TARGET=12.2 \
  SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule DEAD_CODE_STRIPPING=YES \
  DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES STRIP_STYLE=all \
  CODE_SIGNING_ALLOWED=NO build
```

Then sign the `.app` ad hoc **with** a keychain access group, or every `SecItemAdd`
fails with `errSecMissingEntitlement` (-34018) and the token silently does not persist:

```xml
<key>application-identifier</key><string>rousseaddict.githubold</string>
<key>keychain-access-groups</key><array><string>rousseaddict.githubold</string></array>
```

```bash
codesign --force --deep --sign - --entitlements app.entitlements Payload/githubold.app
zip -qry githubold_ios12.ipa Payload
```

### Demo mode

Launched with `-GODemo YES`, the app answers every request from canned data
(`Demo.swift`): no network, no token. It exists for simulator screenshots of every screen:

```
-GOScreen repo|issue|pr|issues|pulls|tree|code|commits|commit|merge|actions|refs|search|inbox|profile|settings|starred|login|compose
-GOTheme light|sepia|night    -GOScale 85|100|115|130    -GOScroll <points>
```

---

## How it works

Every request goes through `GitHubAPI.request`, which pins the API version, sends the
token, and turns a cached ETag into `If-None-Match`: a 304 is free on GitHub's
5,000-an-hour rate limit. `URLSession`'s own cache is switched off so that a 304 reaches
the app instead of being turned back into a 200.

READMEs and issue bodies are fetched with GitHub's `html` / `full+json` media types:
GitHub renders the markdown server-side, so there is no markdown parser on the device.
The HTML goes into a `WKWebView` with JavaScript disabled and active tags (`script`,
`iframe`, `object`, `form`…) removed first. The native header of the repo and issue
screens sits inside the web view's own scroll view, above the document, so header and
prose scroll as one.

---

## License

GPL-3.0-or-later. Nothing third-party is bundled in this branch: libcurl, OpenSSL, the
Mozilla CA bundle and the Phosphor icons of the iOS 6 build are gone.
