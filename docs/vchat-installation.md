# VChat installation fallback

The feed message button first opens `veryfyd-messenger://open-chat`.
Android falls back to the Play Store listing for `com.veryfyd.veryfyd_chat`.

On iOS, a failed VChat launch opens the public TestFlight invitation
`https://testflight.apple.com/join/wb6P4Ffm` by default. Users finish
installation through TestFlight. No build flag is needed.

To override the invitation for another beta build:

```sh
flutter build ipa --dart-define=VCHAT_TESTFLIGHT_URL=https://testflight.apple.com/join/YOUR_INVITATION_CODE
```

Replace the example code with VChat's invitation code. The link opens only
when VChat cannot launch.

After VChat's App Store release, set `--dart-define=VCHAT_TESTFLIGHT_URL=`
to disable the beta invitation and supply its numeric `VCHAT_APP_STORE_ID`
with `--dart-define` instead.
