// Phase 17.3 — Aggregating E2E entrypoint (L87 + L88).
//
// CI does not run this file directly: one process carrying every flow
// crashed the emulator at teardown (see `all_tests_part1.dart`) and cannot
// finish inside one bound. Since 2026-11-06 it is the SINGLE SOURCE OF FLOWS
// for CI: the full suite runs as 8 shards generated from its imports
// (`gen_integration_entry.dart --shard K/8`, docs/ci/emulator-integration.md
// #integration-shards). `all_tests_part1/2.dart` only feed the selective D3
// decision now; still update all THREE files together when adding/removing a
// flow (the meta test enforces it).
//
// WHY THIS FILE EXISTS
// --------------------
// CI used to run the 5 E2E flow files as 5 separate `flutter test` processes
// (a per-file `for` loop). That was a correctness fix for an earlier bug:
// directory-mode batching (`flutter test integration_test/`) launches the app
// once and CANNOT relaunch it between files, so only the FIRST flow ran and the
// rest died with "Unable to start the app on the device".
//
// The per-file loop fixed correctness but cold-boots the whole emulator app
// path 5× (one `flutter test` process per flow) — several minutes of CI
// wall-clock spent re-launching the same app.
//
// This file recovers that cost. It is a SINGLE aggregating entrypoint: one
// `flutter test integration_test/all_tests.dart` run = one isolate = one app
// process. Each flow's `testWidgets` still pumps a FRESH app via
// `AppHarness.boot()` and tears global state down via `AppHarness.tearDownHarness`
// between tests — so the re-launch happens per-`testWidgets` (the supported
// mechanism), NOT per-file (the broken mechanism). All 5 flows run in sequence
// in the same isolate.
//
// L88 — COMPLETE FAILURE REPORTING
// --------------------------------
// Because this is one `flutter test` invocation with no `|| exit 1` fail-fast
// wrapper, the run continues past a failing `testWidgets` and reports EVERY
// failure across all 5 flows at the end. `flutter test`'s own non-zero exit on
// any failure is the CI gate.
//
// RE-LAUNCH SAFETY (verified before writing this file)
// ----------------------------------------------------
//   • Each flow exposes a callable top-level `void main()` that only registers
//     `setUp`/`tearDown`/`testWidgets` — no eager side effects.
//   • `IntegrationTestWidgetsFlutterBinding.ensureInitialized()` is idempotent;
//     each flow main() also calls it, which is harmless after the first call.
//   • The only cross-flow global is `AppStartTime._start`; every flow registers
//     `tearDown(AppHarness.tearDownHarness)`, which resets it. `FakeBackend` is
//     instance-scoped per test (its own `Dio`), and each `testWidgets` builds a
//     fresh `ProviderScope`, so providers/secure-storage do not leak between
//     flows.
//
// CONVENTION
// ----------
// Imports exactly the 5 flow mains (aliased) and nothing from `support/` as a
// test. `support/` holds shared helpers (AppHarness, FakeBackend), not runnable
// tests, so it is never invoked here.

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'app_boot_without_firebase_flow_test.dart' as app_boot_without_firebase;
import 'auth_login_flow_test.dart' as auth_login;
import 'salon_owner_landing_flow_test.dart' as salon_owner_landing;
import 'salon_shell_landing_flow_test.dart' as salon_shell_landing;
import 'owner_relaunch_last_salon_flow_test.dart' as owner_relaunch_last_salon;
import 'owner_multi_salon_feed_flow_test.dart' as owner_multi_salon_feed;
import 'pending_actions_count_wiring_test.dart' as pending_actions_count;
import 'salon_staff_client_review_flow_test.dart' as salon_staff_client_review;
import 'owner_own_profile_flow_test.dart' as owner_own_profile;
import 'owner_master_mode_flow_test.dart' as owner_master_mode;
import 'owner_master_client_visibility_flow_test.dart'
    as owner_master_client_visibility;
import 'admin_own_profile_flow_test.dart' as admin_own_profile;
import 'owner_settings_hub_flow_test.dart' as owner_settings_hub;
import 'booking_links_flow_test.dart' as booking_links;
import 'invite_accept_admin_landing_flow_test.dart'
    as invite_accept_admin_landing;
import 'salon_shell_tab_sync_flow_test.dart' as salon_shell_tab_sync;
import 'client_home_hub_flow_test.dart' as client_home_hub;
import 'client_favorites_flow_test.dart' as client_favorites;
import 'client_my_bookings_cancel_flow_test.dart' as client_my_bookings_cancel;
import 'client_my_bookings_pagination_sort_flow_test.dart'
    as client_my_bookings_pagination_sort;
import 'client_my_bookings_partition_flow_test.dart'
    as client_my_bookings_partition;
import 'client_visit_render_flow_test.dart' as client_visit_render;
import 'booking_price_band_flow_test.dart' as booking_price_band;
import 'booking_unknown_status_readonly_flow_test.dart'
    as booking_unknown_status_readonly;
import 'client_elapsed_booking_readonly_flow_test.dart'
    as client_elapsed_booking_readonly;
import 'client_booking_rating_visibility_flow_test.dart'
    as client_booking_rating_visibility;
import 'client_leave_review_flow_test.dart' as client_leave_review;
import 'booking_review_app_link_flow_test.dart' as booking_review_app_link;
import 'client_rebook_from_past_flow_test.dart' as client_rebook_from_past;
import 'client_review_refreshes_master_surfaces_flow_test.dart'
    as client_review_refreshes_master_surfaces;
import 'client_review_refreshes_salon_surfaces_flow_test.dart'
    as client_review_refreshes_salon_surfaces;
import 'client_reschedule_flow_test.dart' as client_reschedule;
import 'client_logout_flow_test.dart' as client_logout;
import 'client_session_switch_my_bookings_flow_test.dart'
    as client_session_switch_my_bookings;
import 'client_delete_account_flow_test.dart' as client_delete_account;
import 'staff_delete_account_flow_test.dart' as staff_delete_account;
import 'crash_reports_toggle_flow_test.dart' as crash_reports_toggle;
import 'client_profile_location_save_overrides_search_touch_flow_test.dart'
    as client_profile_location_save_overrides_search_touch;
import 'client_profile_settings_flow_test.dart' as client_profile_settings;
import 'client_search_flow_test.dart' as client_search;
import 'clients_tab_flow_test.dart' as clients_tab;
import 'clients_card_flow_test.dart' as clients_card;
import 'guest_client_rating_readout_flow_test.dart'
    as guest_client_rating_readout;
import 'client_rating_comments_flow_test.dart' as client_rating_comments;
import 'clients_remove_from_list_flow_test.dart' as clients_remove_from_list;
import 'clients_remove_scope_rebook_flow_test.dart'
    as clients_remove_scope_rebook;
import 'client_search_query_with_filters_flow_test.dart'
    as client_search_query_with_filters;
import 'client_search_query_shrink_flow_test.dart'
    as client_search_query_shrink;
import 'search_suggestions_flow_test.dart' as search_suggestions;
import 'search_result_photos_flow_test.dart' as search_result_photos;
import 'search_results_header_flow_test.dart' as search_results_header;
import 'search_results_order_flow_test.dart' as search_results_order;
import 'search_by_date_flow_test.dart' as search_by_date;
import 'search_rating_filter_flow_test.dart' as search_rating_filter;
import 'search_prefill_survives_name_edit_flow_test.dart'
    as search_prefill_survives_name_edit;
import 'client_shell_flow_test.dart' as client_shell;
import 'shell_nested_push_resolver_contract_test.dart'
    as shell_nested_push_resolver;
import 'client_shell_edge_swipe_back_flow_test.dart'
    as client_shell_edge_swipe_back;
import 'edit_profile_flow_test.dart' as edit_profile;
import 'edit_profile_redirect_flow_test.dart' as edit_profile_redirect;
import 'harness_retry_policy_flow_test.dart' as harness_retry_policy;
import 'forgot_password_otp_flow_test.dart' as forgot_password_otp;
import 'free_hours_salon_share_flow_test.dart' as free_hours_salon_share;
import 'free_hours_share_flow_test.dart' as free_hours_share;
import 'forgot_password_rate_limited_flow_test.dart'
    as forgot_password_rate_limited;
import 'forgot_password_by_phone_flow_test.dart' as forgot_password_by_phone;
import 'independent_multi_service_booking_flow_test.dart'
    as independent_multi_service_booking;
import 'kyiv_day_boundary_flow_test.dart' as kyiv_day_boundary;
import 'legal_links_and_otp_keyboard_flow_test.dart'
    as legal_links_and_otp_keyboard;
import 'logout_flow_test.dart' as logout;
import 'push_foreground_refresh_flow_test.dart' as push_foreground_refresh;
import 'push_tap_flow_test.dart' as push_tap;
import 'push_token_registration_flow_test.dart' as push_token_registration;
import 'master_appointment_child_booking_actions_flow_test.dart'
    as master_appointment_child_booking_actions;
import 'master_archive_flow_test.dart' as master_archive;
import 'master_archive_per_service_complete_flow_test.dart'
    as master_archive_per_service_complete;
import 'master_archive_review_flow_test.dart' as master_archive_review;
import 'master_booking_provider_actions_flow_test.dart'
    as master_booking_provider_actions;
import 'master_bookings_flow_test.dart' as master_bookings;
import 'guest_phone_tap_to_call_flow_test.dart' as guest_phone_tap_to_call;
import 'master_bookings_month_step_flow_test.dart'
    as master_bookings_month_step;
import 'master_bookings_week_flow_test.dart' as master_bookings_week;
import 'master_calendar_notes_flow_test.dart' as master_calendar_notes;
import 'master_bookings_week_reschedule_return_flow_test.dart'
    as master_bookings_week_reschedule_return;
import 'salon_board_reschedule_return_flow_test.dart'
    as salon_board_reschedule_return;
import 'master_bookings_week_entrance_flow_test.dart'
    as master_bookings_week_entrance;
import 'master_bookings_week_rail_flow_test.dart' as master_bookings_week_rail;
import 'master_bookings_week_seeded_create_flow_test.dart'
    as master_bookings_week_seeded_create;
import 'master_bookings_declared_time_cards_flow_test.dart'
    as master_bookings_declared_time_cards;
import 'master_bookings_working_hours_window_flow_test.dart'
    as master_bookings_working_hours_window;
import 'master_create_booking_test.dart' as master_create_booking;
import 'master_walk_in_add_hours_flow_test.dart' as master_walk_in_add_hours;
import 'walk_in_pick_client_flow_test.dart' as walk_in_pick_client;
import 'book_client_from_card_flow_test.dart' as book_client_from_card;
import 'client_card_next_visit_flow_test.dart' as client_card_next_visit;
import 'master_avatar_upload_test.dart' as master_avatar_upload;
import 'owner_admin_avatar_upload_test.dart' as owner_admin_avatar_upload;
import 'salon_logo_cover_owner_test.dart' as salon_logo_cover_owner;
import 'salon_logo_surfaces_flow_test.dart' as salon_logo_surfaces_flow;
import 'own_avatar_surface_matrix_test.dart' as own_avatar_surface_matrix;
import 'master_home_add_services_flow_test.dart' as master_home_add_services;
import 'master_setup_hint_dots_flow_test.dart' as master_setup_hint_dots;
import 'master_setup_hub_flow_test.dart' as master_setup_hub;
import 'salon_setup_hub_flow_test.dart' as salon_setup_hub;
import 'master_leave_client_feedback_flow_test.dart'
    as master_leave_client_feedback;
import 'master_profile_address_block_flow_test.dart'
    as master_profile_address_block;
import 'master_own_profile_bio_flow_test.dart' as master_own_profile_bio;
import 'master_settings_instagram_flow_test.dart' as master_settings_instagram;
import 'settings_contacts_in_security_flow_test.dart'
    as settings_contacts_in_security;
import 'settings_parity_flow_test.dart' as settings_parity;
import 'master_own_profile_reviews_tab_flow_test.dart'
    as master_own_profile_reviews_tab;
import 'passport_flow_test.dart' as passport;
import 'public_master_profile_flow_test.dart' as public_master_profile;
import 'public_salon_profile_flow_test.dart' as public_salon_profile;
import 'phone_first_auth_flow_test.dart' as phone_first_auth;
import 'existing_user_phone_capture_flow_test.dart'
    as existing_user_phone_capture;
import 'staff_invite_by_phone_flow_test.dart' as staff_invite_by_phone;
import 'salon_booking_coverage_retry_flow_test.dart'
    as salon_booking_coverage_retry;
import 'salon_booking_flow_test.dart' as salon_booking;
import 'booking_time_too_late_flow_test.dart' as booking_time_too_late;
import 'salon_booking_service_cap_flow_test.dart' as salon_booking_service_cap;
import 'salon_management_profile_flow_test.dart' as salon_management_profile;
import 'salon_edit_forms_flow_test.dart' as salon_edit_forms;
import 'fresh_edit_forms_flow_test.dart' as fresh_edit_forms;
import 'settlement_autocomplete_flow_test.dart' as settlement_autocomplete;
import 'saved_settlement_label_flow_test.dart' as saved_settlement_label;
import 'register_salon_flow_test.dart' as register_salon;
import 'salon_pending_invites_flow_test.dart' as salon_pending_invites;
import 'salon_staff_settings_flow_test.dart' as salon_staff_settings;
import 'salon_staff_settings_admin_gate_flow_test.dart'
    as salon_staff_settings_admin_gate;
import 'salon_archive_flow_test.dart' as salon_archive;
import 'salon_booking_pager_flow_test.dart' as salon_booking_pager;
import 'salon_create_booking_test.dart' as salon_create_booking;
import 'salon_service_favourite_flow_test.dart' as salon_service_favourite;
import 'schedule_apply_range_error_flow_test.dart'
    as schedule_apply_range_error;
import 'schedule_edit_flow_test.dart' as schedule_edit;
import 'schedule_first_create_flow_test.dart' as schedule_first_create;
import 'schedule_weekly_quick_fill_flow_test.dart'
    as schedule_weekly_quick_fill;
import 'schedule_override_conflict_flow_test.dart'
    as schedule_override_conflict;
import 'schedule_reset_day_to_template_flow_test.dart'
    as schedule_reset_day_to_template;
import 'schedule_template_range_save_flow_test.dart'
    as schedule_template_range_save;
import 'schedule_extra_hours_edit_flow_test.dart' as schedule_extra_hours_edit;
import 'schedule_template_replaces_overrides_flow_test.dart'
    as schedule_template_replaces_overrides;
import 'salon_admin_edit_master_schedule_flow_test.dart'
    as salon_admin_edit_master_schedule;
import 'salon_master_services_target_flow_test.dart'
    as salon_master_services_target;
import 'salon_owner_unassign_master_service_flow_test.dart'
    as salon_owner_unassign_master_service;
import 'salon_master_bookings_nav_flow_test.dart' as salon_master_bookings_nav;
import 'salon_owner_bookings_board_flow_test.dart'
    as salon_owner_bookings_board;
import 'salon_master_client_review_flow_test.dart'
    as salon_master_client_review;
import 'salon_master_own_profile_tabs_flow_test.dart'
    as salon_master_own_profile_tabs;
import 'salon_master_schedule_nav_flow_test.dart' as salon_master_schedule_nav;
import 'salon_master_services_read_only_flow_test.dart'
    as salon_master_services_read_only;
import 'salon_owner_edit_master_schedule_flow_test.dart'
    as salon_owner_edit_master_schedule;
import 'salon_owner_set_master_services_flow_test.dart'
    as salon_owner_set_master_services;
import 'salon_admin_set_master_services_flow_test.dart'
    as salon_admin_set_master_services;
import 'service_favourite_flow_test.dart' as service_favourite;
import 'service_append_flow_test.dart' as service_append;
import 'services_catalogue_refresh_flow_test.dart'
    as services_catalogue_refresh;
import 'service_copy_flow_test.dart' as service_copy;
import 'service_copy_hint_flow_test.dart' as service_copy_hint;
import 'client_booking_service_copy_flow_test.dart'
    as client_booking_service_copy;
import 'salon_booking_service_copy_flow_test.dart'
    as salon_booking_service_copy;
import 'service_copy_row_flow_test.dart' as service_copy_row;
import 'services_duration_quick_pick_flow_test.dart'
    as services_duration_quick_pick;
import 'service_crud_flow_test.dart' as service_crud;
import 'service_delete_flow_test.dart' as service_delete;
import 'service_duplicate_flow_test.dart' as service_duplicate;
import 'service_edit_category_type_test.dart' as service_edit_category_type;
import 'service_preselection_flow_test.dart' as service_preselection;
import 'service_setup_field_error_flow_test.dart' as service_setup_field_error;
import 'service_type_suggestion_conflict_flow_test.dart'
    as service_type_suggestion_conflict;
import 'settings_change_password_flow_test.dart' as settings_change_password;
import 'support_contact_flow_test.dart' as support_contact;
import 'swipe_to_delete_salon_flow_test.dart' as swipe_to_delete_salon;
import 'owner_delete_account_flow_test.dart' as owner_delete_account;
import 'velvet_snack_flow_test.dart' as velvet_snack;
import 'media_avatar_upload_flow_test.dart' as media_avatar_upload;
import 'portfolio_data_layer_flow_test.dart' as portfolio_data_layer;
import 'notification_bell_flow_test.dart' as notification_bell;
import 'nav_bar_stays_still_flow_test.dart' as nav_bar_stays_still;
import 'notification_tap_to_detail_flow_test.dart'
    as notification_tap_to_detail;
import 'notifications_flow_test.dart' as notifications;
import 'notification_booking_reminder_flow_test.dart'
    as notification_booking_reminder;
import 'notifications_mark_read_flow_test.dart' as notifications_mark_read;
import 'notification_category_decision_flow_test.dart'
    as notification_category_decision;
import 'notifications_provider_flow_test.dart' as notifications_provider;
import 'wishlist_flow_test.dart' as wishlist;
import 'wishlist_rebook_flow_test.dart' as wishlist_rebook;
import 'wishlist_remove_failure_flow_test.dart' as wishlist_remove_failure;
import 'portfolio_render_flow_test.dart' as portfolio_render;
import 'portfolio_multi_pick_flow_test.dart' as portfolio_multi_pick;
import 'client_note_background_photo_flow_test.dart'
    as client_note_background_photo;
import 'client_notes_flow_test.dart' as client_notes;
import 'client_notes_salon_flow_test.dart' as client_notes_salon;
import 'salon_owner_view_master_portfolio_flow_test.dart'
    as salon_owner_view_master_portfolio;
import 'portfolio_upload_flow_test.dart' as portfolio_upload;
import 'portfolio_upload_cap_flow_test.dart' as portfolio_upload_cap;
import 'portfolio_photo_viewer_flow_test.dart' as portfolio_photo_viewer;
import 'small_photos_flow_test.dart' as small_photos;
import 'ugc_report_content_flow_test.dart' as ugc_report_content;
import 'ugc_profile_report_block_flow_test.dart' as ugc_profile_report_block;
import 'ugc_blocked_clients_flow_test.dart' as ugc_blocked_clients;
import 'wishlist_salon_service_redirect_flow_test.dart'
    as wishlist_salon_service_redirect;
import 'tap_reentrancy_flow_test.dart' as tap_reentrancy;
import 'update_gate_test.dart' as update_gate;
import 'social_app_config_gating_flow_test.dart' as social_app_config_gating;
import 'social_google_errors_flow_test.dart' as social_google_errors;
import 'social_link_login_background_flow_test.dart'
    as social_link_login_background;
import 'social_link_login_fallback_flow_test.dart'
    as social_link_login_fallback;
import 'social_signup_background_flow_test.dart' as social_signup_background;
import 'social_google_signup_flow_test.dart' as social_google_signup;
import 'social_google_returning_user_flow_test.dart'
    as social_google_returning_user;
import 'social_google_collision_link_flow_test.dart'
    as social_google_collision_link;
import 'social_google_invite_flow_test.dart' as social_google_invite;
import 'social_google_logout_picker_flow_test.dart'
    as social_google_logout_picker;
import 'social_google_fresh_token_flow_test.dart' as social_google_fresh_token;
import 'sign_in_methods_flow_test.dart' as sign_in_methods;
import 'social_create_password_flow_test.dart' as social_create_password;
import 'social_phone_change_reauth_flow_test.dart'
    as social_phone_change_reauth;
import 'social_delete_account_disconnect_flow_test.dart'
    as social_delete_account_disconnect;
import 'social_reset_notice_unlink_flow_test.dart'
    as social_reset_notice_unlink;
import 'provider_email_adoption_flow_test.dart' as provider_email_adoption;

void main() {
  // Initialise the integration binding ONCE for the whole aggregated run.
  // Each flow main() also calls this; ensureInitialized() is idempotent, so the
  // subsequent calls are no-ops.
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // Register every flow's tests in sequence. Each main() only registers
  // groups/testWidgets (plus its own setUp/tearDown), so the order below is the
  // execution order. Each testWidgets pumps a fresh app via AppHarness.boot()
  // and resets global state via AppHarness.tearDownHarness — the per-test
  // re-launch model that directory-mode batching cannot provide.
  group('auth_login_flow', auth_login.main);
  // Phase 066 — cold start + login with Firebase unavailable (host, throwing
  // init, hung init); pushAvailableProvider resolves false, never blocks.
  group('app_boot_without_firebase_flow', app_boot_without_firebase.main);
  // Phase 21.1 — SALON_OWNER landing regression (the Step 5 fix): fresh
  // login AND the post-registration done_to_app CTA both land on the My
  // Salons Hub, never the pre-Phase-21.1 `/` placeholder.
  group('salon_owner_landing_flow', salon_owner_landing.main);
  group('salon_shell_landing_flow', salon_shell_landing.main);
  // Phase 288 — owner reopens on the last-visited salon across a relaunch;
  // stale pointer self-heals; sign-out forgets it (D6).
  group('owner_relaunch_last_salon_flow', owner_relaunch_last_salon.main);
  // Phase 21.14 — the owner's own «Профіль» tab: the shell slot-2 swap plus
  // the `hasMasterProfile` tri-state and its 404 degrade, over the wire.
  group('owner_own_profile_flow', owner_own_profile.main);
  group('owner_master_mode_flow', owner_master_mode.main);
  // Phase 385 (24.1h) — decision 7: a bookable owner (service + schedule
  // set in master mode) appears in the client «Команда»; a non-bookable one
  // does not.
  group(
    'owner_master_client_visibility_flow',
    owner_master_client_visibility.main,
  );
  group('admin_own_profile_flow', admin_own_profile.main);
  group('owner_settings_hub_flow', owner_settings_hub.main);
  group('booking_links_flow', booking_links.main);
  // The invite-accept -> /salons/home landing (2026-09-06 incident): an
  // invited SALON_ADMIN's session must carry `salonId` off the accept
  // envelope alone — the ONLY session-establishing flow with no `GET
  // /users/me` behind it to repair a dropped binding.
  group('invite_accept_admin_landing_flow', invite_accept_admin_landing.main);
  group('salon_shell_tab_sync_flow', salon_shell_tab_sync.main);
  // Independent-master MULTI-SERVICE booking (Step 2.7 Rule 3b) — two services
  // → two POST /bookings (distinct service/start/key) → success, plus the
  // partial-failure/same-key-retry path (re-authored from the removed
  // client_booking_conflict_flow against the new per-appointment contract).
  group(
    'independent_multi_service_booking_flow',
    independent_multi_service_booking.main,
  );
  // My Bookings → Booking Detail → Cancel journey (Step 2.7 Rule 3b) — the
  // auto-confirm state machine end-to-end against a mutating fake backend.
  group('client_my_bookings_cancel_flow', client_my_bookings_cancel.main);
  // My Bookings pagination/sort regression (Step 2.7 Rule 3b, mobile-qa) —
  // Bug B (dropped `sort` param) + Bug A (per-status fan-out+merge) against a
  // REAL (statuses, sort, page) fake-backend slice, not hand-picked buckets.
  group(
    'client_my_bookings_pagination_sort_flow',
    client_my_bookings_pagination_sort.main,
  );
  // Phase 227 — the headline «Мої записи» server-side `partition` cutover
  // (Step 2.7 Rule 3b, mobile-qa) — an elapsed CONFIRMED booking reclassified
  // into Минулі by a partition-AWARE fake backend (the mocked-repository
  // unit/widget tiers cannot prove this), plus the rollout-safety-valve
  // negative control.
  group('client_my_bookings_partition_flow', client_my_bookings_partition.main);
  // MO-5 — multi-service VISIT render/detail/cancel (Step 2.7 Rule 3b): a
  // visit's per-service `/bookings/me` rows collapse into ONE grouped card, its
  // detail loads via getAppointment, and cancel routes per-booking (the
  // whole-visit cancel route was removed, B475).
  group('client_visit_render_flow', client_visit_render.main);
  // Frozen RANGE price band end-to-end (Step 2.7 Rule 3b, mobile-qa) — a wire
  // `priceMaxAtBooking` surviving deserialization → BookingMapper →
  // Booking.priceMax → priceLabel onto the CLIENT list card, «Деталі запису»
  // and the add-to-calendar export, plus the MASTER timeline card and the
  // "null ceiling is a single price, not a missing value" case. Registered in
  // PART 1 beside the other bookings flows (the split is a process split, not
  // a semantic one) even though its second test drives the master surface.
  group('booking_price_band_flow', booking_price_band.main);
  // Elapsed CONFIRMED booking → read-only detail (Step 2.7 Rule 3b) — same
  // harness/detail as the cancel flow, but the seed window is pushed into the
  // past so reschedule + cancel + add-to-calendar drop away and only
  // «Записатись знову» is offered.
  // Unrecognised backend status → read-only, powerless detail (Step 2.7
  // Rule 3b, security S1) — the `BookingStatus.unknown` decode contract driven
  // from the WIRE, which no widget test can reach: the row must survive the
  // mapper (it used to be silently DROPPED) and must grant nothing (it used to
  // fall back to CONFIRMED, unlocking the local add-to-calendar write).
  group(
    'booking_unknown_status_readonly_flow',
    booking_unknown_status_readonly.main,
  );
  group(
    'client_elapsed_booking_readonly_flow',
    client_elapsed_booking_readonly.main,
  );
  // CLIENT reschedule journey (Step 2.7 Rule 3b) — detail «Перенести» → slot
  // picker → new date+time → confirm (RESCHEDULE mode) → PATCH /reschedule →
  // success, plus both provider invalidations + the Home-Hub entry point.
  group('client_reschedule_flow', client_reschedule.main);
  // CLIENT leave-review journey (Step 2.7 Rule 3b) — COMPLETED booking detail
  // → «Залишити відгук» → rate 5 + comment → POST /reviews → success pops back
  // and the invalidated detail hides the entry CTA.
  group('client_leave_review_flow', client_leave_review.main);
  group('booking_review_app_link_flow', booking_review_app_link.main);
  // CLIENT rebook-from-past journey (Phase 350, Step 2.7 Rule 3b) — Минулі →
  // a past booking's «Записатись знову» → the REAL Step 1 (ServiceSelector
  // Sheet) opens for the SAME master with that booking's service already
  // checked but editable; add-a-second/uncheck-and-pick-another both thread
  // the exact resulting masterServiceId set into working-days/slots; a
  // SALON-master booking rebooks directly (D4); a deactivated service
  // pre-checks nothing (D6).
  group('client_rebook_from_past_flow', client_rebook_from_past.main);
  // CLIENT review-staleness regression (Step 2.7 Rule 3b, mobile-qa) — the
  // REPORTED bug: a client who viewed a master's public profile, then left a
  // review WITHOUT restarting the app, saw a stale rating / review count and
  // none of their own review. The three master surfaces are independent
  // 5-minute `keepAlive` caches; `invalidateMasterReviewSurfaces` fans out to
  // all of them (all four review SORT buckets included).
  group(
    'client_review_refreshes_master_surfaces_flow',
    client_review_refreshes_master_surfaces.main,
  );
  // Phase 233 — the SALON half of the same bug, unblocked by phase 232's
  // `Booking.salonId`. Same journey, same three independent 5-minute
  // `keepAlive` caches, keyed on the salon instead of the master;
  // `invalidateSalonReviewSurfaces` fans out to all of them (all four salon
  // SORT buckets included). The fake's salon aggregate is seeded SMALL and
  // reconciled (4.0 → 4.2 across five reviews) so the assertions can tell a
  // genuine refetch from a cache hit BY VALUE.
  group(
    'client_review_refreshes_salon_surfaces_flow',
    client_review_refreshes_salon_surfaces.main,
  );
  // Phase 240 rating visibility (Step 2.7 Rule 3b, mobile-qa) — the REPORTED
  // bug's journey: a master's rating reaching «Деталі запису» and «Залишити
  // відгук» off the WIRE (which no mocked-repository tier can prove), and
  // BOTH cards taping through to that master's public reviews. Plus the
  // pre-240 stale-`0.0`-with-absent-count negative control, which is a
  // property of the wire alone.
  group(
    'client_booking_rating_visibility_flow',
    client_booking_rating_visibility.main,
  );

  group('client_home_hub_flow', client_home_hub.main);
  group('client_favorites_flow', client_favorites.main);
  group('client_logout_flow', client_logout.main);
  group(
    'client_session_switch_my_bookings_flow',
    client_session_switch_my_bookings.main,
  );
  group('client_delete_account_flow', client_delete_account.main);
  // Staff delete-account widening (2026-09-08, Step 2.7 Rule 3b, mobile-qa)
  // — SALON_MASTER / INDEPENDENT_MASTER / SALON_ADMIN reachability + the
  // brand-new admin tune-button route, role-correct dialog copy, and the
  // SALON_OWNER negative control. Registered beside `client_delete_account
  // _flow`, whose row/dialog it shares.
  group('staff_delete_account_flow', staff_delete_account.main);
  // Phase 410 (R.3 D8, Step 2.7 Rule 3b) — «Надсилати звіти про збої» on
  // the «Акаунт» page: default ON, OFF/ON persisted across a relaunch.
  group('crash_reports_toggle_flow', crash_reports_toggle.main);
  group('client_profile_settings_flow', client_profile_settings.main);
  group('client_search_flow', client_search.main);
  // M509 — the «Клієнти» tab on every provider surface (list → search → paging
  // → row tap; salon shell, master bar, salon master, owner master mode).
  group('clients_tab_flow', clients_tab.main);
  group('clients_card_flow', clients_card.main);
  // M548 — a rated guest shows the server rating on card / rating page / row.
  group('guest_client_rating_readout_flow', guest_client_rating_readout.main);
  group('client_rating_comments_flow', client_rating_comments.main);
  // M544 — remove a client from «Клієнти» (swipe / card «⋯») + undo snack
  // countdown; owner/admin shared vs salon-master scope; re-book comeback.
  group('clients_remove_from_list_flow', clients_remove_from_list.main);
  group('clients_remove_scope_rebook_flow', clients_remove_scope_rebook.main);
  // Search-query + filters SIMULTANEITY (Step 2.7 Rule 3b) — a Cyrillic `q`
  // reaching /search/masters + /search/salons TOGETHER with location.cityId,
  // category and a price bound on the SAME request, plus the results
  // screen receiving them intact. (The results screen no longer hosts a search
  // field; the shrink/below-minimum contract lives in the flow below.)
  group(
    'client_search_query_with_filters_flow',
    client_search_query_with_filters.main,
  );
  // Search-query SHRINK round trip (Step 2.7 Rule 3b) — the direction every
  // other search test misses. Applies «манікюр», renders its results, goes
  // back, shortens to «ма» and asserts the error state, the blocked CTA, the
  // surviving typed characters and — the original defect — that the stale
  // result set is genuinely unreachable (no second GET for the pre-shrink
  // term). Plus the empty-box escape hatch.
  group('client_search_query_shrink_flow', client_search_query_shrink.main);
  // Phase 352 — «Пошук» suggestion list, place-scoped end to end: pick a
  // settlement, type a term, tap a SERVICE row, and prove the refetch when
  // the settlement changes while the term is still typed.
  group('search_suggestions_flow', search_suggestions.main);
  // Phase 760 — work photos on search result cards: row drag, viewer, the
  // rest past «+N», card → profile → back, forced logout.
  group('search_result_photos_flow', search_result_photos.main);
  // Phase 761 — the results header, and one order over masters and salons.
  group('search_results_header_flow', search_results_header.main);
  group('search_results_order_flow', search_results_order.main);
  // Phase 762 — «Коли?»: a period, an empty day, «Прибрати дату», 429 / 503.
  group('search_by_date_flow', search_by_date.main);
  // Phase 767 — the rating filter: filter page, results, chip.
  group('search_rating_filter_flow', search_rating_filter.main);
  // Search prefill survives a mid-session name edit (refreshUser) — the
  // `.select(user.id)` narrowing regression (Step 2.7 Rule 3b).
  group(
    'search_prefill_survives_name_edit_flow',
    search_prefill_survives_name_edit.main,
  );
  // Five-times-patched regression (Step 2.7 Rule 3b, mobile-qa) — a profile-
  // location save must ALWAYS win over an earlier manual pick made through
  // Пошук's OWN locality picker (`_userTouchedLocality`), composing all three
  // legs (Search's real picker touch → real routing to Location edit → real
  // save → real ClientShell tab switch back into Search) that no single
  // existing flow covers together.
  group(
    'client_profile_location_save_overrides_search_touch_flow',
    client_profile_location_save_overrides_search_touch.main,
  );
  group('client_shell_flow', client_shell.main);
  // AppHarness location-resolver contract (2026-07-31 debug chain): a
  // context.push onto a shell-nested leaf (/bookings/:bookingId) must leave
  // location() on the stale branch root while nestedPushLocation() sees the
  // leaf — pins the two resolvers apart so neither can be quietly conflated.
  group('shell_nested_push_resolver_contract', shell_nested_push_resolver.main);
  // CLIENT left-edge swipe-back → Home tab (Step 2.7 Rule 3b) — the gesture
  // twin of the R1 system-back flow in client_shell_flow_test.dart Test 7.
  group('client_shell_edge_swipe_back_flow', client_shell_edge_swipe_back.main);
  group('edit_profile_flow', edit_profile.main);
  group('edit_profile_redirect_flow', edit_profile_redirect.main);
  // Beautica OTP task Phase B6 — forgot-password email → OTP → new password.
  group('forgot_password_otp_flow', forgot_password_otp.main);
  // Phase 608 — «Вільні години»: schedule icon → pick days → × / restore →
  // share one PNG + caption (?s=s); A7 re-check; no icon without a live link.
  group('free_hours_salon_share_flow', free_hours_salon_share.main);
  group('free_hours_share_flow', free_hours_share.main);
  group('forgot_password_rate_limited_flow', forgot_password_rate_limited.main);
  // Phone-first hardening — forgot-password by phone end to end, plus the
  // App Check 403 / 503 answers on the SMS send.
  group('forgot_password_by_phone_flow', forgot_password_by_phone.main);
  // Harness ratchet — pins AppHarness.boot's DEFAULT retry predicate to the
  // production one. Not a user journey: it guards the boot policy every other
  // flow in this file inherits.
  group('harness_retry_policy_flow', harness_retry_policy.main);
  group('logout_flow', logout.main);
  group('push_token_registration_flow', push_token_registration.main);
  // Phase 068 — a foreground FCM message refreshes the bell / merges into the
  // open feed after the debounce; a permission-denied user is ignored.
  group('push_foreground_refresh_flow', push_foreground_refresh.main);
  // Phase 069 — a push TAP (background / cold start) opens its destination,
  // marks the notification read; a signed-out launch tap is dropped.
  group('push_tap_flow', push_tap.main);
  // Master-home zero-services «Додати послуги» CTA → /services/setup
  // (Step 2.7 Rule 3b — master home → service-setup journey).
  // Phase 7.2/7.6 — the INDEPENDENT_MASTER «Мої записи» → day rail →
  // PROVIDER-view booking detail journey (Step 2.7 Rule 3b).
  group('master_bookings_flow', master_bookings.main);
  group('guest_phone_tap_to_call_flow', guest_phone_tap_to_call.main);
  // fix/login-unverified-403 (mobile-qa, Rule 3b) — Account privacy row +
  // step-1 terms link launch the beautica.app legal URLs; a cell tap re-shows
  // the OTP keyboard on /verification.
  group('legal_links_and_otp_keyboard_flow', legal_links_and_otp_keyboard.main);
  // Phase 248 (mobile-dev) — the «+» add-booking entry point → the Phase 247
  // walk-in wizard, end to end: fill client → pick service → pick date/slot
  // → confirm → done → pop → the new booking visible in the refetched day
  // list. Registered beside `master_bookings_flow`, whose login/router
  // scaffolding it shares.
  group('master_create_booking_flow', master_create_booking.main);
  // M553 (BOOK-79) — walk-in client step: pick an existing client (IM own
  // list, owner salon list), prefill, submit; SALON_MASTER gets no picker.
  group('walk_in_pick_client_flow', walk_in_pick_client.main);
  // M559 — provider walk-in on a NO_SCHEDULE day: popup → add hours (10:00
  // prefill) → save → time step with the first slot selected → book → done.
  group('master_walk_in_add_hours_flow', master_walk_in_add_hours.main);
  // M543 (CLI-80) — «Записати» on the client card → prefilled walk-in.
  group('book_client_from_card_flow', book_client_from_card.main);
  group('client_card_next_visit_flow', client_card_next_visit.main);
  // Phase 231 (mobile-qa, Step 2.7 Rule 3b) — the master «Архів» page: past
  // bookings including an elapsed-unclosed row, filtering to «Заплановано»,
  // closing via «Виконано» on the real HTTP boundary, the client-side-filter
  // auto-continue past a zero-match raw page, and the terminal empty state.
  // Registered beside `master_bookings_flow`, whose login/router scaffolding
  // it shares.
  group('master_archive_flow', master_archive.main);
  // 2026-08-17 CRITICAL regression (mobile-qa, Step 2.7 Rule 3b) — completing
  // ONE service of a multi-service visit from the archive must route to the
  // PER-SERVICE endpoint and leave its not-yet-started siblings CONFIRMED and
  // absent from the refetched HISTORY list. Registered beside
  // `master_archive_flow`, whose login/router scaffolding it shares.
  group(
    'master_archive_per_service_complete_flow',
    master_archive_per_service_complete.main,
  );
  // 2026-08-16 follow-up (mobile-qa, Step 2.7 Rule 3b) — the archive's
  // «Відгук» entry point + the invalidation-regression guard for a decline
  // performed from the pushed detail screen (not the archive's own
  // «Виконано» slot). Registered beside `master_archive_flow`, whose
  // login/router scaffolding it shares.
  group('master_archive_review_flow', master_archive_review.main);
  // Варіант D port (mobile-qa, Step 2.7 Rule 3b) — pins the ORIGINAL field
  // bug this rework fixes: a month step must move BOTH the selection and the
  // fetched query, not just relabel/re-scroll. Registered beside
  // `master_bookings_flow`, whose screen and login/router scaffolding it
  // shares.
  group('master_bookings_month_step_flow', master_bookings_month_step.main);
  // Week-pager / headerless-grid rework (mobile-qa, Step 2.7 Rule 3b) — the
  // rail opens on today's Mon→Sun week and pages whole weeks; paging selects
  // NOTHING and fetches nothing; the month+year label is permanent, anchored
  // identically in both resting states, follows a month page and survives the
  // collapse; and no ‹ › chevrons exist on this screen.
  group('master_bookings_week_rail_flow', master_bookings_week_rail.main);
  // Phase 485 — the provider «Записи» week view: «3 дні» opens on the
  // injected clock's week, a fling rests on a day boundary, the booking
  // detail round trip and «День» read the same week (one request).
  group('master_bookings_week_flow', master_bookings_week.main);
  // Phase 612 — (+) chooser, calendar-note create/edit/delete, 409, SALON_MASTER.
  group('master_calendar_notes_flow', master_calendar_notes.main);
  // Prod hotfix 1.9.0+12 — «Записи» week header after reschedule → home →
  // back (KeepAliveLru dead-link closed-subscription crash).
  group(
    'master_bookings_week_reschedule_return_flow',
    master_bookings_week_reschedule_return.main,
  );
  // Prod hotfix 1.9.0+12 — salon «Записи» DAY board after reschedule → home →
  // back (DayKeepAliveLru closed-subscription twin of the week flow).
  group(
    'salon_board_reschedule_return_flow',
    salon_board_reschedule_return.main,
  );
  // Phase 486 — the week view's load moment: opening «Записи» plays the
  // entrance once (not on a week step or «День»); reduced motion: no frame
  // moves (Step 2.7 Rule 3b).
  group(
    'master_bookings_week_entrance_flow',
    master_bookings_week_entrance.main,
  );
  // Phase 487 — an empty week-grid tap seeds the create wizard: guest →
  // service → the picker preselects the tapped day + time (or the next later
  // offered slot) → confirm books it; owner master-mode variant; a
  // hand-typed `?at=` never bypasses the route guards (Step 2.7 Rule 3b).
  group(
    'master_bookings_week_seeded_create_flow',
    master_bookings_week_seeded_create.main,
  );
  // Phase 244 — the master booking timeline's working-hours window: a day
  // with no published hours shows the gray state (CTA → /schedule?date=,
  // pre-selected); a day with hours + a booking renders the bounded timeline
  // (Step 2.7 Rule 3b).
  group(
    'master_bookings_working_hours_window_flow',
    master_bookings_working_hours_window.main,
  );
  // Phase 244 follow-up — the declared-time cards: an EXPLICIT_TIMES day
  // renders DeclaredTimeCards (a booked slot + a free slot), never the grid,
  // never the gray state (Step 2.7 Rule 3b). Registered beside the
  // working-hours-window flow, whose composition it shares.
  group(
    'master_bookings_declared_time_cards_flow',
    master_bookings_declared_time_cards.main,
  );
  // Kyiv-day-authority audit (backlog :226, mobile-qa 2026-08-02) — pins the
  // «Мої записи» day-scoped landing fetch AND the booked-days rail window to
  // the KYIV calendar day, never the UTC/device one, against a real
  // fake-backed HTTP boundary (Step 2.7 Rule 3b). Registered here, beside
  // `master_bookings_flow`, whose screen it drives.
  group('kyiv_day_boundary_flow', kyiv_day_boundary.main);
  // Track 27.x Wave A — the PROVIDER decline/complete round trip against a
  // real HTTP boundary (Step 2.7 Rule 3b).
  group(
    'master_booking_provider_actions_flow',
    master_booking_provider_actions.main,
  );
  // Track 27.x/MO-6 — the same PROVIDER decline/complete round trip, but for
  // an appointment-child (multi-service visit) booking: routes to
  // AppointmentRepository instead of the per-booking endpoints, reschedule
  // hidden (Step 2.7 Rule 3b).
  group(
    'master_appointment_child_booking_actions_flow',
    master_appointment_child_booking_actions.main,
  );
  group('master_home_add_services_flow', master_home_add_services.main);
  // 2026-10-30 — master-nav setup-hint dots: both on → add a service →
  // «Послуги» clears → save a working weekday → «Графік» clears.
  group('master_setup_hint_dots_flow', master_setup_hint_dots.main);
  // Phase 663 — the setup hub: register → hub → quick-fill → services →
  // bookable + link card → copy → calendar; «Пізніше»; plain sign-in.
  group('master_setup_hub_flow', master_setup_hub.main);
  // Phase 669 — the SALON_OWNER setup hub: register → «Готово» names the
  // salon → hub → «Ваш графік» → Save; «Пізніше»; CTA; plain sign-in.
  group('salon_setup_hub_flow', salon_setup_hub.main);
  // Track 7.x Wave B — the PROVIDER leave-client-feedback journey (detail →
  // «ВІДГУК ПРО КЛІЄНТА» → submit) against a real HTTP boundary (Step 2.7
  // Rule 3b).
  group('master_leave_client_feedback_flow', master_leave_client_feedback.main);
  // Phase 219/220/221 — own-profile split address lines + tap-to-expand
  // location note, driven against a real GET /masters/me response (Step 2.7
  // Rule 3b).
  group('master_profile_address_block_flow', master_profile_address_block.main);
  group(
    'master_own_profile_reviews_tab_flow',
    master_own_profile_reviews_tab.main,
  );
  // Phase 351 gap-fix (mobile-qa, 2026-09-25) — the AddLink -> real editor ->
  // save -> bio-shown round trip (acceptance #10), registered beside the
  // sibling own-profile flow above.
  group('master_own_profile_bio_flow', master_own_profile_bio.main);
  group('passport_flow', passport.main);
  // Phase 239 — the wish list's own journey: the nested /passport/wishlist
  // push, the shared-notifier removal across both surfaces, and the LAST
  // removal asserted mid-flight. Registered beside passport_flow because the
  // two share the same page and the same fake-backend fixtures.
  group('wishlist_flow', wishlist.main);
  // Phase 241 (mobile-qa) — «Записатись» rebooks a wish-list entry into the
  // REAL booking flow (pre-seeded + slot-scoped), plus the stale-service 404
  // race surfacing as a normal booking-flow failure and dropping the dead
  // entry afterward.
  group('wishlist_rebook_flow', wishlist_rebook.main);
  // mobile-qa (2026-08-08) — the FAILED un-favourite: optimistic removal
  // asserted mid-flight, restore at the ORIGINAL index (not appended), and
  // the failure snack. Closes the last known Beauty Passport track gap.
  group('wishlist_remove_failure_flow', wishlist_remove_failure.main);
  // Phase G — a SALON-sourced favourite redirects to the salon's own
  // profile, Майстри tab, filtered to the favourited service (never the
  // salon booking flow — Phase F's reversed cut). Registered beside the
  // other wishlist flows because it shares their fixtures and harness.
  group(
    'wishlist_salon_service_redirect_flow',
    wishlist_salon_service_redirect.main,
  );
  group('public_master_profile_flow', public_master_profile.main);
  group('public_salon_profile_flow', public_salon_profile.main);
  // M515 — phone-first login + 4-step registration (replaces the email
  // wizard's register_flow + register_locality_persistence_flow).
  group('phone_first_auth_flow', phone_first_auth.main);
  group('existing_user_phone_capture_flow', existing_user_phone_capture.main);
  group('staff_invite_by_phone_flow', staff_invite_by_phone.main);
  group('salon_booking_flow', salon_booking.main);
  // Phase 780 — a refused (too close) time: message, fresh list on back.
  group('booking_time_too_late_flow', booking_time_too_late.main);
  // Phase 266 (mobile-qa, Step 2.7 Rule 3b) — the getBookableMasters
  // degraded/retry sibling of `salon_booking_flow`: one selected service's
  // coverage fetch fails, must render the retry row (never the terminal
  // uncovered row), and a successful retry must recover it.
  group('salon_booking_coverage_retry_flow', salon_booking_coverage_retry.main);
  // Phase 420 (mobile-qa, Step 2.7 Rule 3b) — the 10-service visit cap:
  // an 11th catalogue tap is refused with the cap warning and «Далі» hands
  // the masters step exactly 10 services.
  group('salon_booking_service_cap_flow', salon_booking_service_cap.main);
  // Phase 21.2 QA follow-up (Step 2.7 Rule 3b) — SALON_OWNER editable salon
  // profile: real login → salonManageGuard admits a real session → PATCH
  // dirty-diff proven on the real wire body (mandate 3) → DELETE.
  group('salon_management_profile_flow', salon_management_profile.main);
  // Phase 21.10 QA follow-up (Step 2.7 Rule 3b) — the three new edit-form
  // routes (profile/address/contacts) reachable end-to-end via a real
  // SALON_OWNER session, plus the address form's locality-PAIR dirty-diff
  // regression pin (cityId/districtId diffed independently can submit an
  // invalid pair — see the file's own header doc).
  group('salon_edit_forms_flow', salon_edit_forms.main);
  group('fresh_edit_forms_flow', fresh_edit_forms.main);
  group('settlement_autocomplete_flow', settlement_autocomplete.main);
  // Phase 348 (Step 2.7 Rule 3b) — saved-settlement labels off the phase-330
  // wire: client village card + search prefill, village salon hub/hero short
  // label, and an unknown `citySettlementType` surviving login + cold start.
  group('saved_settlement_label_flow', saved_settlement_label.main);
  // Phase 21.3 QA follow-up (Step 2.7 Rule 3b) — SALON_OWNER registers a new
  // salon end to end: real hub -> real «+ Додати салон» CTA push -> real
  // form fill -> real POST /api/v1/salons -> real pop -> the new salon
  // rendered on the hub via the real ref.invalidate(mySalonsProvider)
  // refetch, no manual refresh.
  group('register_salon_flow', register_salon.main);
  // Phase 21.11 QA follow-up (Step 2.7 Rule 3b) — «Надіслані запрошення»:
  // real settings-hub row push -> real GET /invites/pending -> real per-row
  // DELETE -> the cancel PERSISTS across a genuine autoDispose refetch (the
  // one thing an optimistic client-side removal cannot be told apart from at
  // the widget tier). Also carries the deliberately-RED pin for the missing
  // `pendingInvitesProvider` invalidation on invite-send.
  group('salon_pending_invites_flow', salon_pending_invites.main);
  group('salon_staff_settings_flow', salon_staff_settings.main);
  group(
    'salon_staff_settings_admin_gate_flow',
    salon_staff_settings_admin_gate.main,
  );
  // mobile-qa (Step 2.7 Rule 3b) — the AppointmentPager rework's own 4
  // behaviours (arrow + swipe paging with inert-end proof, single-master
  // no-control, per-booking calendar pill count, cross-page comment
  // isolation reaching the wire) — registered beside `salon_booking_flow`,
  // whose confirm/success screens and fixtures it shares.
  group('salon_booking_pager_flow', salon_booking_pager.main);
  // Phase 341 (mobile-qa, Step 2.7 Rule 3b) — the salon multi-service
  // walk-in wizard, end to end, for BOTH SALON_OWNER and SALON_ADMIN: pick
  // three services -> the wire request carries all three assignment ids, in
  // order -> the done step renders all three server items. Proves the
  // cardinality regression phases 335-340 closed (the deleted
  // `_primaryService` shim used to send exactly one).
  group('salon_create_booking_flow', salon_create_booking.main);
  // Phase 345 — the SALON «Архів» end to end: one
  // `GET /bookings/salon/{id}?partition=HISTORY`, zero `/bookings/me`, two
  // masters attributed apart, an elapsed unclosed CONFIRMED row present and an
  // UPCOMING one absent, «Відгук» following the server flag, real page-1
  // paging off the salon endpoint, both admitted roles, and SALON_MASTER
  // bounced while keeping its own `/staff/bookings/archive`.
  group('salon_archive_flow', salon_archive.main);
  // Phase F — a real heart tap on the salon catalogue POSTs a SALON_SERVICE
  // favorite that the Beauty Passport genuinely reads back as a SALON row.
  // The MASTER-arm sibling of `service_favourite_flow`, registered beside it.
  group('salon_service_favourite_flow', salon_service_favourite.main);
  group('schedule_edit_flow', schedule_edit.main);
  group('schedule_first_create_flow', schedule_first_create.main);
  // SCH-85 (phase 661) — weekly editor quick-fill on a first-create.
  group('schedule_weekly_quick_fill_flow', schedule_weekly_quick_fill.main);
  // Phase M586 (Step 2.7 Rule 3b) — a rejected weekly-schedule save shows its
  // own copy keyed on the 400 `data.code` (apply sheet + editor Save).
  group('schedule_apply_range_error_flow', schedule_apply_range_error.main);
  // 2026-07-26 booking-conflict design (Step 2.7 Rule 3b) — save a day-off
  // through the REAL conflict-preview → confirm → write pipeline: no
  // conflicts saves straight through, a conflict gates behind
  // DayOffConflictDialog, confirming declines the conflicting booking,
  // backing out persists nothing at all.
  group('schedule_override_conflict_flow', schedule_override_conflict.main);
  group(
    'schedule_reset_day_to_template_flow',
    schedule_reset_day_to_template.main,
  );
  group('schedule_template_range_save_flow', schedule_template_range_save.main);
  group('schedule_extra_hours_edit_flow', schedule_extra_hours_edit.main);
  group(
    'schedule_template_replaces_overrides_flow',
    schedule_template_replaces_overrides.main,
  );
  // Phase 312 (Step 2.7 Rule 3b) — a SALON_ADMIN opens a chosen master's
  // schedule from the roster («Команда» tab) and edits it, pinned to NEVER
  // reach `GET /masters/me` (an admin has no master row of their own). The
  // SALON_OWNER counterpart lives below.
  group(
    'salon_admin_edit_master_schedule_flow',
    salon_admin_edit_master_schedule.main,
  );
  // Phase 309-311 (Step 2.7 Rule 3b) — the SALON_MASTER's real «Графік»
  // journey: real post-login landing dispatch onto `/staff/profile`, a real
  // `VelvetBottomNavBar` tap, the real `auth_redirect.dart` gate admitting
  // `/staff/schedule`, landing on the SAME `MasterScheduleScreen` an
  // INDEPENDENT_MASTER edits their own hours with.
  group('salon_master_schedule_nav_flow', salon_master_schedule_nav.main);
  // Phase 330/332 (Step 2.7 Rule 3b) — the SALON_MASTER's real «Записи»
  // journey: real post-login landing dispatch onto `/staff/profile`, a real
  // `VelvetBottomNavBar` tile-1 tap, the real `auth_redirect.dart` gate
  // admitting `/staff/bookings`, landing on the SAME `MasterBookingsScreen`
  // an INDEPENDENT_MASTER runs their day from — with the add (+) button
  // absent — and on into the SAME `MasterArchiveScreen`. Registered beside
  // `salon_master_schedule_nav_flow`, the direct sibling this flow mirrors.
  group('salon_master_bookings_nav_flow', salon_master_bookings_nav.main);
  // Phase 21.12 — the SALON_OWNER's «Записи» board, the sibling journey to
  // the SALON_MASTER one above.
  group('salon_owner_bookings_board_flow', salon_owner_bookings_board.main);
  group('salon_master_client_review_flow', salon_master_client_review.main);
  // Phase 321 (Step 2.7 Rule 3b) — the SALON_MASTER's real «Послуги»
  // journey: real post-login landing dispatch onto `/staff/profile`, a real
  // `VelvetBottomNavBar` tap, the real `auth_redirect.dart` gate admitting
  // `/staff/services`, landing on the SAME `ServicesListScreen`
  // (`writable: false`) an INDEPENDENT_MASTER manages their own menu with.
  // Registered beside `salon_master_schedule_nav_flow`, the direct sibling
  // this phase's flow mirrors.
  group(
    'salon_master_services_read_only_flow',
    salon_master_services_read_only.main,
  );
  // Phase 351 — the SALON_MASTER's own profile cards → tabs (D15), the
  // sibling journey to `master_own_profile_reviews_tab_flow` above.
  group(
    'salon_master_own_profile_tabs_flow',
    salon_master_own_profile_tabs.main,
  );
  // Phase 312 (Step 2.7 Rule 3b) — the SALON_OWNER counterpart of the admin
  // flow above: roster -> a chosen master's schedule -> a real edit and
  // write against the VIEWED master, never "me".
  group(
    'salon_owner_edit_master_schedule_flow',
    salon_owner_edit_master_schedule.main,
  );
  // Phase 318 (Step 2.7 Rule 3b) — the «Послуги» roster tile end to end: real
  // roster tap -> real salon-scoped ServicesListScreen -> real FAB bulk-add
  // -> D4 refetch -> real unassign -> D4 refetch again (closes the inherited
  // backlog row 802 MEDIUM), plus the INDEPENDENT_MASTER control arm.
  group(
    'salon_owner_set_master_services_flow',
    salon_owner_set_master_services.main,
  );
  // Phase 322 (Step 2.7 Rule 3b) — the SALON_ADMIN mirror of the flow
  // immediately above: the identical real roster-tap -> salon-scoped
  // ServicesListScreen -> FAB bulk-add -> unassign journey against the
  // admin's OWN salon (`salon-admin-1`/`master-admin-target`), plus the D4
  // negative arm — an admin of a DIFFERENT salon deep-linking the same
  // route is bounced. Registered beside `salon_owner_set_master_services_
  // flow`, the direct sibling this phase's flow mirrors.
  group(
    'salon_admin_set_master_services_flow',
    salon_admin_set_master_services.main,
  );
  // Phase 240 (mobile-qa) — hearting a SERVICE on the booking service-
  // selection sheet is a REAL POST /favorites; the wish list read-back is the
  // "origin story" the phase exists for.
  group('service_favourite_flow', service_favourite.main);
  // APPEND: a master WITH a catalogue opens /services/setup from the list FAB,
  // the type they already offer renders inert, and the bulk POST carries only
  // the new one (Step 2.7 Rule 3b — the one-screen add-services consolidation).
  group('service_append_flow', service_append.main);
  // fix/services-catalogue-refresh — an admin-approved category reaches
  // «Мої послуги» (pull) and the add-service picker (open past the 30 s floor).
  group('services_catalogue_refresh_flow', services_catalogue_refresh.main);
  group('salon_master_services_target_flow', salon_master_services_target.main);
  // Phase 319 (Step 2.7 Rule 3b) — the salon-target UNASSIGN journey, both
  // outcomes: the happy-path 204 (anchored on the target flow above), the
  // reactive 409 refusal re-showing the blocked dialog with no optimistic
  // removal, and the INDEPENDENT_MASTER control arm proving the blocked
  // dialog has no route to that persona at all.
  group(
    'salon_owner_unassign_master_service_flow',
    salon_owner_unassign_master_service.main,
  );
  // Phase 468 — an owned type re-added as a copy: free-duration seed + bulk
  // save, owned-duration CTA block, edit-form 409 on name + duration.
  group('service_copy_flow', service_copy.main);
  // Phase 469 — copy-name hint on the owner list: 60 + 90 pair hinted,
  // a custom rename drops both hints.
  group('service_copy_hint_flow', service_copy_hint.main);
  // Phase 470 — copy-name hint on the CLIENT master booking flow: catalogue
  // tile → slot shelf → confirm recap; both copies bookable in one visit.
  group('client_booking_service_copy_flow', client_booking_service_copy.main);
  // Phase 470 — copy-name hint on the CLIENT salon surfaces: «Послуги» tab,
  // service picker, master-assignment shelf and confirm recap.
  group('salon_booking_service_copy_flow', salon_booking_service_copy.main);
  // Phase 471 — «+ додати ще» adds a copy row to the same add-services save:
  // free-duration seed, blank-name collision, «Прибрати» drops the copy.
  group('service_copy_row_flow', service_copy_row.main);
  group('services_duration_quick_pick_flow', services_duration_quick_pick.main);
  group('service_crud_flow', service_crud.main);
  group('service_delete_flow', service_delete.main);
  // Service-create 409 DUPLICATE_SERVICE → inline service-type error, form stays
  // open, never errServer (Step 2.7 Rule 3b — the catalogue duplicate fix E2E).
  group('service_duplicate_flow', service_duplicate.main);
  group('service_edit_category_type', service_edit_category_type.main);
  // Search service-filter → booking pre-selection (Step 2.7 Rule 3b) — exact
  // serviceTypeSlug pre-check on the master + salon booking catalogues.
  group('service_preselection_flow', service_preselection.main);
  // Service-setup per-field 400 → inline row error (Step 2.7 Rule 3b) — the
  // bulk-save validation-error display fix, end-to-end.
  group('service_setup_field_error_flow', service_setup_field_error.main);
  // Suggest-a-service-type 409 data.code → own copy + resubmit (Step 2.7
  // Rule 3b) — fix/suggestion-conflict-messages, end-to-end.
  group(
    'service_type_suggestion_conflict_flow',
    service_type_suggestion_conflict.main,
  );
  // Beautica OTP task Phase B6 — settings change-password → OTP → forced logout.
  group('settings_change_password_flow', settings_change_password.main);
  group('support_contact_flow', support_contact.main);
  // Swipe-to-delete on «Мої салони» (mobile-qa CRITICAL fix, 2026-09-03) —
  // owner swipes -> confirms -> a real DELETE /api/v1/salons/{salonId}
  // round trip -> lands back on the hub with the remaining salon.
  group('swipe_to_delete_salon_flow', swipe_to_delete_salon.main);
  group('owner_delete_account_flow', owner_delete_account.main);
  // VelvetSnack AS A FEATURE (mobile-qa, Step 2.7 Rule 3b) — a real
  // failure-path error snack raised + auto-retired, a success snack
  // surviving the context.pop() that follows it, and single-slot
  // pre-emption against a real (non-same-tick) second trigger.
  group('velvet_snack_flow', velvet_snack.main);
  // Phase 361 — shared notification bell: dot iff unread > 0, tap -> /notifications.
  group('media_avatar_upload_flow', media_avatar_upload.main);
  // Phase 403 — portfolio data layer: upload/delete/limit/busy, salon + master.
  group('portfolio_data_layer_flow', portfolio_data_layer.main);
  group('master_avatar_upload', master_avatar_upload.main);
  // Phase 367 — own-avatar for owner/admin/client + role × surface matrix.
  group('owner_admin_avatar_upload', owner_admin_avatar_upload.main);
  group('salon_logo_cover_owner', salon_logo_cover_owner.main);
  group('salon_logo_surfaces_flow', salon_logo_surfaces_flow.main);
  group('own_avatar_surface_matrix', own_avatar_surface_matrix.main);
  group('notification_bell_flow', notification_bell.main);
  group('nav_bar_stays_still_flow', nav_bar_stays_still.main);
  // Phase 363 — feed: ✓ per row, mark-all, pull-to-refresh, owner two-salon labels.
  group('notifications_mark_read_flow', notifications_mark_read.main);
  // Phase 412 — category-request decision row -> tap -> «Послуги».
  group(
    'notification_category_decision_flow',
    notification_category_decision.main,
  );
  // Phase 364 — tap a notification -> per-role detail / «Команда» / unavailable snack -> back.
  group('notification_tap_to_detail_flow', notification_tap_to_detail.main);
  // Phase 497 — BOOKING_REMINDER row copy -> tap -> booking detail; lost access.
  group(
    'notification_booking_reminder_flow',
    notification_booking_reminder.main,
  );
  // Phase 365 — the feed over the REAL HTTP path (poll, bell dot, tap, mark read, resume).
  group('notifications_flow', notifications.main);
  // Phase 365 — a BOOKING_CREATED / INVITE_ACCEPTED tap for every provider role.
  group('notifications_provider_flow', notifications_provider.main);
  // Phase 365 — one owner, two salons, one global feed.
  group('owner_multi_salon_feed_flow', owner_multi_salon_feed.main);
  // Phase 393 — pendingBookingActionsCountProvider wire-up.
  group('pending_actions_count_wiring', pending_actions_count.main);
  // Phase 386 — owner/admin rate the client (wired late, 393).
  group('salon_staff_client_review_flow', salon_staff_client_review.main);
  group('portfolio_render_flow', portfolio_render.main);
  // Phase 405 — add / delete portfolio photos: master, owner + admin on one
  // salon, cap / 409, 503 retry / discard, 403 re-read, tab-switch survival.
  group('portfolio_upload_flow', portfolio_upload.main);
  group('portfolio_upload_cap_flow', portfolio_upload_cap.main);
  // Phase 613 — gallery multi-pick (no crop), salon-master portfolio, cap error.
  group('portfolio_multi_pick_flow', portfolio_multi_pick.main);
  // Phase 623 — independent master's client notes: add → list → view → edit → delete.
  group('client_notes_flow', client_notes.main);
  // Phase 625 — salon roles: read-only owner/admin view, master filter, owner-as-master add.
  group('client_notes_salon_flow', client_notes_salon.main);
  // Phase 626 — save closes the editor at once; photos upload in the background.
  group('client_note_background_photo_flow', client_note_background_photo.main);
  group(
    'salon_owner_view_master_portfolio_flow',
    salon_owner_view_master_portfolio.main,
  );
  // Phase 407 — full-screen portfolio photo viewer: public salon (12 photos,
  // «n / N», swipe, close, «+N»), public master, editor rail, forced logout.
  group('portfolio_photo_viewer_flow', portfolio_photo_viewer.main);
  // Phase 758 — small photo copies, switch on.
  group('small_photos_flow', small_photos.main);
  // Phase 424 — report a review (incl. «Інше» comment gate, 429 banner)
  // and a portfolio photo from the viewer; owner rail has no flag.
  group('ugc_report_content_flow', ugc_report_content.main);
  // Phase 425 — profile «⋯» report (master + salon), provider blocks the
  // client from «Деталі запису» (role × guest matrix), 409
  // BOOKING_UNAVAILABLE neutral banner (independent + salon).
  group('ugc_profile_report_block_flow', ugc_profile_report_block.main);
  // Phase 426 — «Заблоковані клієнти» list (role-gated row, CLIENT + GUEST
  // rows, unblock = ONE DELETE, empty) + «Деталі запису» block / unblock and
  // 429 on the REAL `/blocks` wire (no repository override).
  group('ugc_blocked_clients_flow', ugc_blocked_clients.main);
  // Tap re-entrancy (single-flight hardening) — a same-frame 3-tap burst on
  // the five riskiest surfaces opens ONE route / sends ONE request.
  group('tap_reentrancy_flow', tap_reentrancy.main);
  // Phase 438 — forced-update gate in the MaterialApp.router builder:
  // build < min → gate only + market:// launch; transport error / 404 →
  // fail-open.
  group('update_gate', update_gate.main);
  // Phase 688 — social sign-in audit fixes.
  group('social_app_config_gating_flow', social_app_config_gating.main);
  group('social_google_errors_flow', social_google_errors.main);
  group('social_link_login_background_flow', social_link_login_background.main);
  group('social_link_login_fallback_flow', social_link_login_fallback.main);
  group('social_signup_background_flow', social_signup_background.main);
  // Phase 676 — Google sign-in / social sign-up (Android).
  group('social_google_signup_flow', social_google_signup.main);
  group('social_google_returning_user_flow', social_google_returning_user.main);
  group('social_google_collision_link_flow', social_google_collision_link.main);
  group('social_google_invite_flow', social_google_invite.main);
  group('social_google_logout_picker_flow', social_google_logout_picker.main);
  group('social_google_fresh_token_flow', social_google_fresh_token.main);
  group('sign_in_methods_flow', sign_in_methods.main);
  group('social_create_password_flow', social_create_password.main);
  group('social_phone_change_reauth_flow', social_phone_change_reauth.main);
  group(
    'social_delete_account_disconnect_flow',
    social_delete_account_disconnect.main,
  );
  group('social_reset_notice_unlink_flow', social_reset_notice_unlink.main);
  // Phase 690 — the Google / Apple address as the notifications email.
  group('provider_email_adoption_flow', provider_email_adoption.main);
  // Phase 679 — account contacts in «Вхід і безпека» (every role) and the
  // master Instagram edit in Settings «Особисті дані».
  group(
    'settings_contacts_in_security_flow',
    settings_contacts_in_security.main,
  );
  group('master_settings_instagram_flow', master_settings_instagram.main);
  // M685 — salon-settings path: own phone only, gated salon «Зберегти».
  group('settings_parity_flow', settings_parity.main);
}
