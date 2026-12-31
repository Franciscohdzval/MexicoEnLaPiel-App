# México en la Piel — launch review

## Recommendation

Continue with a small, invited beta. The app already has a working community API, a map, a cultural feed, contributions and moderation. A broad public launch needs better coverage, operational safeguards and a server-driven discovery system. A polished interface alone cannot establish that a dish is actually available at a particular venue.

This review covers the iOS source, backend routes, database schema, existing tests and deployment documentation. It does not establish App Store approval, real-world venue accuracy or production capacity. The changes on `feat/launch-readiness-review` have not been deployed to Alwaysdata or merged into `main`.

## Product model

Use three distinct concepts in the interface and data:

1. **Cultural element** — one canonical dish or drink, such as carnitas, with history, preparation, tags and regional variants. Similar names should suggest the existing element. A materially different recipe can be a named variant.
2. **Place** — a specific tourist attraction or venue with one verified point. A city or state is a search boundary, not a venue.
3. **Experience** — a person tasted or visited an element at a particular place, with a date, optional photo, comment and rating. Many experiences can refer to the same element. A broad region is approximate coverage and must be labeled as such.

For example, one carnitas element can have experiences in Michoacán, Monterrey and Mexico City. Search in Puebla should show Puebla evidence and clearly mark any broader coverage. Do not invent a restaurant, exact pin or availability from a state-level claim. Let contributors add evidence to an existing element.

## Tourist journey

- Start with a destination search, including city, state and region, and a clear location permission option. Show matching suggestions before applying a search. Keep element search separate from destination search.
- Show a list and map with the same filters and order. Display likes, approved community ratings with vote counts, distance when available, and whether a pin is approximate. A single high rating should not outrank a well-supported score without an explanation.
- Open an element to see its history, preparation, photos, locations and community experiences. Let a signed-in user like, save, record a private visit, or explicitly submit a public review.
- Show clear empty, offline and permission-denied states. Offer a way to contribute missing information. Test a new visitor in Puebla with no prior location permission.

## Changes in this branch

- Added an opt-in **Compartir valoración con la comunidad** switch to the experience rating sheet. Saving privately remains the default. Shared ratings and notes enter the existing moderation queue.
- Added a server summary of approved ratings. Each person has one latest approved vote per element in the overall score and one per mapped location in location scores. Pending and rejected experiences do not count. A place has one fixed location.
- Explore can order results by likes or community score. Nearby views use approved location scores when a matching point exists, and distinguish them from private journal ratings. The detail view shows the overall score and vote count.
- Fixed merging of approved map points in the same city so different coordinates are not discarded solely because their city labels match. Nearby search excludes approximate coverage points while retaining actual points attached to broad-coverage elements.
- Tightened blocked-author filtering for direct post access, search suggestions, engagement and map/rating summaries. Pending post engagement is visible only to its author.
- Corrected the Popular screen’s explanation of likes. Added backend tests for approved ratings, multiple locations, duplicate votes and blocked content.

The new rating endpoint and schema index require a backend deployment and WSGI restart. The client tolerates an older server by showing no community score. Do not advertise public scores until the new server is running. Existing personal journal entries are private and are not automatically published.

## Release blockers and next steps

### P0 — before a public launch

- **Discovery coverage.** The app bundles six illustrative entries. The API returns at most 300 recent user posts and the client searches those loaded posts. Older results can disappear from search and progress calculations. Build server-side, paginated search with normalized names, aliases, category and location filters. Return stable cursors and test accents, typos and similarly named places. Paginate images and experiences as well.
- **Canonical identity.** Duplicate matching compares normalized titles and a small bundled catalog. It cannot reliably identify regional variants or synonyms. Introduce canonical elements, aliases, variant relationships and separate venue/experience records. Provide a moderator merge operation that preserves likes, reviews and redirects old IDs. Keep uncertain matches as suggestions.
- **Location evidence.** Current initial pins represent reference areas and are not verified establishments. A location can be submitted without evidence of venue availability. Add venue name, source, verification date and correction/report flow. Separate exact locations from approximate regions. Review map coordinates and rights before publishing editorial content.
- **Moderation operations.** Text filtering catches some terms and photos are re-encoded. Human approval is required for public submissions. Staff a review queue for posts, experiences, avatars and reports, including appeals and removal. Add clear pending/rejected feedback and a way to revise a rejected submission. Check blocked users across every surface.
- **Account recovery and privacy.** Email verification is absent and password recovery requires SMTP configuration. Test delivery and recovery on real devices, rotate secrets, and define retention and deletion for database backups, moderation logs and uploaded images. Publish real support, privacy and terms URLs in Release settings. Test deletion and sign-out on multiple devices.
- **Operations.** Verify production PostgreSQL integration, backups and restoration, monitoring, error alerts and rollback. Rate limits are basic and need concurrency/abuse testing. The local PostgreSQL test suite requires `MEXICO_TEST_POSTGRES_URL`; skipped tests do not establish production database compatibility.
- **App review.** Review Apple’s current user-generated content, privacy, account deletion and payment rules. The app includes reporting, blocking and account deletion, but these flows and support responses need an end-to-end release test. See [Apple’s review guidelines](https://developer.apple.com/app-store/review/guidelines/) and [account deletion guidance](https://developer.apple.com/support/offering-account-deletion-in-your-app/).

### P1 — improve the beta

- Build a destination-first landing experience with editorial collections and a useful empty state for destinations without verified coverage. Offer English and Spanish localization, including search aliases and accessible VoiceOver labels.
- Add review counts and confidence-aware ranking. The current score is a simple average of latest approved votes, so a single five-star vote can lead a ranking. Distinguish global scores from location scores. Test ranking with sparse data and avoid paid influence.
- Make uploads resilient to poor mobile connectivity. Use request IDs for idempotent submissions, retry safely, and show upload progress. A timeout after a successful submission can currently cause duplicate experiences.
- Optimize API reads. The feed currently fetches images in batches after fetching posts, and some server serialization performs per-post queries. Use paginated metadata, thumbnails and caching. The new rating summary scans approved ratings in Python; move aggregation to indexed database queries or a maintained summary before scale.
- Add UI tests for sign-in, search, map/list switching, contribution, approval, like, review, profile and account deletion. Include Dynamic Type, VoiceOver, low connectivity and location denial. Validate on a physical iPhone and with two accounts.

### P2 — growth and sustainable revenue

- Start with a small set of destinations and recruit local contributors and reviewers. Measure search success, time to first useful result, approved contributions, repeat visits and moderation turnaround. Collect only necessary, disclosed analytics and avoid storing precise location by default.
- Test clearly labeled sponsorships for verified venues. The existing sponsor flag and link do not bill customers or measure conversions. Keep organic rankings independent of payments. Agree on deliverables and measure opt-in aggregate link activity before setting prices.
- Consider optional paid travel tools only after the core discovery experience works. Review Apple’s rules for digital purchases and implement purchase restoration and server-side entitlements if applicable. Never sell favorable ratings.
- Alwaysdata’s Free plan is for personal use and disallows profit. Choose a suitable paid plan before commercial use. See [Alwaysdata offers](https://www.alwaysdata.com/en/offers/) and [plan restrictions](https://help.alwaysdata.com/en/docs/admin-billing/billing/public-cloud-prices/).

## Release checklist

1. Run the SQLite and PostgreSQL test suites and an iOS Release build. Record any skipped tests.
2. Deploy the reviewed backend files together, back up the database, restart the WSGI site, and check health and logs. Verify the new endpoint with two test accounts.
3. On two devices, submit and approve a review in Puebla, add a second location for the same dish, and verify search, map, scores, likes and blocking. Verify rejected reviews remain private.
4. Verify account recovery, deletion, moderation and restore from backup. Confirm release URLs and support contact. Use a staged TestFlight cohort before public distribution.
