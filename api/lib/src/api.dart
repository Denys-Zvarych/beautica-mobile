//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

import 'package:dio/dio.dart';
import 'package:built_value/serializer.dart';
import 'package:beautica_api/src/serializers.dart';
import 'package:beautica_api/src/auth/api_key_auth.dart';
import 'package:beautica_api/src/auth/basic_auth.dart';
import 'package:beautica_api/src/auth/bearer_auth.dart';
import 'package:beautica_api/src/auth/oauth.dart';
import 'package:beautica_api/src/api/app_config_api.dart';
import 'package:beautica_api/src/api/appointment_controller_api.dart';
import 'package:beautica_api/src/api/auth_controller_api.dart';
import 'package:beautica_api/src/api/block_controller_api.dart';
import 'package:beautica_api/src/api/booking_controller_api.dart';
import 'package:beautica_api/src/api/booking_links_api.dart';
import 'package:beautica_api/src/api/category_request_controller_api.dart';
import 'package:beautica_api/src/api/client_controller_api.dart';
import 'package:beautica_api/src/api/client_notes_api.dart';
import 'package:beautica_api/src/api/client_review_controller_api.dart';
import 'package:beautica_api/src/api/dashboard_controller_api.dart';
import 'package:beautica_api/src/api/device_controller_api.dart';
import 'package:beautica_api/src/api/favorite_controller_api.dart';
import 'package:beautica_api/src/api/guest_reviews_api.dart';
import 'package:beautica_api/src/api/guest_telegram_link_controller_api.dart';
import 'package:beautica_api/src/api/independent_master_controller_api.dart';
import 'package:beautica_api/src/api/location_controller_api.dart';
import 'package:beautica_api/src/api/master_calendar_notes_api.dart';
import 'package:beautica_api/src/api/master_controller_api.dart';
import 'package:beautica_api/src/api/master_extra_hours_controller_api.dart';
import 'package:beautica_api/src/api/media_controller_api.dart';
import 'package:beautica_api/src/api/notifications_api.dart';
import 'package:beautica_api/src/api/phone_otp_controller_api.dart';
import 'package:beautica_api/src/api/provider_client_controller_api.dart';
import 'package:beautica_api/src/api/public_booking_controller_api.dart';
import 'package:beautica_api/src/api/public_salon_booking_controller_api.dart';
import 'package:beautica_api/src/api/registration_phone_controller_api.dart';
import 'package:beautica_api/src/api/report_controller_api.dart';
import 'package:beautica_api/src/api/review_controller_api.dart';
import 'package:beautica_api/src/api/salon_controller_api.dart';
import 'package:beautica_api/src/api/salon_master_controller_api.dart';
import 'package:beautica_api/src/api/salon_media_controller_api.dart';
import 'package:beautica_api/src/api/search_controller_api.dart';
import 'package:beautica_api/src/api/search_suggestion_controller_api.dart';
import 'package:beautica_api/src/api/service_catalog_controller_api.dart';
import 'package:beautica_api/src/api/service_controller_api.dart';
import 'package:beautica_api/src/api/settlement_search_controller_api.dart';
import 'package:beautica_api/src/api/sign_in_methods_api.dart';
import 'package:beautica_api/src/api/social_sign_in_api.dart';
import 'package:beautica_api/src/api/staff_bookings_api.dart';
import 'package:beautica_api/src/api/support_controller_api.dart';
import 'package:beautica_api/src/api/user_contact_controller_api.dart';
import 'package:beautica_api/src/api/user_controller_api.dart';

@Deprecated(
    "Never instantiate BeauticaApi() directly. Use individual API class constructors with ref.watch(dioProvider) instead to ensure auth interceptors and cert-pinning apply. See lib/core/network/dio_provider.dart.")
// ignore: deprecated_member_use_from_same_package
class BeauticaApi {
  static const String basePath = r'';

  final Dio dio;
  final Serializers serializers;

  BeauticaApi({
    Dio? dio,
    Serializers? serializers,
    String? basePathOverride,
    List<Interceptor>? interceptors,
  })  : this.serializers = serializers ?? standardSerializers,
        this.dio = dio ??
            Dio(BaseOptions(
              baseUrl: basePathOverride ?? basePath,
              connectTimeout: const Duration(milliseconds: 5000),
              receiveTimeout: const Duration(milliseconds: 3000),
            )) {
    if (interceptors == null) {
      this.dio.interceptors.addAll([
        OAuthInterceptor(),
        BasicAuthInterceptor(),
        BearerAuthInterceptor(),
        ApiKeyAuthInterceptor(),
      ]);
    } else {
      this.dio.interceptors.addAll(interceptors);
    }
  }

  void setOAuthToken(String name, String token) {
    if (this.dio.interceptors.any((i) => i is OAuthInterceptor)) {
      (this.dio.interceptors.firstWhere((i) => i is OAuthInterceptor)
              as OAuthInterceptor)
          .tokens[name] = token;
    }
  }

  void setBearerAuth(String name, String token) {
    if (this.dio.interceptors.any((i) => i is BearerAuthInterceptor)) {
      (this.dio.interceptors.firstWhere((i) => i is BearerAuthInterceptor)
              as BearerAuthInterceptor)
          .tokens[name] = token;
    }
  }

  void setBasicAuth(String name, String username, String password) {
    if (this.dio.interceptors.any((i) => i is BasicAuthInterceptor)) {
      (this.dio.interceptors.firstWhere((i) => i is BasicAuthInterceptor)
              as BasicAuthInterceptor)
          .authInfo[name] = BasicAuthInfo(username, password);
    }
  }

  void setApiKey(String name, String apiKey) {
    if (this.dio.interceptors.any((i) => i is ApiKeyAuthInterceptor)) {
      (this
                  .dio
                  .interceptors
                  .firstWhere((element) => element is ApiKeyAuthInterceptor)
              as ApiKeyAuthInterceptor)
          .apiKeys[name] = apiKey;
    }
  }

  /// Get AppConfigApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  AppConfigApi getAppConfigApi() {
    return AppConfigApi(dio, serializers);
  }

  /// Get AppointmentControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  AppointmentControllerApi getAppointmentControllerApi() {
    return AppointmentControllerApi(dio, serializers);
  }

  /// Get AuthControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  AuthControllerApi getAuthControllerApi() {
    return AuthControllerApi(dio, serializers);
  }

  /// Get BlockControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  BlockControllerApi getBlockControllerApi() {
    return BlockControllerApi(dio, serializers);
  }

  /// Get BookingControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  BookingControllerApi getBookingControllerApi() {
    return BookingControllerApi(dio, serializers);
  }

  /// Get BookingLinksApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  BookingLinksApi getBookingLinksApi() {
    return BookingLinksApi(dio, serializers);
  }

  /// Get CategoryRequestControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  CategoryRequestControllerApi getCategoryRequestControllerApi() {
    return CategoryRequestControllerApi(dio, serializers);
  }

  /// Get ClientControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  ClientControllerApi getClientControllerApi() {
    return ClientControllerApi(dio, serializers);
  }

  /// Get ClientNotesApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  ClientNotesApi getClientNotesApi() {
    return ClientNotesApi(dio, serializers);
  }

  /// Get ClientReviewControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  ClientReviewControllerApi getClientReviewControllerApi() {
    return ClientReviewControllerApi(dio, serializers);
  }

  /// Get DashboardControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  DashboardControllerApi getDashboardControllerApi() {
    return DashboardControllerApi(dio, serializers);
  }

  /// Get DeviceControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  DeviceControllerApi getDeviceControllerApi() {
    return DeviceControllerApi(dio, serializers);
  }

  /// Get FavoriteControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  FavoriteControllerApi getFavoriteControllerApi() {
    return FavoriteControllerApi(dio, serializers);
  }

  /// Get GuestReviewsApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  GuestReviewsApi getGuestReviewsApi() {
    return GuestReviewsApi(dio, serializers);
  }

  /// Get GuestTelegramLinkControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  GuestTelegramLinkControllerApi getGuestTelegramLinkControllerApi() {
    return GuestTelegramLinkControllerApi(dio, serializers);
  }

  /// Get IndependentMasterControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  IndependentMasterControllerApi getIndependentMasterControllerApi() {
    return IndependentMasterControllerApi(dio, serializers);
  }

  /// Get LocationControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  LocationControllerApi getLocationControllerApi() {
    return LocationControllerApi(dio, serializers);
  }

  /// Get MasterCalendarNotesApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  MasterCalendarNotesApi getMasterCalendarNotesApi() {
    return MasterCalendarNotesApi(dio, serializers);
  }

  /// Get MasterControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  MasterControllerApi getMasterControllerApi() {
    return MasterControllerApi(dio, serializers);
  }

  /// Get MasterExtraHoursControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  MasterExtraHoursControllerApi getMasterExtraHoursControllerApi() {
    return MasterExtraHoursControllerApi(dio, serializers);
  }

  /// Get MediaControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  MediaControllerApi getMediaControllerApi() {
    return MediaControllerApi(dio, serializers);
  }

  /// Get NotificationsApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  NotificationsApi getNotificationsApi() {
    return NotificationsApi(dio, serializers);
  }

  /// Get PhoneOtpControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  PhoneOtpControllerApi getPhoneOtpControllerApi() {
    return PhoneOtpControllerApi(dio, serializers);
  }

  /// Get ProviderClientControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  ProviderClientControllerApi getProviderClientControllerApi() {
    return ProviderClientControllerApi(dio, serializers);
  }

  /// Get PublicBookingControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  PublicBookingControllerApi getPublicBookingControllerApi() {
    return PublicBookingControllerApi(dio, serializers);
  }

  /// Get PublicSalonBookingControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  PublicSalonBookingControllerApi getPublicSalonBookingControllerApi() {
    return PublicSalonBookingControllerApi(dio, serializers);
  }

  /// Get RegistrationPhoneControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  RegistrationPhoneControllerApi getRegistrationPhoneControllerApi() {
    return RegistrationPhoneControllerApi(dio, serializers);
  }

  /// Get ReportControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  ReportControllerApi getReportControllerApi() {
    return ReportControllerApi(dio, serializers);
  }

  /// Get ReviewControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  ReviewControllerApi getReviewControllerApi() {
    return ReviewControllerApi(dio, serializers);
  }

  /// Get SalonControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  SalonControllerApi getSalonControllerApi() {
    return SalonControllerApi(dio, serializers);
  }

  /// Get SalonMasterControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  SalonMasterControllerApi getSalonMasterControllerApi() {
    return SalonMasterControllerApi(dio, serializers);
  }

  /// Get SalonMediaControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  SalonMediaControllerApi getSalonMediaControllerApi() {
    return SalonMediaControllerApi(dio, serializers);
  }

  /// Get SearchControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  SearchControllerApi getSearchControllerApi() {
    return SearchControllerApi(dio, serializers);
  }

  /// Get SearchSuggestionControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  SearchSuggestionControllerApi getSearchSuggestionControllerApi() {
    return SearchSuggestionControllerApi(dio, serializers);
  }

  /// Get ServiceCatalogControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  ServiceCatalogControllerApi getServiceCatalogControllerApi() {
    return ServiceCatalogControllerApi(dio, serializers);
  }

  /// Get ServiceControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  ServiceControllerApi getServiceControllerApi() {
    return ServiceControllerApi(dio, serializers);
  }

  /// Get SettlementSearchControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  SettlementSearchControllerApi getSettlementSearchControllerApi() {
    return SettlementSearchControllerApi(dio, serializers);
  }

  /// Get SignInMethodsApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  SignInMethodsApi getSignInMethodsApi() {
    return SignInMethodsApi(dio, serializers);
  }

  /// Get SocialSignInApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  SocialSignInApi getSocialSignInApi() {
    return SocialSignInApi(dio, serializers);
  }

  /// Get StaffBookingsApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  StaffBookingsApi getStaffBookingsApi() {
    return StaffBookingsApi(dio, serializers);
  }

  /// Get SupportControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  SupportControllerApi getSupportControllerApi() {
    return SupportControllerApi(dio, serializers);
  }

  /// Get UserContactControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  UserContactControllerApi getUserContactControllerApi() {
    return UserContactControllerApi(dio, serializers);
  }

  /// Get UserControllerApi instance, base route and serializer can be overridden by a given but be careful,
  /// by doing that all interceptors will not be executed
  UserControllerApi getUserControllerApi() {
    return UserControllerApi(dio, serializers);
  }
}
