# Task 2537: Yellow button contrast audit

Date: 2026-10-30

Scope: the mobile app's audited yellow actions with white/gray foregrounds,
including selected filter chips and button loading states. Earlier feed-media
changes in the working tree are separate from this ticket.

## One place to change button colors

[`AppColors`](../../lib/core/constants/colors.dart) owns the three shared
`buttonForeground`, `buttonDisabledForeground`, and `buttonDisabledOpacity`
tokens. [`AppButtonStyles`](../../lib/core/constants/app_button_styles.dart)
applies them and owns interaction overlays. `primary(context)` preserves the
existing `AppColors.getPrimary` palette source (light, dark or system), including
routes that install a local Material theme.
`yellow(color)` supports the amber timeout action without changing its color.

Merge layout styles **into** the shared style. Flutter's `ButtonStyle.merge`
keeps non-null values from the receiving style:

```dart
style: AppButtonStyles.primary(context).merge(ElevatedButton.styleFrom(
  padding: const EdgeInsets.symmetric(vertical: 16),
)),
```

The ElevatedButton and FilledButton app themes use this style for inherited
primary actions. FloatingActionButton uses the shared foreground. Existing
`AppColors.getOnPrimary` callers delegate to the same foreground token.
Text-only, outlined, destructive and dark-background actions retain their local
foreground/background overrides. The app-wide ColorScheme.onPrimary is not
changed, keeping this migration focused on buttons.

| State | Treatment |
| --- | --- |
| Enabled | Existing yellow background; black87 text/icons |
| Hovered | Black overlay at 6% |
| Focused | Black overlay at 10% |
| Pressed | Black overlay at 12% |
| Disabled | Original yellow at 70% opacity; dark foreground; no interaction overlay |
| Loading | Existing progress behavior; dark indicator instead of white on yellow |

Disabled backgrounds follow the user's requested brand-default faded-yellow
treatment. The opacity is centralized in `AppColors.buttonDisabledOpacity`;
`AppButtonStyles.disabledBackground(color)` retains each button's original
yellow/amber hue. It also applies to floating-action progress controls and the
custom picker confirmation. A 70% fill keeps dark text above 4.5:1 even on black.

Enabled label contrast, including foreground alpha compositing: approximately
9.41:1 on light yellow #E6B80B and 11.98:1 on dark yellow #FFD54F. Disabled text
also targets at least 4.5:1. Tests calculate contrast after applying interaction
overlays and compositing translucent fills over light, dark and black surfaces,
rather than checking only the base hex values.

## Circular action edge follow-up

The circular Create Post/Create Community actions in Home, Communities and
Community Details now give their Material layer a CircleBorder with anti-aliased
clipping, and use the same circular border for ink effects. This confines paint
to the round silhouette during hover, focus, press and progress states. Home's
opacity animation wraps the complete Material surface so its ink fades with it.
The bottom-navigation Create Post icon uses `circularPrimary(context)` and a
ClipOval. Existing callbacks, sizes, animation timings and disabled guards are
retained. Upload progress strokes explicitly align inside the circle so their
full 4px width remains visible under clipping. The outer circular shadow of the
bottom-navigation control is retained;
paint inside the clipped Material layers cannot extend into square corners.

Follow-up source review found a centered progress stroke would be clipped. The
explicit inside alignment above corrects it; a fresh independent review returned
zero source findings. The existing shared-button and Create Post animation tests
were launched for this revision, but the Flutter launcher stalled without output
and was stopped. No fresh runtime or on-device visual pass is claimed here.

## Direct changes

The media picker's **Go to system settings** action is supplied by
`wechat_assets_picker`'s limited-access overlay. The app's shared picker delegate
wraps that overlay in a scoped `ButtonTheme` using
`AppButtonStyles.yellowMaterialTheme`. Only legacy button foreground resolution
is changed; the plugin's yellow fill, localized label, semantics, layout and
`PhotoManager.openSetting` callback are retained. Two additional regression
checks render and tap this inherited-label pattern in light and dark themes.
Independent source review returned zero findings. The fresh runtime check
stalled without output and was stopped; no passing result is claimed for the
two new checks.

Paths below are relative to `lib/`.

| Screen/component | Buttons/states changed | Source |
| --- | --- | --- |
| Login | Connect, lockout label, disabled and loading states | features/auth/pages/login_page.dart |
| Registration | Go Back, Continue, Submit email, Create an account, Claim OTP; loading indicators | features/auth/pages/register_page.dart |
| Email OTP | Claim OTP and loading indicator | features/auth/pages/email_otp_verification_page.dart |
| Password recovery | Reset Password and loading indicator | features/auth/pages/reset_password_page.dart |
| Reactivation dialog | Reactivate my account | features/auth/widgets/reactivation_prompt_dialog.dart |
| Home | Floating Create Post plus icon, upload progress and optimization indicator | features/home/pages/home_page.dart |
| Home navigation | Center Create Post plus icon | features/home/widgets/bottom_bar.dart |
| Home error | Retry | features/home/pages/home_page.dart |
| Shared empty states | Refresh, Retry, Load more posts; Home and Search callers | shared/widgets/empty_state_widget.dart |
| Create post | Post / Post to Community and busy states | features/post/pages/create_post_page.dart |
| Edit post | Update / Updating | features/post/pages/edit_post_page.dart |
| Share sheet | Share | features/post/widgets/share_to_feed_sheet.dart |
| User posts empty state | Refresh | features/post/widgets/user_posts_empty_state.dart |
| Creator Studio error | Retry | features/post/pages/creator_studio_dashboard_page.dart |
| Profile error | Retry | features/profile/pages/user_profile_view.dart |
| Profile collection error | Retry | features/profile/widgets/profile_post_collection_view.dart |
| Edit profile | Save; Cancel retains its surface styling | features/profile/pages/update_profile.dart |
| Edit contact info | Save; Cancel retains its surface styling | features/profile/pages/update_contact_info.dart |
| Edit education | Save; Cancel retains its surface styling | features/profile/pages/update_education.dart |
| Edit workplace | Save and loading indicator; Cancel retains its surface styling | features/profile/pages/update_workplace.dart |
| Change password | Reset Password and loading indicator | features/settings/pages/change_password_page.dart |
| Communities | Floating Create Post progress/icon and Create Community icon | features/group/pages/groups_page.dart |
| Communities empty/error states | Go Back, Try Again, Create Community | features/group/pages/groups_page.dart |
| Create community | Create Community / Creating; Add tag | features/group/pages/group_create_page.dart |
| Community details | Floating Create Post progress/icon; Send Invites; Add tag; Save Changes loading indicator | features/group/pages/group_detail_page.dart |
| Pending posts | Approve | features/group/pages/pending_posts_page.dart |
| Connections | Selected Incoming, Outgoing, Connected and Blocked chip labels/checkmarks | features/connection/pages/connection_request_page.dart |
| Notifications | Retry and selected filter labels/checkmarks | features/notification/pages/notifications_page.dart |
| Report sheet | Report / Send report from posts, comments, profiles and communities | shared/widgets/report_bottom_sheet.dart |
| Legal pages | Agree disabled-state white foreground replaced by shared muted state; enabled dark foreground retained | features/legal/pages/eula_page.dart; privacy_policy_page.dart; terms_and_conditions_page.dart |
| Network error | Amber timeout Retry only; other error types keep local colors | shared/widgets/network_error_widget.dart |
| Media picker | Confirm / Confirm (count), custom-tabbed disabled state, single-picker and preview foregrounds/interaction colors through their picker theme | shared/image-picker/services/custom_media_picker_service.dart |
| Media picker limited-access permission screen | Go to system settings; scoped legacy-button theme supplies shared dark text/icons in light/dark/system modes, preserving the plugin label, layout, semantics and PhotoManager.openSetting callback | shared/image-picker/services/custom_media_picker_service.dart |
| Invite links | Create link loading indicator | features/connection/pages/invite_links_manage_page.dart |
| Report feedback | Send loading indicator | features/notification/pages/report_feedback_page.dart |

Custom floating actions use Ink on Material so hover, focus and pressed feedback
can paint over their yellow decoration. Their existing hit targets and handlers
are retained.

## Changes inherited through button themes

These screens need no duplicated foreground styling; the shared theme supplies
the readable foreground and faded-yellow disabled state.

| Screen/component | Buttons | Source under lib/ |
| --- | --- | --- |
| Session expired dialog | OK | features/auth/widgets/session_expired_dialog.dart |
| Invite friends | Generate, Retry, Share | features/invite/pages/invite_friends_page.dart |
| Invite link management | Create link | features/connection/pages/invite_links_manage_page.dart |
| Post details | Try Again for post and comments errors | features/post/pages/post_detail.dart |
| Report feedback | Send | features/notification/pages/report_feedback_page.dart |
| Pending posts error | Try Again | features/group/pages/pending_posts_page.dart |
| Support dialogs | Email support, Copy support email | shared/widgets/contact_support_dialog.dart |
| Help Desk fallback dialog | Copy support email | features/help_desk/pages/help_desk_page.dart |
| Verification crop failure | Use original | features/profile/pages/verification_camera_capture_page.dart |

Previously corrected profile Connect/Message, block confirmation, verification,
community join/accept and report-result actions are not recolored wholesale.
Existing `getOnPrimary` consumers share the new token without changing their
enabled appearance. The picker theme's bodyLarge foreground is shared by its
yellow Confirm actions and selected-count badges; ordinary gallery text keeps
its theme color. Native OS dialogs are outside the mobile app's styling scope.

## Acceptance criteria and verification

| Criterion | Evidence / status |
| --- | --- |
| Identify low-contrast yellow actions | Direct and inherited inventory above |
| Use dark labels/icons on yellow | Shared style, explicit overrides removed, custom icons/indicators migrated |
| At least 4.5:1 normal-text contrast | Added state-resolved, alpha-composited contrast tests for both app palettes |
| Consistent styling | One shared style; layout styles are merged into it so its colors take priority |
| Hover/pressed/focused/disabled distinguishable | Distinct overlays and faded-yellow disabled fill; regression assertions added |
| Light/dark/system support | Theme-resolved style; tests cover all ThemeMode values and OS brightness changes |
| Existing functionality preserved | No login, submission, navigation, selection or request handlers changed; tests exercise enabled/disabled tap behavior |
| Apply across affected screens | Inventory above; device smoke checks remain required |

Automated coverage: `test/core/constants/app_button_styles_test.dart`.
It covers label/icon inheritance, a dark-background action retaining white
content, local-style merge precedence, disabled taps, all three theme modes and
interaction-state contrast.

Validation so far:

- Disabled-appearance follow-up: replaced the neutral disabled fill with each
  action's original yellow at 70% opacity, including floating progress controls
  and custom picker confirmation. Updated tests check hue retention and rendered
  contrast over white, black and the theme surface. Independent source review:
  **zero findings**; `git diff --check`: clean. Fresh Flutter test/analysis
  launchers stalled without a completed result, including a direct tool-snapshot
  retry. The passing counts below predate this appearance follow-up; no fresh
  passing runtime result is claimed for it.
- `flutter test --no-pub test/core/constants/app_button_styles_test.dart`:
  **6 passed** using the installed SDK matching the project's package config.
  The independent reviewer repeated this run: **6 passed**.
- Final analysis of the central palette, styles, app theme and new tests:
  **no issues found**.
- Static analysis of the 38 changed Dart sources/tests: **0 errors**; 36 existing
  warnings/informational diagnostics outside the edited styling expressions
  remain (unused fields/import, existing async-context uses, deprecated APIs,
  dead code and underscore/brace style).
- Source comparison of `onPressed`, `onTap` and `onSelected`: **226 existing
  callback definitions unchanged** (whitespace/trailing commas ignored).
- `git diff --check`: clean.
- Independent adversarial source review: **zero implementation findings**.
- Independent full suite (`flutter test --no-pub --timeout 60s`): **1,485 passed,
  26 failed**, then stalled in the existing Login contact-support test and was
  stopped. The suite is **not green** and the repository's full adversarial
  merge gate has **not cleared**. No remaining failure was attributed to this
  button migration. The failures include:
  - Existing Login/EULA/contact-link finders that cannot locate expected text.
  - Stale test APIs (`badgeStore`, required verification `side` arguments,
    and `loadFullscreenPopularVideoFeedPage`).
  - Earlier feed-media changes versus old fixed-frame expectations and a
    carousel loading timeout, outside this ticket's button diff.
  - Comment/search assertions, verification-menu visibility, avatar dimensions,
    settings deactivation and video-cache tests unrelated to the styling diff.
  Local detailed log: `.dart_tool/2537-adversarial-full-suite.log`.
- Device smoke checks: pending; no on-device visual pass is claimed.

The theme-mode tests also assert that branded yellow remains unchanged under
local Material themes. No additional API calls, polling, persistence changes or
dependencies are introduced.

### Device review checklist

- In Light, Dark and System modes: inspect Login, registration/OTP, posting,
  profile saves, communities, reporting, notifications and invitation actions.
- Toggle OS brightness while System is selected and a yellow action is visible.
- Use pointer hover, keyboard focus, touch press and disabled/busy states.
- Verify form validation, loading, lockout, navigation and taps still behave as
  before; check text scaling and keyboard navigation on the target devices.
- Inspect gallery and preview confirmation actions on devices too; plugin
  rendering is not certified by the app-button widget tests.
