# Apple committee release 1.7.0 (39)

Production-only source prepared on the existing trusted Mac. Apple readback confirmed prior 1.6.12 (38) VALID with approved beta review and public 1.6.11 READY_FOR_SALE. Version 1.7.0/build 39 selected after that check. Existing LCPIBC Testing external committee group and Bowls_Distribution internal all-builds group verified; no tester membership changes.

106 release files hash verified on the Mac. Production main.dart, secrets and signing settings retained. Results and accounts/subscriptions excluded. Complete Mac Flutter suite: 1,044 passed, five opt-in skips. Initial stale mocks in three booking/reminder test files were updated to the already-existing staging fixtures; no business assertions were removed. Existing Diary-date and reminder-preference tests cover those behaviours. Fifteen release-tool tests verify that committee-only mode requires an explicit group, rejects public submission and never calls the public App Store action.

Unsigned iOS archive compiled successfully. Verified bundle com.totalleisure.bowlssaas, version 1.7.0, build 39. Mac Flutter 3.44.9/Dart 3.12.2 resolved SDK-pinned transitive/test libraries differently from the Windows SDK; reviewed lock differences retained locally. CocoaPods added the approved video dependencies to the Mac-local Podfile.lock. Other protected settings unchanged. Existing launch-image placeholder warning remains.

Signing and upload completed successfully from the user's local Mac Terminal. No keychain permissions or private-key partition settings were broadened. Signed App Store IPA: 84,305,946 bytes; SHA256 e0a199157c68a45b140e8c79f3bf1f077aab9220d85bfcbba07b28c87675d341. Distribution profile and bundle/version/build verified; debugging disabled.

Apple processing finished on 29 December 2026 at 12:44:58 UTC. Release command completed at 12:45:12 UTC with receipt state testflight_committee_submitted. Independent Apple API readback confirms build 1.7.0 (39) VALID, assigned to LCPIBC Testing, testing notes verified, and beta review WAITING_FOR_REVIEW. Committee installation remains subject to Apple's external beta review approval. Public version 1.6.11 remains READY_FOR_SALE.

Public App Store submission/release is on hold. No Android or Microsoft build/release and no app minimum-build changes. No new database, storage or mailbox changes in this Apple-build task. Production videos were uploaded and verified in the preceding promotion.
