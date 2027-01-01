# No-cost launch preparation

The app can be developed and tested locally without buying hosting. The existing Alwaysdata beta is separate from this branch. No service is deployed by these changes.

## Release configuration

1. In Xcode, select the app target → Build Settings → Release. Set MEXICO_API_BASE_URL to your chosen HTTPS API origin, MEXICO_PRIVACY_URL and MEXICO_TERMS_URL to your published pages, and MEXICO_SUPPORT_EMAIL to an address you actually monitor. Release builds no longer silently fall back to the beta endpoint. Debug retains its existing default.
2. Prepare a privacy notice and terms using your actual operator identity, contact, hosting, purposes, retention and deletion practices. A static site can be hosted on GitHub Pages where available under your plan. Review the text with a qualified local adviser before publication.
3. Build or archive the app. Check the built bundle with `python3 scripts/check-release.py /path/to/MexicoEnLaPielApp.app`. This checks local configuration, not live service availability or legal compliance.
4. Review the privacy manifest against the actual deployed services and complete App Store Connect privacy answers. The manifest covers app functionality data and app-specific UserDefaults. Review any hosting logs, external services and future analytics separately.

## Test with two accounts

- Browse as a guest, search Puebla and Oaxaca by destination, search a dish by name, and load subsequent result pages. Check map and list against the same filters.
- Submit a new element with a photo and confirm the experience. Approve it using the moderator account. Verify a second account sees it and the author receives the cultural-level bonus once.
- Record a private experience and opt in to sharing another. Check pending and rejected submissions, reporting, blocking, and removal.
- Test password recovery with a configured SMTP sender. Without SMTP, recovery is unavailable. Test account deletion and sign-out on both devices.
- Test location permission denied, offline behavior, large text and VoiceOver. Verify backup restoration and PostgreSQL tests with a disposable database before a public launch.

## Operations

Keep moderation staffed, record review decisions, respond to reports and provide a contact channel. Review cultural consent and attribution with relevant communities. Disclose approximate coverage and label fictional examples. Avoid publishing private or restricted cultural knowledge.

This branch adds a paginated search endpoint for community metadata. The current implementation scans published metadata in batches and is suitable for a small beta. Add indexed search and load testing as the catalog grows. The feed still loads a limited recent set; use Explore search for older contributions. The hosting plan, email delivery, public URLs, legal review, App Store membership and any required paid services remain operator decisions.
