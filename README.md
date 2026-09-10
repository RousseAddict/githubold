<p align="center">
  <img src="assets/githubold_icon_1024.png" width="120" alt="githubold">
</p>

<h1 align="center">githubold</h1>

<p align="center">
  A GitHub client for <b>iOS 6 and 7</b>.<br>
  Written in Swift against the GitHub REST API.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/license-GPL--3.0-blue.svg" alt="GPL-3.0">
  <img src="https://img.shields.io/badge/iOS-6.0%2B-lightgrey.svg" alt="iOS 6.0+">
  <img src="https://img.shields.io/badge/Swift-5-orange.svg" alt="Swift 5">
</p>

---

Sign in with a Personal Access Token, kept in the keychain. No analytics, no crash
reporter, no phone-home — `api.github.com` is the only host the app contacts, plus
`avatars.githubusercontent.com` and whatever a README embeds an image from.

> An independent project, not affiliated with or endorsed by GitHub, Inc.

---

## Features

- **Repos** — yours, starred, and repo search. Rendered README, file tree, and a code
  viewer with syntax highlighting and line numbers.
- **Issues & PRs** — open/closed lists, full thread with comments, comment, close/reopen,
  merge a PR.
- **Actions** — run history, the latest run's outcome on the repo screen, and manual
  `workflow_dispatch`.
- **Notifications** — unread/all inbox, mark one or all read.
- **Also** — star/unstar, branch and tag switcher, commit history, profile, rate-limit
  readout, ETag-conditional response cache, light/sepia/night reading modes and a text-size
  setting.

Read plus light write: nothing here creates or deletes a repo, a branch or an issue.

---

## Install

```
build/githubold_ios6.ipa
```

**Ad-hoc signed**, so it installs on a jailbroken device (Filza, `ipainstaller`, AppSync)
but not on a stock one — re-sign it with your own certificate for that.

On first launch, paste a token with the `repo`, `read:user` and `notifications` scopes.

---

## Known limitations

- **No diff viewer.** A PR's files-changed is not rendered; deliberately left out.
- **No job logs.** An Actions run shows its outcome, not its output — the logs are
  multi-megabyte and there is nowhere on a 4S to put them.
- **Token auth only.** No OAuth device flow, no SSO.
- **iOS 6/7 only.** One build, no iOS 8/9 target.

---

## How it works

**GitHub rejects TLS 1.0 outright**, and TLS 1.0 is all iOS 6's Secure Transport offers —
`api.github.com` answers `NSURLConnection` with a protocol-version alert and nothing else.
So every request goes through a statically linked **libcurl 8.20 + OpenSSL 3.4**, with the
Mozilla CA bundle shipped in the app.

Certificate verification stays **on**, unlike the sibling projects in this family: a token
rides on every request here, so a MITM would walk away with it.

READMEs and issue bodies are fetched with `Accept: application/vnd.github.html` — GitHub
renders the markdown server-side and the HTML goes straight into a `UIWebView`, so there is
no markdown parser on the device. Embedded images are pulled through libcurl and handed to
the web view as `file://`, because a `UIWebView` fetching them itself would go back through
the system TLS stack and hang.

---

## Building

Needs macOS with **Xcode 13.2.1** and both the **Swift 5.6.3** and **Swift 5.1.5**
toolchains installed side by side.

```bash
./build.sh ios6
```

It compiles with 5.6.3 (the 5.1.5 compiler cannot parse modern SDK headers), then swaps the
bundled Swift runtime dylibs for the 5.1.5 ones — the newest that still run on iOS 6, which
works because Swift's ABI is stable. `libswiftMetal` is dropped, `LC_VERSION_MIN_IPHONEOS`
and `MinimumOSVersion` are patched down to 6.0, and everything is ad-hoc signed before being
zipped into an IPA.

---

## License

GPL-3.0. Bundled: **libcurl 8.20.0** (curl/MIT-like), **OpenSSL 3.4.6** (Apache-2.0),
**Mozilla CA bundle** (MPL-2.0, data), **Phosphor Icons** (MIT) — all GPL-3.0 compatible.
Apache-2.0 is compatible with GPL 3 but not GPL 2, which is why this is GPL-3.0-or-later.
