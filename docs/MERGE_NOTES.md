# How this clean folder was made

Built by copying (never moving) from `salesforce-event-portal-lead-to-seat/`. The original repo and the org were not touched.

## Layer order (later layers overwrite earlier ones)
1. `force-app/main/default/`            (original project, oldest)
2. `company-org/venue/force-app/...`    (venue + seat model)
3. `company-org/{apex,lwc,flows,applications,approvalProcesses,staticresources,listViews}` (newest)

"Newest" was decided by comparing file content (all file dates were identical copies).

## Files that existed in more than one version, and the winner
| File | Winner | Why |
|---|---|---|
| EventController.cls, RegistrationHandler.cls | company-org/apex (= venue copy) | differs from the old force-app copy |
| EventControllerTest.cls | company-org/apex (= venue copy) | same |
| Event_Init_Seats flow | venue | sets seats from the venue total |
| Max_Seats__c field | venue | newer definition |
| Event_Registration app | company-org/applications | |
| registrationWizard (html/css/js/meta) | company-org/lwc | final wizard |
| VIP_Outcome flow | company-org/flows (= venue copy) | not in old force-app |

## Decisions to double-check
- `_review/Seat_Engine.flow-meta.xml`: looks like the OLD version of `sit_engine` (same email steps). Kept out of `force-app` so a fresh deploy cannot run two seat flows. Check in the org which one is Active before deleting it.
- `RegistrationHandlerInterestTest.cls-meta.xml` was missing; copied the standard one (API 62).
- `EventControllerTest.cls-meta.xml` says API 68 (came from the venue copy). Everything else is 62. Harmless, left as it was deployed.
- `RegistrationHandlerTest.cls` (old, 9 tests) is kept next to the newer test classes. Full test run has not been re-done since the last changes.
- `company-org/backup/` folders from the old working session are not in the repo, so they are not here.

## Scripts and docs tidy-up
- `scripts/apex/company-org/*` (newer) moved up to `scripts/apex/`. The older `loadDemoData.apex` / `removeDemoData.apex` are in `_review/old-scripts/`.
- Paths in README, scripts and the DEMO/PROFILES/LEADS docs were updated to the new layout.
- Docs still mention `company-org/backup/...`; those backup folders were never in the repo.
