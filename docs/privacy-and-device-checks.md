# Privacy manifest and device-test release gates

The app's own `PrivacyInfo.xcprivacy` declares required-reason API use in the current native source:

- CA92.1 — app-local settings through UserDefaults/AppStorage.
- C617.1 — local file metadata in the app container, for safe file handling.
- 3B52.1 — metadata of documents selected by the user for import.
- 35F9.1 — elapsed shift timing using system uptime. Raw uptime is device-local; backup creation rejects running timers.

The device IPA workflow verifies the manifest exists in the app bundle and parses its declared reasons. This is not a complete App Store privacy audit. Before enabling production configuration, validate actual SDK manifests and signatures, collected-data declarations, consent behavior, privacy policy and App Store Connect privacy answers against the final binary. Do not treat test AdMob identifiers or missing OAuth configuration as production-ready. No Firebase registration is intended.

Reference: https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api

Device checks: cold start and language change; Face ID/Touch ID and passcode fallback; Free network interruption and Premium offline; local archive/backup restore with evidence; PDF preview/export and share; plan marks and zoom; fresh installation and update without losing data. Use the unsigned test IPA with a valid personal test signing method; do not upload it as an App Store distribution build.
