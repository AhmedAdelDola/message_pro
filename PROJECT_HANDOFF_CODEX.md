# Message Pro — Project Handoff, Implemented Fixes, Tests & Worst-Case Audit Plan

> **Generated:** 2026-12-05
> **App Name:** Message Pro (`message_pro`) — Smart Multi-Channel Customer Communication Platform (Chatwoot/Omni backend)
> **Version:** `1.0.21+45` (`pubspec.yaml`)
> **Dart SDK:** `^3.12.2` | **Flutter binary:** `/home/ahmed/flutter/bin/flutter`
> **Architecture:** BLoC/Cubit (`flutter_bloc`), `get_it` DI (`lib/core/di/injection_container.dart`), `dio` + `AuthInterceptor`, `web_socket_channel` (ActionCable `RoomChannel`), `Hive` (`LocalCacheService`), `flutter_secure_storage`, Firebase Messaging (`FCM`/`APNs`), `Shorebird` OTA (`shorebird_release.yml`, `shorebird_patch.yml`).

---

## 1. Project Architecture Overview

- **`lib/main.dart`**: App entry point, initializes Firebase, PerformanceService, LocalCacheService, SoundService, PushNotificationService, `MultiBlocProvider` (`SettingsCubit`, `AuthCubit`, `ConversationCubit`, `NotificationCubit`, `CallsCubit`, `ShorebirdCubit`, `ContactsCubit`), `ConnectivityBanner`, and `AppLifecycleState.resumed` -> `ActionCableClient.ensureConnected()`.
- **`lib/core/`**:
  - `network/api_client.dart` — Dio client (`25s` connect/receive timeout, connectivity error reporting to `NetworkStatusService`).
  - `network/auth_interceptor.dart` — Devise Token Auth headers + serialized token rotation + workspace `account_id` path injection.
  - `network/websocket_client.dart` — `ActionCableClient` singleton (`RoomChannel` subscribe, 25s presence timer, 10s watchdog / 25s ping timeout, `ensureConnected()`).
  - `services/network_status_service.dart` — Connectivity reachability monitor (`online` / `reconnecting` / `offline`) via `InternetAddress.lookup` + `ws.isConnectedStream`.
  - `services/push_notification_service.dart` — FCM + APNs initialization, `apns_diagnostics` `MethodChannel` (`ios/Runner/AppDelegate.swift`), token registration.
  - `services/audio_cache_service.dart` — Downloads/caches voice note files (`connectTimeout: 12s`, `receiveTimeout: 60s`).
  - `services/sound_service.dart` — Incoming/outgoing/preview notification audio playback.
  - `storage/local_cache_service.dart` — Hive boxes (`mp_conversations_cache`, `mp_messages_cache`, `mp_contacts_cache`, `mp_agents_cache`, `mp_metadata_cache`).
  - `utils/background_json_parser.dart` — Isolate (`compute`) parsing for conversations & messages lists (`length >= 5`).
- **`lib/data/`**:
  - `models/conversation.dart`, `models/message.dart`, `models/scheduled_message.dart`, `models/contact.dart`, `models/user.dart`, `models/workflow.dart`.
  - `repositories/conversation_repository.dart` + segregated services:
    - `services/conversation_operations_service.dart` (`getConversations`, `searchConversations`, `getConversation`, etc.)
    - `services/message_operations_service.dart` (`getMessages`, `sendMessage`, `sendTemplateMessage`, etc.)
    - `services/metadata_operations_service.dart`, `services/collaborator_operations_service.dart`.
- **`lib/logic/`**:
  - `auth/auth_cubit.dart`, `conversation/conversation_cubit.dart`, `chat/chat_cubit.dart`, `contacts/contacts_cubit.dart`, `notification/notification_cubit.dart`, `calls/calls_cubit.dart`, `settings/settings_cubit.dart`.
  - Realtime handlers: `logic/conversation/handlers/conversation_realtime_handler.dart`, `logic/chat/handlers/chat_realtime_handler.dart`.
- **`lib/ui/`**:
  - `screens/inbox/` (`inbox_screen.dart`, `inbox_conversations_list_view.dart`, `conversation_tile.dart`).
  - `screens/chat/` (`chat_screen.dart`, `chat_message_list.dart`, `chat_composer.dart`, `bubble/`).
  - `widgets/media_viewers/` (`audio_player_bubble.dart`, `video_thumbnail_preview.dart`, `image_viewer_screen.dart`).
  - `widgets/connectivity_banner.dart`.

---

## 2. Features & Fixes Already Implemented (Chronological Summary)

1. **Performance & UI Responsiveness**:
   - `ConversationCubit` Leading+Trailing batching (`80ms` window) for realtime updates instead of rebuilding/sorting per event.
   - Removed unkeyed `.animate().fadeIn().slideY()` on `ConversationTile` inside `InboxConversationsListView` and replaced `context.watch<ConversationCubit>()` in `InboxScreen` with `BlocSelector` for `LinearHeaderLoader`.
   - `BubbleAttachmentsView`: added `memCacheWidth` (`800` single, `500` grid) and static placeholders.
   - `AudioPlayerBubble`: lazy `AudioPlayer` initialization on tap (avoids spawning native players per bubble on load).
   - `VideoThumbnailPreview`: added `.timeout(const Duration(seconds: 10))` on `controller.initialize()` to guard against Android ExoPlayer ANRs.
2. **Messaging & Media**:
   - Raised attachment limit from 5 to **10** in `ChatComposer` and `MessageOperationsService.sendMessage`.
   - `BubbleAttachmentsView._buildImageGrid`: standardized 4+ images into a **2x2 grid** with a `+N` overlay on the 4th tile (opening full gallery on tap).
   - `ChatMessageList`: automatic WhatsApp-style album grouping for consecutive image-only messages from the same sender (within 2 minutes, up to 10 images).
   - `AudioCacheService`: increased `receiveTimeout` from `15s` to `60s` so 15-minute voice notes don't time out during download.
   - `AuthInterceptor`: serialized `_writeChain` token persistence with `try/catch` to avoid poisoning the write chain.
3. **Facebook / Meta Ad Referrals (`meta_ad_referral`)**:
   - Updated `MessageReferral.fromJson` & `Message.fromJson` in `lib/data/models/message.dart` to parse `meta_ad_referral`, `meta_ad_data`, `ads_context_data`, `ad_title`/`ad_name`, `source_id`, and include `sourceId` in `hasContent`.
   - Updated `MessageBubble` and `ChatMessageList` so `message_type: 2` (activity) messages carrying a valid `referral` still render `BubbleAdReferralCard` instead of an empty `ActivityBubbleView`.
   - Updated `BubbleAdReferralCard` (`bubble_ad_referral_card.dart`) to render `.jpg`/`.png`/`.webp` `video_url` thumbnails, show `Ad ID: ...`, and fix a 30px `Row` overflow with `Expanded` + `TextOverflow.ellipsis`.
4. **Realtime Status Sync & Reconnect Preservation**:
   - `ConversationRealtimeHandler` & `ConversationCubit._handleConversationUpdated`: unwraps nested `payload['conversation']`, inserts missing conversations matching the current status filter (fetching full details via `_fetchAndInsertMissingConversation` when contact/lastMessage is missing), and updates status immediately.
   - `ChatRealtimeHandler` + `ChatCubit` + `ChatScreen`: listens to `conversation.status_changed` / `conversation.updated` inside active chats so `ChatScreen._status` updates live.
   - `ConversationCubit._handleReconnected` -> `_syncOnReconnect()`: merges fresh page-1 updates into `state.conversations` silently without wiping paginated pages `2..N` or resetting scroll.
   - `ActionCableClient`: added `10s` timeout on `await channel.ready` and `_connectingStartedAt` 12s stuck-handshake recovery.
5. **Inbox Search, Sorting (`Oldest`), `Unreplied`, and Scroll**:
   - **Search**: `ConversationOperationsService.searchConversations` now queries `GET conversations?contact_query=...` (matching the website) in parallel with `GET conversations/search?q=...` and deduplicates results. `InboxScreen` normalizes phone queries (strips spaces/dashes/parens, `00` -> `+`) and Arabic text (`أإآٱ -> ا`, `ى -> ي`, `ة -> ه`, invisible BiDi marks) with automatic normalized retry.
   - **Server-side Sorting (`oldest`)**: added `sortBy` (`last_activity_at_asc` / `last_activity_at_desc`) across `IConversationOperations`, `ConversationOperationsService`, `ConversationRepository`, `ConversationState`, `ConversationCubit.setSortBy`, and `InboxScreen`.
   - **Unreplied (`unreplied_only`)**: added `unrepliedOnly` server-side parameter in `getConversations` + `ConversationCubit.setUnrepliedOnly`, parsed `last_public_message` & `waiting_since` in `Conversation.fromJson`, implemented `Conversation.isUnreplied()` (handles Private Notes, Template `message_type: 3`, and excludes `resolved` unless in `resolved` tab), kept `hasMore` active while `list.isNotEmpty` under `unrepliedOnly`, and added bounded auto-pagination (up to 6 pages) when `< 10` items appear.
   - **Scroll**: `InboxScreen` preserves scroll offset when returning from a chat, and resets to top (`_scrollToTop()` + `_pendingScrollToTop`) when switching tabs, sort, status, or toggling `بدون رد`.
6. **CI/CD & iOS/Android Builds**:
   - `.github/workflows/shorebird_release.yml`:
     - **iOS**: forces `destination: export` even if `EXPORT_OPTIONS_PLIST` secret had `upload`, runs `codesign -d --entitlements :-` on exported `.app`, and if `aps-environment` is missing, extracts entitlements from `MessagePro.mobileprovision` (`aps-environment: production`) and re-signs `Frameworks` + `Runner.app` before `xcrun altool --upload-app`.
     - **Android**: added `https://maven-central.storage-download.googleapis.com/maven2` mirror in `android/settings.gradle.kts` and `android/build.gradle.kts` + `actions/cache@v4` for `~/.gradle/caches` and `~/.gradle/wrapper` in `shorebird_release.yml` to prevent Maven Central `429 Too Many Requests`.
   - `ios/Runner/AppDelegate.swift` + `PushNotificationService`: added `com.message.pro.com/apns_diagnostics` `MethodChannel` to surface `apnsNativeError` in diagnostics and retry `registerForRemoteNotifications()`.

---

## 3. Existing Tests & Benchmarks (Where Codex Should Continue)

All 6 targeted test suites below were run and **passed (29/29)** on 2026-12-05:

| Test File | What It Tests / Last Observed Result |
|---|---|
| `test/expected_cases_stress_test.dart` | `meta_ad_referral` card rendering + `Ad ID`, 6 consecutive images -> `2x2` grid with `+2`, `isUnreplied` with Private Notes & Templates (**3/3 passed**) |
| `test/unreplied_and_sort_filter_test.dart` | `Conversation.isUnreplied` (incoming, outgoing, template, private note, resolved, `waiting_since`) & `ConversationState.apiSortBy` (**7/7 passed**) |
| `test/voice_15min_simulation_test.dart` | 15-min (`900s` / `900000ms`) incoming & outgoing voice notes parse (`9 ms`) & bubble render (`664 ms`, `15:00`, zero overflow) (**1/1 passed**) |
| `test/realtime_1000_messages_benchmark_test.dart` | Heavy burst simulation: **5,000 existing + 5,000 new customers** (`13,250` events, `10,000` final conversations): Parse `605 ms`, OLD Unbatched `18820 ms` vs NEW Batched `208 ms` (**1/1 passed**) |
| `test/scheduled_message_test.dart` | Scheduled message model/service tests (**passed**) |
| `test/sender_badge_test.dart` | Sender badge rendering (**passed**) |

### Recommended Next Tests for Codex to Add
1. Unit tests for `ConversationCubit` concurrency/generation races (`loadConversations`, `loadMoreConversations`, `setSortBy`, `setUnrepliedOnly`, `_syncOnReconnect`).
2. Unit tests for `AuthInterceptor` queued token rotation under 20 concurrent requests & `AuthCubit` `_authEpoch` guard on `logout()` / `switchAccount()`.
3. Unit/widget tests for `VideoThumbnailPreview` slot release & `AudioPlayerBubble` concurrent tap/stream behavior.
4. Unit tests for `NetworkStatusService` polling overlap guard & `ActionCableClient` `confirm_subscription` state gating.

---

## 4. Multi-Agent Worst-Case Audit Report & Prioritized Fix Plan

Four parallel audit agents inspected the entire codebase for worst-case failure modes (ANR, OOM, race conditions, storms, leaks). Below are the verified findings, exact file locations, proposed fixes, and expected impact, ordered by priority.

### Priority P0 — High Severity (ANR, Data Corruption, Session/Auth Races, Resource Starvation)

| # | Area & File | Worst-Case Bug | Proposed Fix | Expected Impact |
|---|---|---|---|---|
| 1 | **Video Thumbnail Slot Starvation & Codec OOM**<br>`lib/ui/widgets/media_viewers/video_thumbnail_preview.dart:26-28, 66-128` | `_releaseSlot()` is **never called** when `_initFirstFrame()` succeeds; first 2 unthumbnailed videos hold `_activeControllers = 2` permanently until disposed, starving 3rd+ videos on infinite spinner and keeping live `VideoPlayerController`s in RAM. | Release slot immediately after first frame is captured (or extract a cached thumbnail image and dispose controller immediately); cancel queued callbacks on dispose. | Eliminates infinite video spinners and Android MediaCodec OOM/ANR. |
| 2 | **Hive Non-Lazy Startup & Unbounded Cache**<br>`lib/core/storage/local_cache_service.dart:35-40, 81-93, 202-207` | `Hive.openBox` loads all of `mp_messages_cache` into RAM on startup with no LRU eviction; `clearAll()` skips `_metadataBox`, `_contactsBox`, `_agentsBox`. | Use `Hive.openLazyBox` for `_messagesBox`, enforce LRU cap (e.g. 50–100 conversations), and clear all 5 boxes in `clearAll()`. | Prevents cold-start ANR/OOM as history grows and prevents cross-account cache leaks. |
| 3 | **Inbox Triple Sort + 40k RegExp in `build()`**<br>`lib/ui/screens/inbox/inbox_screen.dart:536-625`<br>`lib/logic/conversation/services/conversation_filter_helper.dart:8-33` | Every rebuild copies & sorts `conversations` up to 3x (`filteredConversations`, `InboxScreen.build`, search sort) and runs RegExp normalization 4x per item synchronously in `build()`. | Memoize filtered/sorted list in `ConversationCubit`; pre-compute normalized name/phone fields on `Contact`/`Conversation`; remove duplicate sort in `InboxScreen.build`. | Eliminates frame drops / ANR at 10,000+ conversations. |
| 4 | **`ConversationCubit` O(N) Equatable Diff & O(B×N) Batching**<br>`lib/logic/conversation/conversation_state.dart:119-144`<br>`lib/logic/conversation/conversation_cubit.dart:95-136, 175, 184-195` | `ConversationState.props` deep-diffs all `conversations` on every emit; `_applyConversationBatch(..., moveToTop: false)` runs `state.conversations.any(...)` inside batch loop (**O(B×N)**); `_flushPendingUpdates` forces `moveToTop: true`. | Use `existingMap.containsKey(entry.key)` (O(1)), preserve per-item `moveToTop`, early-return in `_handleConversationRead`, and use version counter/identity for `conversations` in `props`. | Cuts batch/emit overhead from O(B×N) to O(B) / O(1). |
| 5 | **Inbox Request Generation & Account-Switch Race**<br>`lib/logic/conversation/conversation_cubit.dart:272-301, 366-538`<br>`lib/data/repositories/services/conversation_operations_service.dart:59-110` | Rapid filter/tab/sort/unreplied switching or `switchAccount()` mid-request has no `_loadGeneration` or `CancelToken`; `activeAccId` is read *after* `await _api.get`, allowing empty/stale lists to overwrite newer state. | Add incrementing `_loadGeneration` + Dio `CancelToken` in `ConversationCubit`, capture `expectedAccountId` before request, and discard mismatched responses. | Eliminates cross-filter and cross-workspace data corruption. |
| 6 | **Chat 5,000+ Messages O(N) Rebuild & Per-Message Regex**<br>`lib/ui/screens/chat/widgets/chat_message_list.dart:103-133, 186-278`<br>`lib/ui/screens/chat/chat_screen.dart:331-365` | `ChatMessageList.build()` runs multiple O(N) passes on every typing/sending emit; `_getAiAgentName` compiles 2 `RegExp`s per message in a loop (10k regexes on 5k messages). | Memoize grouped `ChatListItem`s and `messageById` in `ChatCubit`; hoist `RegExp`s to `static final`. | Keeps 5k+ message chats smooth during typing/sending. |
| 7 | **10x Image / 15-Min Voice Upload Timeout & Slow Playback Start**<br>`lib/data/repositories/services/message_operations_service.dart:113-149`<br>`lib/ui/widgets/media_viewers/audio_player_bubble.dart:75-90, 151-195` | Multipart `FormData` upload uses default `25s` timeout; `_resolveSource()` awaits full 60s download before starting playback; `_togglePlayPause()` lacks `_isLoading` re-entrancy guard. | Override `Options(sendTimeout: Duration(minutes: 3), receiveTimeout: Duration(minutes: 2))` for attachments; add `maxWidth/maxHeight: 1920` to pickers; stream uncached remote audio via `UrlSource` immediately and guard `_togglePlayPause` when `_isLoading`. | Fixes upload timeouts and makes 15-min voice playback start instantly. |
| 8 | **Chat Rapid Send / Echo / Retry Races**<br>`lib/logic/chat/chat_cubit.dart:309-329, 606-707, 748-838` | Text-only fallback match overwrites wrong identical optimistic message; single `bool isSending` clears prematurely; `sendTemplate` uses `-ms` tempId; `retryMessage` allows double-tap and drops `processedParams`. | Match strictly by `echo_id`/`tempId`; track in-flight sends with `Set<int>`; use `_nextTempId()` in `sendTemplate`; add per-message retry lock preserving `processedParams`. | Eliminates duplicate or mis-matched messages under rapid sends. |
| 9 | **401 Storm & Non-Queued Token Rotation Race**<br>`lib/core/network/auth_interceptor.dart:5, 13-26, 60-94` | `onError` does nothing on `401`; non-queued `Interceptor` lets 20 concurrent requests read stale tokens and rotate out of order. | Convert to `QueuedInterceptor` (or mutex), compare `expiry` before rotating, only advance `_latestAppliedSequence` on write success, and emit single-flight session expiration on confirmed 401. | Prevents 401 lockouts and zombie-authenticated states. |
| 10 | **Auth `restoreSession` & `switchAccount` Races**<br>`lib/logic/auth/auth_cubit.dart:57-61, 142-183` | Unawaited `getProfile()` can resurrect logged-out session; `switchAccount()` lacks lock and skips WS reconnect if `getProfile` fails. | Add `_authEpoch` counter checked before emitting; serialize `switchAccount()` and always sync WS to active `accountId`. | Eliminates post-logout resurrection and cross-workspace WS leaks. |
| 11 | **WebSocket Premature `online` & `NetworkStatusService` Polling Storm**<br>`lib/core/network/websocket_client.dart:133-136, 245-253`<br>`lib/core/services/network_status_service.dart:48-59, 76-92` | `_isConnected = true` emits before `confirm_subscription`; `Timer.periodic(5s)` and `reportConnectionError()` overlap async DNS/WS probes. | Emit connected only on `confirm_subscription`; add `_isChecking` re-entrancy guard in `NetworkStatusService`. | Eliminates false-online flashes and concurrent reconnect storms. |
| 12 | **Push Registration Race & Silent Failure**<br>`lib/core/services/push_notification_service.dart:449-548` | Concurrent `registerDeviceToken()` calls race; offline failure leaves session unregistered forever; `_lastRegisteredToken` skips re-register on `switchAccount()`. | Deduplicate in-flight registration via shared `Future?`, retry on network recovery, key cache by `(token, accountId)`. | Ensures reliable push delivery after offline cold starts & workspace switches. |
| 13 | **Startup Pre-`runApp` Block & Unauthenticated Eager API Calls**<br>`lib/main.dart:33-61, 102, 105`<br>`lib/logic/notification/notification_cubit.dart:10-13`<br>`lib/logic/contacts/contacts_cubit.dart:13-32` | `main()` awaits Hive (5 boxes), SoundService, and Push permissions before `runApp()`; `NotificationCubit` & `ContactsCubit` fire HTTP requests before `SplashScreen` restores auth, and 150 cached contacts parse on main thread. | Defer non-critical init & permission prompts after first frame; remove pre-auth `loadNotifications()`/`fetchContacts()` from `main.dart`; parse cached contacts in `compute`. | Faster cold startup and zero pre-auth 401s. |
| 14 | **`SoundService` Native `AudioPlayer` Leak**<br>`lib/core/services/sound_service.dart:122-136, 161-173` | `playPreview` & `playOutgoingSound` allocate a new `AudioPlayer()` per call with uncancelled `onPlayerComplete` listener; leaks permanently if interrupted/failed. | Reuse single `_previewPlayer` and `_outgoingPlayer` instances and add `dispose()`. | Prevents native audio handle exhaustion during message bursts. |

### Priority P1 — Medium Severity (UX Bugs, Memory Growth, Lifecycle Hygiene)

15. **Incomplete filter reset & unreplied `hasMore` edge cases** (`conversation_cubit.dart:515-529, 560-736`, `inbox_screen.dart:167-218`): clear `conversations` & reset `hasMore: true` on all filter changes; reset `_autoPaginateAttempts`, `sortBy`, `unrepliedOnly` on `onWorkspaceSwitched`.
16. **Synchronous JSON parsing in `searchConversations`** (`conversation_operations_service.dart:189-195`): route through `BackgroundJsonParser.parseConversations` and add `CancelToken`/generation counter in `InboxScreen` search.
17. **Unbounded pagination memory** (`conversation_cubit.dart:524-525`, `message_operations_service.dart:15`): cap active `conversations` and LRU-bound `_cachedMessages` (e.g. max 10–15 chats).
18. **`AudioPlayerBubble` high-frequency `setState`** (`audio_player_bubble.dart:113-123`): isolate position/duration into `ValueNotifier` + `ValueListenableBuilder`.
19. **Voice double-tap & composer keystroke rebuilds** (`chat_composer.dart:144-183, 625-674`): add `_isStoppingRecording` lock and only `setState` when suggestion trigger/query changes.
20. **WebSocket zombie timeout (35s) & thundering herd** (`websocket_client.dart:21-22, 307-365`): align `isStale` with `_pingTimeout`, add backoff jitter, gate reconnects when offline, and debounce `didChangeAppLifecycleState(resumed)` in `main.dart`.
21. **`ContactsCubit` workspace reset & search/pagination race** (`main_layout.dart:90-107`, `contacts_cubit.dart:72-123`): reset `ContactsCubit` on workspace switch/logout and add `_requestToken` + ID deduplication.
22. **`NotificationCubit` missing `isClosed` guard** (`notification_cubit.dart:19-81`) and **`PushNotificationService` duplicate listeners/route pushes** (`push_notification_service.dart:170-194, 412-446`).
23. **`ApiClient._initBaseUrl()` unawaited race & 429 backoff** (`api_client.dart:50-84`): await `init()` before API calls and coalesce `reportConnectionError()`.
24. **Blocking `logout()`** (`auth_cubit.dart:293-301`, `push_notification_service.dart:551-563`): emit `Unauthenticated` immediately instead of blocking 25–50s on offline unregister.

### Priority P2 — Low Severity (Cleanups)

25. Remove duplicate inline typing `Container` in `chat_screen.dart:972-990` (rendered alongside `ChatTypingBanner`).
26. Update hardcoded `"5"` attachment warning strings in `chat_composer.dart:313-329` to use `maxAttachmentsLimit` (`10`).
27. Add `memCacheWidth: 600` to `VideoThumbnailPreview`'s `CachedNetworkImage` (`video_thumbnail_preview.dart:156-161`).
28. Move `PerformanceService.stopTrace('app_startup')` out of `MessageProApp.build()` (`main.dart:93-96`).
29. Throttle `repo.markAsRead(conversationId)` in `chat_cubit.dart:351` and check `if (isClosed)` before `SoundService().playOutgoingSound()` (`chat_cubit.dart:676`).
