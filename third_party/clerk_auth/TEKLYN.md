This is the MIT-licensed clerk_auth 0.0.18-beta package from pub.dev.
Only lib, LICENSE and pubspec.yaml are included. The local override keeps
clerk_flutter and the app on the same implementation without editing the
machine's pub cache.

In lib/src/clerk_auth/auth.dart the one-second deadline for each startup
stage is extended to 30 seconds. The app controls network timeouts per
request. The SDK fallback previously discarded successful slow responses.
The token polling timer also honors sessionTokenPolling after an explicit
token fetch so demand-driven refresh stays demand-driven.

When upgrading, check these behaviors against the new SDK with the startup
tests before removing the override and updating both dependencies.
