// Phase 17.3 — Aggregating E2E entrypoint, PART 2 of 2 (2026-07-01 split).
//
// See `all_tests_part1.dart` for the full rationale. This file carries the
// remaining 110 of 192 flows (part 1 carries 82) so each `flutter test`
// process reports a bounded number of tests instead of aggregating all of
// them into one long-lived run.

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'kyiv_day_boundary_flow_test.dart' as kyiv_day_boundary;
import 'legal_links_and_otp_keyboard_flow_test.dart'
    as legal_links_and_otp_keyboard;
import 'master_appointment_child_booking_actions_flow_test.dart'
    as master_appointment_child_booking_actions;
import 'master_archive_flow_test.dart' as master_archive;
import 'master_archive_per_service_complete_flow_test.dart'
    as master_archive_per_service_complete;
import 'master_archive_review_flow_test.dart' as master_archive_review;
import 'master_booking_provider_actions_flow_test.dart'
    as master_booking_provider_actions;
import 'master_bookings_declared_time_cards_flow_test.dart'
    as master_bookings_declared_time_cards;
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
import 'salon_archive_flow_test.dart' as salon_archive;
import 'salon_booking_coverage_retry_flow_test.dart'
    as salon_booking_coverage_retry;
import 'salon_booking_flow_test.dart' as salon_booking;
import 'booking_time_too_late_flow_test.dart' as booking_time_too_late;
import 'salon_booking_service_cap_flow_test.dart' as salon_booking_service_cap;
import 'salon_booking_pager_flow_test.dart' as salon_booking_pager;
import 'salon_create_booking_test.dart' as salon_create_booking;
import 'salon_service_favourite_flow_test.dart' as salon_service_favourite;
import 'schedule_apply_range_error_flow_test.dart'
    as schedule_apply_range_error;
import 'schedule_edit_flow_test.dart' as schedule_edit;
import 'schedule_first_create_flow_test.dart' as schedule_first_create;
import 'schedule_override_conflict_flow_test.dart'
    as schedule_override_conflict;
import 'schedule_reset_day_to_template_flow_test.dart'
    as schedule_reset_day_to_template;
import 'schedule_template_range_save_flow_test.dart'
    as schedule_template_range_save;
import 'schedule_extra_hours_edit_flow_test.dart' as schedule_extra_hours_edit;
import 'schedule_template_replaces_overrides_flow_test.dart'
    as schedule_template_replaces_overrides;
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
import 'harness_retry_policy_flow_test.dart' as harness_retry_policy;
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
import 'portfolio_multi_pick_flow_test.dart' as portfolio_multi_pick;
import 'client_note_background_photo_flow_test.dart'
    as client_note_background_photo;
import 'client_notes_flow_test.dart' as client_notes;
import 'client_notes_salon_flow_test.dart' as client_notes_salon;
import 'salon_owner_view_master_portfolio_flow_test.dart'
    as salon_owner_view_master_portfolio;
import 'portfolio_upload_flow_test.dart' as portfolio_upload;
import 'portfolio_upload_cap_flow_test.dart' as portfolio_upload_cap;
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
import 'owner_multi_salon_feed_flow_test.dart' as owner_multi_salon_feed;
import 'pending_actions_count_wiring_test.dart' as pending_actions_count;
import 'salon_staff_client_review_flow_test.dart' as salon_staff_client_review;
import 'wishlist_flow_test.dart' as wishlist;
import 'wishlist_rebook_flow_test.dart' as wishlist_rebook;
import 'wishlist_remove_failure_flow_test.dart' as wishlist_remove_failure;
import 'wishlist_salon_service_redirect_flow_test.dart'
    as wishlist_salon_service_redirect;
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
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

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
  // Harness ratchet — pins AppHarness.boot's DEFAULT retry predicate to the
  // production one. Not a user journey: it guards the boot policy every other
  // flow in this file inherits.
  group('harness_retry_policy_flow', harness_retry_policy.main);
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
  group('service_copy_flow', service_copy.main);
  group('service_copy_hint_flow', service_copy_hint.main);
  group('client_booking_service_copy_flow', client_booking_service_copy.main);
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
