# Screenshots

`screens_test.dart` renders the real BidRadar pages to PNG files in `docs/screenshots/`, for the final report and the slides.

These are not captured on a device. Flutter's golden-file rendering draws the real widgets, theme and router with sample data, on a Pixel 7 sized screen (1080 x 2400 px at 2.625, 40 dp status bar, 24 dp gesture bar). The bundled Plus Jakarta Sans font and the SDK's Material Icons font are loaded first, and shadows are on, so the pages look as they do on a phone. The status bar area is left empty.

## Re-render

```bash
flutter test tool/screenshots/screens_test.dart --update-goldens
```

Always pass `--update-goldens`. Without it the run compares against the old PNGs and fails, because the pages show the current time ("Good evening", "Updated 12 min ago", "Closes in 9 days").

The file is under `tool/`, so CI's `flutter test` does not run it.

## The sample data

- Company: the first sample in `assets/seed/sample_companies.json` (Lanka Code Works), with 2 made-up accounts, `owner@lankacode.example` and `bid.manager@lankacode.example`.
- Open tenders: real World Bank and TED notices from `eval/notices.json`. Their deadlines are moved forward so they are still open on the day of the render; the notice text keeps the original dates.
- Scanned tender: the synthetic notice in `assets/samples/sample_notice.png`.
- AI verdicts: sample answers written for these renders, not Gemini output. Each one goes through the real `BidAgent`, so the real `QuoteVerifier` checks every quote against the notice and the real guards set the final verdict. The verdict still shows the app's model name.
- Won and lost bids: sample history, named after the past contracts in the seed profile.
