# Contributing to ReplyX

## Development Guidelines
1. Keep runtime dependencies minimal: `app/pubspec.yaml` intentionally relies only on Flutter/Cupertino so background execution stays self-contained in native Kotlin.
2. Never commit secrets, keystores (`*.jks`, `*.keystore`, `key.properties`), or local custom font binaries.
3. Preserve database migration safety (`Db.onUpgrade`) and never drop user rules, templates, or history during schema upgrades.
4. Run all checks before opening a PR:
   ```bash
   cd app
   dart format --output=none --set-exit-if-changed lib test
   flutter analyze
   flutter test
   cd android
   ./gradlew testDebugUnitTest
   ```
5. Preserve upstream attribution in `LICENSE` and documentation.
