# Clerk development setup

OneSet uses the native ClerkKit SDK (1.5.8) for Apple, Google OAuth, and email-code sign-in. The iOS target includes only a Clerk publishable key; never add secret keys or database URLs to the app.

## Instant local sign-in

In Debug builds, tap **Dev: sign in instantly** on Welcome for a local test account using the bundled catalog and simulated setup. It does not create a Clerk session or test backend sync/subscriptions and is excluded from Release builds.

## Shared instance configuration

In the Clerk Dashboard (development instance):

1. Enable **Native API** under Native applications and register the iOS app with `YOUR_APP_ID_PREFIX` and `YOUR_BUNDLE_ID`.
2. Add the Clerk Frontend API domain as an Associated Domain in Xcode: `webcredentials:YOUR_FRONTEND_API_URL`.
3. Keep password, first/last name, and custom profile fields optional or disabled so all providers complete without extra questionnaires.
4. Configure `YOUR_CLERK_PUBLISHABLE_KEY` in `OneSetApp` and inject `Clerk.shared` into the SwiftUI environment.

## Providers

- **Email code:** Require email as a sign-in identifier and choose **Email verification code** for sign-in and sign-up verification.
- **Native Apple:** Uses `signInWithApple(requestedScopes: [.email])`. Add Apple in Clerk SSO connections and enable Sign in with Apple for the App ID (`com.apple.developer.applesignin` = `Default`). No browser callback URL or custom URL scheme is needed. See [Clerk's native Apple guide](https://clerk.com/docs/ios/guides/configure/auth-strategies/sign-in-with-apple).
- **Google OAuth:** Uses `signInWithOAuth(provider: .google)`. Add Google in Clerk SSO connections and allowlist `YOUR_BUNDLE_ID://callback` under Native applications -> Allowlist for mobile SSO redirect (`Config/Info.plist` registers `$(PRODUCT_BUNDLE_IDENTIFIER)` under `CFBundleURLTypes`). Development uses Clerk's shared Google credentials; production requires `YOUR_GOOGLE_CLIENT_ID` and `YOUR_GOOGLE_CLIENT_SECRET` in Clerk. See [Clerk's Google guide](https://clerk.com/docs/guides/configure/auth-strategies/social-connections/google).

## Verification and Debug routes

Verify each provider on a signed build: sign in, force-quit and relaunch to confirm session restoration, test cancellation/error handling, and sign out back to Welcome.

Debug-only visual inspection routes:

```sh
./scripts/validate-ui.sh --ui-welcome
./scripts/validate-ui.sh --ui-apple-auth-error
./scripts/validate-ui.sh --ui-google-auth-error
```

Keep all provider secrets in Clerk, Apple, and Google dashboards.
